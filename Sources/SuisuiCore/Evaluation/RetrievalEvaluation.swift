import Foundation

public struct RetrievalEvaluationCase: Equatable, Sendable {
    public var query: String
    public var expectedFrameID: Int64
    public var allowedAlternativeFrameIDs: [Int64]

    public init(query: String, expectedFrameID: Int64, allowedAlternativeFrameIDs: [Int64]) {
        self.query = query
        self.expectedFrameID = expectedFrameID
        self.allowedAlternativeFrameIDs = allowedAlternativeFrameIDs
    }
}

public struct RetrievalEvaluationDataset: Equatable, Sendable {
    public var cases: [RetrievalEvaluationCase]

    public init(cases: [RetrievalEvaluationCase]) {
        self.cases = cases
    }
}

public struct RetrievalEvaluationResult: Equatable, Sendable {
    public var query: String
    public var mode: RetrievalMode
    public var topFrameID: Int64?
    public var isMatch: Bool
    public var latencyMilliseconds: Double

    public init(
        query: String,
        mode: RetrievalMode,
        topFrameID: Int64?,
        isMatch: Bool,
        latencyMilliseconds: Double
    ) {
        self.query = query
        self.mode = mode
        self.topFrameID = topFrameID
        self.isMatch = isMatch
        self.latencyMilliseconds = latencyMilliseconds
    }
}

public struct RetrievalEvaluationReport: Equatable, Sendable {
    public var results: [RetrievalEvaluationResult]

    public init(results: [RetrievalEvaluationResult]) {
        self.results = results
    }
}

public struct RetrievalEvaluationLatencyViolation: Equatable, Sendable {
    public var query: String
    public var mode: RetrievalMode
    public var latencyMilliseconds: Double
    public var maxLatencyMilliseconds: Double

    public init(
        query: String,
        mode: RetrievalMode,
        latencyMilliseconds: Double,
        maxLatencyMilliseconds: Double
    ) {
        self.query = query
        self.mode = mode
        self.latencyMilliseconds = latencyMilliseconds
        self.maxLatencyMilliseconds = maxLatencyMilliseconds
    }
}

public extension RetrievalEvaluationReport {
    func latencyViolations(maxLatencyMilliseconds: Double) -> [RetrievalEvaluationLatencyViolation] {
        results.compactMap { result in
            guard result.latencyMilliseconds > maxLatencyMilliseconds else {
                return nil
            }
            return RetrievalEvaluationLatencyViolation(
                query: result.query,
                mode: result.mode,
                latencyMilliseconds: result.latencyMilliseconds,
                maxLatencyMilliseconds: maxLatencyMilliseconds
            )
        }
    }
}

public struct RetrievalEvaluationHarness: Sendable {
    private let topFrame: @Sendable (String, RetrievalMode) throws -> Int64?

    init(topFrame: @escaping @Sendable (String, RetrievalMode) throws -> Int64?) {
        self.topFrame = topFrame
    }

    public func run(dataset: RetrievalEvaluationDataset) throws -> RetrievalEvaluationReport {
        var results: [RetrievalEvaluationResult] = []

        for testCase in dataset.cases {
            let alternatives = testCase.allowedAlternativeFrameIDs
            for mode in RetrievalMode.allCases {
                let start = DispatchTime.now().uptimeNanoseconds
                let topFrameID = try topFrame(testCase.query, mode)
                let elapsed = DispatchTime.now().uptimeNanoseconds - start
                results.append(RetrievalEvaluationResult(
                    query: testCase.query,
                    mode: mode,
                    topFrameID: topFrameID,
                    isMatch: topFrameID.map { testCase.expectedFrameID == $0 || alternatives.contains($0) } ?? false,
                    latencyMilliseconds: Double(elapsed) / 1_000_000
                ))
            }
        }

        return RetrievalEvaluationReport(results: results)
    }
}
