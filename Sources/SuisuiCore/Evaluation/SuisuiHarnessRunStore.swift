import Foundation

public enum SuisuiHarnessHistoryStorage: String, Codable, Equatable, Sendable {
    case disabled
    case cloudBacked
    case extendedCloudBacked
}

public struct SuisuiHarnessRetentionPolicy: Codable, Equatable, Sendable {
    public var requiredFeature: FeatureGate
    public var historyStorage: SuisuiHarnessHistoryStorage
    public var maxRuns: Int
    public var retentionDays: Int

    public init(
        requiredFeature: FeatureGate,
        historyStorage: SuisuiHarnessHistoryStorage,
        maxRuns: Int,
        retentionDays: Int
    ) {
        self.requiredFeature = requiredFeature
        self.historyStorage = historyStorage
        self.maxRuns = maxRuns
        self.retentionDays = retentionDays
    }

    public static func policy(for plan: SubscriptionPlan) -> SuisuiHarnessRetentionPolicy {
        switch plan {
        case .free, .sync:
            SuisuiHarnessRetentionPolicy(
                requiredFeature: .harnessHistory,
                historyStorage: .disabled,
                maxRuns: 0,
                retentionDays: 0
            )
        case .pro:
            SuisuiHarnessRetentionPolicy(
                requiredFeature: .harnessHistory,
                historyStorage: .cloudBacked,
                maxRuns: 250,
                retentionDays: 30
            )
        case .founder:
            SuisuiHarnessRetentionPolicy(
                requiredFeature: .harnessHistory,
                historyStorage: .extendedCloudBacked,
                maxRuns: 1_000,
                retentionDays: 365
            )
        }
    }
}

public enum SuisuiHarnessRunStoreError: Error, Equatable, Sendable {
    case historyDisabled(requiredPlan: SubscriptionPlan)
}

public struct RedactingSuisuiHarnessRunStore: Sendable {
    public private(set) var runs: [SuisuiHarnessRun]

    public init(runs: [SuisuiHarnessRun] = []) {
        self.runs = runs
    }

    public mutating func save(_ run: SuisuiHarnessRun, plan: SubscriptionPlan) throws {
        let policy = SuisuiHarnessRetentionPolicy.policy(for: plan)
        guard policy.historyStorage != .disabled, policy.maxRuns > 0 else {
            throw SuisuiHarnessRunStoreError.historyDisabled(requiredPlan: policy.requiredFeature.requiredPlan)
        }

        // Harness output is designed for repeatable debugging, but provider and
        // MCP failures often echo credentials; storage always receives redacted runs.
        runs.append(run.redacted())
        if runs.count > policy.maxRuns {
            runs.removeFirst(runs.count - policy.maxRuns)
        }
    }
}
