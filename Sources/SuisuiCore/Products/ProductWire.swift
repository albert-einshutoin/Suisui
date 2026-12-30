import Foundation

protocol ProductRecord: Codable, Equatable, Sendable {
    func validate() throws
}

protocol ProductKernel {
    associatedtype Input: ProductRecord
    associatedtype Output: ProductRecord
    static var schema: String { get }
    static func validateInput(_ input: Input) throws
    static func evaluate(_ input: Input) throws -> Output
    static func verify(_ output: Output, for input: Input) throws
}

extension ProductKernel {
    static func validateInput(_ input: Input) throws {
        try input.validate()
    }
}

enum ProductFailure: String, Error, Codable, Sendable {
    case invalid, denied, unsupported, stale, unavailable, limit, cancelled, uncertain
}

struct ProductContext: Codable, Sendable {
    let requestId: String
    let scopeRef: String
    let workId: String
    let revision: String

    func validate() throws {
        try ProductWire.require([requestId, scopeRef, workId, revision].allSatisfy(ProductWire.identifier))
    }
}

enum ProductWire {
    static let maxBytes = 1 << 20

    static func require(_ condition: Bool) throws {
        if !condition { throw ProductFailure.invalid }
    }

    static func bound(_ condition: Bool) throws {
        if !condition { throw ProductFailure.limit }
    }

    static func identifier(_ value: String) -> Bool {
        (1...256).contains(value.utf8.count) && value.utf8.allSatisfy { (33...126).contains($0) }
    }

    // UTC seconds only. Round-tripping rejects normalized dates such as February 30.
    static func utc(_ value: String) -> Bool {
        guard value.utf8.count == 20, let date = try? Date(value, strategy: .iso8601) else { return false }
        return date.ISO8601Format() == value
    }

    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let data = try encoder.encode(value)
        try bound(data.count <= maxBytes)
        return data
    }

    // Codable otherwise discards unknown keys, repeated keys and explicit null optionals.
    // Every v1 record is closed and omits absent optionals, so all three lose a member.
    private static func memberCount(_ data: Data) throws -> Int {
        try bound(data.count <= maxBytes)
        try require(!data.contains(0) && String(data: data, encoding: .utf8) != nil)
        var members = 0
        var depth = 0
        var quoted = false
        var escaped = false
        var previous: UInt8 = 0
        for byte in data {
            if quoted {
                if escaped { escaped = false }
                else if byte == 92 { escaped = true }
                else if byte == 34 { quoted = false }
                continue
            }
            switch byte {
            case 9, 10, 13, 32: continue
            case 34: quoted = true
            case 58: members += 1
            case 91, 123:
                depth += 1
                try bound(depth <= 16)
            case 93, 125:
                try require(previous != 44)
                depth -= 1
            case 46, 69: throw ProductFailure.invalid
            case 101 where (48...57).contains(previous): throw ProductFailure.invalid
            default: break
            }
            previous = byte
        }
        return members
    }

    static func decode<T: Codable>(_ type: T.Type, from data: Data) throws -> T {
        let count = try memberCount(data)
        guard let decoded = try? JSONDecoder().decode(type, from: data) else { throw ProductFailure.invalid }
        try require(count == memberCount(encode(decoded)))
        return decoded
    }

    struct Request<I: ProductRecord>: Codable {
        let schema, requestId, scopeRef, workId, revision: String
        let input: I
    }

    struct TransportError: Codable {
        let transportError: ProductFailure
    }

    struct Failure: Codable {
        let code: ProductFailure
        let reason: String
    }

    struct Response<O: ProductRecord>: Codable {
        let schema, requestId, scopeRef, workId, expectedRevision: String
        let output: O?
        let error: Failure?
    }

    static func respond<P: ProductKernel>(_ product: P.Type, to data: Data) throws -> Data {
        _ = try memberCount(data)
        guard let context = try? JSONDecoder().decode(ProductContext.self, from: data) else {
            throw ProductFailure.invalid
        }
        try context.validate()
        func reply(_ output: P.Output?, _ code: ProductFailure?) throws -> Data {
            try encode(Response(schema: P.schema, requestId: context.requestId, scopeRef: context.scopeRef,
                                workId: context.workId, expectedRevision: context.revision, output: output,
                                error: code.map { Failure(code: $0, reason: $0.rawValue) }))
        }
        do {
            let request = try decode(Request<P.Input>.self, from: data)
            guard request.schema == P.schema else { throw ProductFailure.unsupported }
            let result = try ProductPort<P>().call(request.input, context: context)
            return try reply(result, nil)
        } catch let failure as ProductFailure {
            return try reply(nil, failure)
        }
    }
}

/// The host owns transport and lifetime. A failed exchange is never retried locally.
struct ProductPort<P: ProductKernel>: Sendable {
    typealias Exchange = @Sendable (Data) throws -> Data
    private let exchange: Exchange?

    // Only the trusted composition root may register a local adapter. A reply cannot assert locality.
    enum Location { case local, unspecified }
    let location: Location

    init() {
        exchange = nil
        location = .local
    }

    init(location: Location = .unspecified, exchange: @escaping Exchange) {
        self.exchange = exchange
        self.location = location
    }

    func call(_ input: P.Input, context: ProductContext) throws -> P.Output {
        try context.validate()
        // Check product-specific input constraints before handing any bytes to an adapter.
        try P.validateInput(input)
        let request = ProductWire.Request(schema: P.schema, requestId: context.requestId,
                                          scopeRef: context.scopeRef, workId: context.workId,
                                          revision: context.revision, input: input)
        // Apply exactly the same byte budget before either adapter can run.
        let encoded = try ProductWire.encode(request)
        let output: P.Output
        if let exchange {
            let raw = try exchange(encoded)
            if let frame = try? ProductWire.decode(ProductWire.TransportError.self, from: raw) {
                try ProductWire.require(frame.transportError == .invalid || frame.transportError == .limit)
                throw frame.transportError
            }
            let reply = try ProductWire.decode(ProductWire.Response<P.Output>.self, from: raw)
            guard reply.schema == P.schema else { throw ProductFailure.unsupported }
            // String equality permits Unicode equivalents of ASCII. Validate both sides first.
            try ProductContext(requestId: reply.requestId, scopeRef: reply.scopeRef,
                               workId: reply.workId, revision: reply.expectedRevision).validate()
            guard reply.requestId == context.requestId, reply.workId == context.workId,
                  reply.scopeRef == context.scopeRef else { throw ProductFailure.denied }
            guard reply.expectedRevision == context.revision else { throw ProductFailure.stale }
            try ProductWire.require((reply.error == nil) != (reply.output == nil))
            if let error = reply.error {
                try ProductWire.require(ProductWire.identifier(error.reason))
                throw error.code
            }
            guard let result = reply.output else { throw ProductFailure.invalid }
            output = result
        } else {
            output = try P.evaluate(input)
        }
        try output.validate()
        if exchange != nil { try P.verify(output, for: input) }
        return output
    }
}
