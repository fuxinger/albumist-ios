import Foundation

/// A single rule predicate (prompt §8).
public enum RulePredicate: Hashable, Sendable, Codable {
    case country(isoCode: String)
    case region(String)
    case city(String)
    case geoCluster(AlbumistID)            // frequent place
    case trip(AlbumistID)
    case dateRange(start: Date, end: Date)
    case year(Int)
    case month(Int)
    case mediaKind(MediaKind)
    case subtype(UInt32)                 // MediaSubtypes raw value
    case imageCategory(String, minimum: Reliability)
    case textCategory(String)
    case documentType(String)
    case group(AlbumistID)                 // confirmed person/pet group
    case inAlbum(CollectionID)
    case hasLocation
    case keyword(String)
}

/// Logical combination of predicates with AND / OR / NOT.
public indirect enum RuleCondition: Hashable, Sendable, Codable {
    case always
    case predicate(RulePredicate)
    case all([RuleCondition])
    case any([RuleCondition])
    case not(RuleCondition)
}

public enum RuleTarget: Hashable, Sendable, Codable {
    case existingAlbum(CollectionID)
    /// New album created from the naming template inside the folder path.
    case newAlbum(titleTemplate: String, folderPath: [String])
}

/// A versioned, editable organization rule.
public struct OrganizationRule: Hashable, Sendable, Codable, Identifiable {
    public var id: AlbumistID
    public var version: Int
    public var name: String
    public var area: OrganizationArea
    public var condition: RuleCondition
    /// Assets explicitly excluded from this rule.
    public var excludedAssets: Set<AssetID>
    public var target: RuleTarget
    /// `nil` = inherit from area / global setting.
    public var automationMode: AutomationMode?
    public var priority: Int
    public var isEnabled: Bool
    public var updatedAt: Date

    public init(
        id: AlbumistID = AlbumistID(),
        version: Int = 1,
        name: String,
        area: OrganizationArea,
        condition: RuleCondition,
        excludedAssets: Set<AssetID> = [],
        target: RuleTarget,
        automationMode: AutomationMode? = nil,
        priority: Int = 0,
        isEnabled: Bool = true,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.version = version
        self.name = name
        self.area = area
        self.condition = condition
        self.excludedAssets = excludedAssets
        self.target = target
        self.automationMode = automationMode
        self.priority = priority
        self.isEnabled = isEnabled
        self.updatedAt = updatedAt
    }
}

/// Decides whether a planned change may run automatically (prompt §8).
public struct AutomationPolicy: Sendable, Hashable, Codable {
    public var globalMode: AutomationMode
    public var areaModes: [OrganizationArea: AutomationMode]
    public var albumModes: [CollectionID: AutomationMode]

    public init(
        globalMode: AutomationMode = .suggestOnly,
        areaModes: [OrganizationArea: AutomationMode] = [:],
        albumModes: [CollectionID: AutomationMode] = [:]
    ) {
        self.globalMode = globalMode
        self.areaModes = areaModes
        self.albumModes = albumModes
    }

    public enum ChangeKind: Sendable, Hashable {
        case extendConfirmedAlbum(CollectionID)
        case createAlbumFromApprovedRule
        case restructure // rename, move, merge, remove
    }

    public enum Verdict: String, Sendable, Hashable { case automatic, needsConfirmation }

    /// Most specific mode wins: album > rule > area > global.
    public func effectiveMode(area: OrganizationArea, album: CollectionID? = nil, rule: OrganizationRule? = nil) -> AutomationMode {
        if let album, let m = albumModes[album] { return m }
        if let m = rule?.automationMode { return m }
        if let m = areaModes[area] { return m }
        return globalMode
    }

    public func verdict(
        for change: ChangeKind,
        area: OrganizationArea,
        reliability: Reliability,
        isSensitive: Bool,
        hasConflict: Bool,
        rule: OrganizationRule? = nil
    ) -> Verdict {
        // Never automatic: uncertain results, sensitive personal categories, conflicts,
        // and any structural change (prompt §8, Modus C).
        if hasConflict || isSensitive || area.isSensitive || reliability < .likely { return .needsConfirmation }
        let album: CollectionID? = if case .extendConfirmedAlbum(let id) = change { id } else { nil }
        let mode = effectiveMode(area: area, album: album, rule: rule)
        switch (change, mode) {
        case (.restructure, _): return .needsConfirmation
        case (_, .suggestOnly): return .needsConfirmation
        case (.extendConfirmedAlbum, .semiAutomatic), (.extendConfirmedAlbum, .automatic): return .automatic
        case (.createAlbumFromApprovedRule, .automatic): return rule != nil ? .automatic : .needsConfirmation
        case (.createAlbumFromApprovedRule, .semiAutomatic): return .needsConfirmation
        }
    }
}
