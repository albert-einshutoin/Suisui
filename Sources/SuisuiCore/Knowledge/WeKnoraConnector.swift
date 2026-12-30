import Foundation

public struct WeKnoraPreview: Equatable, Sendable {
    public var redactedContext: String
    public var query: String

    public init(redactedContext: String, query: String) {
        self.redactedContext = redactedContext
        self.query = query
    }
}

public struct WeKnoraResponse: Equatable, Sendable {
    public var summary: String
}

public enum WeKnoraConnectorError: Error, Equatable, Sendable {
    case disabled
    case approvalRequired
    case networkFailure(String)
    case permissionDenied
}

public protocol WeKnoraClient: Sendable {
    func send(_ preview: WeKnoraPreview) throws -> WeKnoraResponse
}

public struct WeKnoraConnector: Sendable {
    private let isEnabled: Bool
    private let client: any WeKnoraClient

    public init(isEnabled: Bool, client: any WeKnoraClient) {
        self.isEnabled = isEnabled
        self.client = client
    }

    public func preview(context: String, query: String) throws -> WeKnoraPreview {
        guard isEnabled else {
            throw WeKnoraConnectorError.disabled
        }
        return WeKnoraPreview(redactedContext: DeveloperSecretRedactor().redact(context).text, query: query)
    }

    public func send(_ preview: WeKnoraPreview, context: ToolExecutionContext) throws -> WeKnoraResponse {
        guard context.approvalToken != nil else {
            throw WeKnoraConnectorError.approvalRequired
        }
        return try client.send(preview)
    }
}
