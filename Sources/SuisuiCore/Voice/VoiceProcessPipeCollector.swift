import Foundation

#if !(os(iOS) || targetEnvironment(macCatalyst))
final class VoiceProcessPipeCollector: @unchecked Sendable {
    let pipe = Pipe()
    private let maxBytes: Int
    private let lock = NSLock()
    private var data = Data()

    init(maxBytes: Int) {
        self.maxBytes = maxBytes
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            self?.append(handle.availableData)
        }
    }

    func finish() -> String {
        pipe.fileHandleForReading.readabilityHandler = nil
        append(pipe.fileHandleForReading.readDataToEndOfFile())
        return lock.withLock {
            String(data: data, encoding: .utf8) ?? ""
        }
    }

    private func append(_ chunk: Data) {
        guard !chunk.isEmpty else {
            return
        }
        lock.withLock {
            let remainingBytes = maxBytes - data.count
            guard remainingBytes > 0 else {
                return
            }
            data.append(chunk.prefix(remainingBytes))
        }
    }
}
#endif
