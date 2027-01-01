import Foundation

// Read bounded JSON Lines without retaining an oversized line or swallowing its successor.
var line = Data()
var oversized = false
@MainActor func respond() throws {
    var reply = oversized ? Data(#"{"transportError":"limit"}"#.utf8) : Product.respond(line)
    reply.append(10)
    try FileHandle.standardOutput.write(contentsOf: reply)
    line.removeAll(keepingCapacity: true)
    oversized = false
}

// A CLI has no application run loop to drain Foundation's autoreleased read buffers.
while true {
    let more = try autoreleasepool {
        let chunk = FileHandle.standardInput.availableData
        for byte in chunk {
            if byte == 10 { try respond() }
            else if line.count == Product.maxBytes { oversized = true }
            else { line.append(byte) }
        }
        return !chunk.isEmpty
    }
    if !more { break }
}
if !line.isEmpty { try respond() }
