import Foundation

public enum LocalTriageDataZone: String, Codable, CaseIterable, Sendable {
    case standard
    case localOnly = "local_only"
}

public enum PersonalCapability: String, Codable, CaseIterable, Hashable, Sendable {
    case taskRead = "task.read"
    case taskWrite = "task.write"
    case projectRead = "project.read"
    case projectWrite = "project.write"
    case scheduleRead = "schedule.read"
    case scheduleWrite = "schedule.write"
    case calendarRead = "calendar.read"
    case calendarWrite = "calendar.write"
    case notificationWrite = "notification.write"
    case documentResearch = "document.research"
    case documentDraft = "document.draft"
    case repositoryRead = "repository.read"
    case repositoryWrite = "repository.write"
}

public struct ProviderID: RawRepresentable, Codable, Equatable, Hashable, Comparable, Sendable {
    public let rawValue: String

    public init(_ rawValue: String) {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        self.rawValue = trimmed.isEmpty ? "unknown" : trimmed
    }

    public init(rawValue: String) {
        self.init(rawValue)
    }

    public static func < (lhs: ProviderID, rhs: ProviderID) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public struct ProviderReadinessReference: Codable, Equatable, Sendable {
    public let providerID: ProviderID
    public let isReady: Bool
    public let isLocal: Bool
    public let allowsLocalData: Bool
    public let requiresNetwork: Bool
    public let capabilities: Set<PersonalCapability>

    public init(
        providerID: ProviderID,
        isReady: Bool,
        isLocal: Bool,
        allowsLocalData: Bool,
        requiresNetwork: Bool,
        capabilities: Set<PersonalCapability>
    ) {
        self.providerID = providerID
        self.isReady = isReady
        self.isLocal = isLocal
        self.allowsLocalData = allowsLocalData
        self.requiresNetwork = requiresNetwork
        self.capabilities = capabilities
    }

    public var id: ProviderID { providerID }
    public var ready: Bool { isReady }
}

/// Candidate filtering needs readiness metadata only. It cannot inspect the user's input or run a provider.
struct ProviderEligibility: Equatable, Sendable {
    private(set) var eligible: [ProviderID] = []
    private(set) var prohibited: [ProviderID] = []
    private(set) var localEligible = false
    private(set) var reasons: [TriageReason] = []

    init(
        references: [ProviderReadinessReference],
        dataZone: LocalTriageDataZone,
        networkAvailable: Bool,
        capability: PersonalCapability
    ) {
        let entries = references.map {
            RoutePolicy.Availability(id: $0.providerID.rawValue, local: $0.isLocal, allowsLocalData: $0.allowsLocalData,
                                     requiresNetwork: $0.requiresNetwork, ready: $0.isReady,
                                     eligible: $0.capabilities.contains(capability))
        }
        let result = RoutePolicy.filter(entries, localOnly: dataZone == .localOnly, network: networkAvailable)
        eligible = result.included.map { ProviderID($0.id) }
        localEligible = result.included.contains(where: \.local)
        for exclusion in result.excluded {
            prohibited.append(ProviderID(exclusion.id))
            let reason: TriageReason = switch exclusion.reason {
            case "data_zone": .dataPolicyConflict
            case "network": .networkUnavailable
            default: .providerUnavailable
            }
            if !reasons.contains(reason) { reasons.append(reason) }
        }
    }
}
