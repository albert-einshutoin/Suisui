import Foundation

public protocol KnowledgeTextSearch: Sendable {
    func search(query: String) throws -> [KnowledgeFrameRecord]
}

public enum RetrievalMode: String, CaseIterable, Equatable, Sendable {
    case ftsOnly
    case vectorOnly
    case hybrid
}

public struct HybridRetrievalConfiguration: Equatable, Sendable {
    public var topK: Int
    public var threshold: Double
    public var ftsWeight: Double
    public var vectorWeight: Double

    public init(topK: Int, threshold: Double, ftsWeight: Double = 1.0, vectorWeight: Double = 1.0) {
        self.topK = topK
        self.threshold = threshold
        self.ftsWeight = ftsWeight
        self.vectorWeight = vectorWeight
    }
}

public struct HybridRetrievalResult: Equatable, Sendable {
    public var frame: KnowledgeFrameRecord
    public var score: Double
    public var explanation: String
}

public struct HybridKnowledgeRetriever: Sendable {
    private let textSearch: any KnowledgeTextSearch
    private let vectorIndex: any KnowledgeVectorIndex
    private let embeddingProvider: any EmbeddingProvider
    private let framesByID: [Int64: KnowledgeFrameRecord]
    private let configuration: HybridRetrievalConfiguration

    public init(
        textSearch: any KnowledgeTextSearch,
        vectorIndex: any KnowledgeVectorIndex,
        embeddingProvider: any EmbeddingProvider,
        framesByID: [Int64: KnowledgeFrameRecord],
        configuration: HybridRetrievalConfiguration
    ) {
        self.textSearch = textSearch
        self.vectorIndex = vectorIndex
        self.embeddingProvider = embeddingProvider
        self.framesByID = framesByID
        self.configuration = configuration
    }

    public func search(query: String, mode: RetrievalMode, userApprovedForEmbedding: Bool) throws -> [HybridRetrievalResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return []
        }

        var ranked: [Int64: (frame: KnowledgeFrameRecord, score: Double, explanations: [String])] = [:]

        if mode == .ftsOnly || mode == .hybrid {
            for frame in try textSearch.search(query: trimmed) {
                let existing = ranked[frame.id]
                ranked[frame.id] = (
                    frame: frame,
                    score: (existing?.score ?? 0) + configuration.ftsWeight,
                    explanations: (existing?.explanations ?? []) + ["fts"]
                )
            }
        }

        if mode == .vectorOnly || mode == .hybrid {
            let queryVector = try embeddingProvider.embed(EmbeddingRequest(frameID: 0, text: trimmed, userApproved: userApprovedForEmbedding))
            let vectorResults = try vectorIndex.search(
                queryVector: queryVector.values,
                topK: configuration.topK,
                threshold: configuration.threshold
            )
            for result in vectorResults {
                guard let frame = framesByID[result.frameID] else {
                    continue
                }
                let existing = ranked[result.frameID]
                ranked[result.frameID] = (
                    frame: frame,
                    score: (existing?.score ?? 0) + result.score * configuration.vectorWeight,
                    explanations: (existing?.explanations ?? []) + ["vector"]
                )
            }
        }

        return ranked.values
            .filter { $0.score >= configuration.threshold }
            .sorted { lhs, rhs in
                if lhs.score == rhs.score {
                    return lhs.frame.id < rhs.frame.id
                }
                return lhs.score > rhs.score
            }
            .prefix(configuration.topK)
            .map {
                HybridRetrievalResult(
                    frame: $0.frame,
                    score: $0.score,
                    explanation: $0.explanations.joined(separator: "+")
                )
            }
    }
}

public extension RetrievalEvaluationHarness {
    init(retriever: HybridKnowledgeRetriever) {
        self.init { query, mode in
            try retriever.search(query: query, mode: mode, userApprovedForEmbedding: true).first?.frame.id
        }
    }
}
