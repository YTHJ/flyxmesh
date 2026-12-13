import CoreFoundation
import Foundation

/// Lightweight App Group state access for widgets and their intents.
enum WidgetStore {
    static let configChangedNotification = "io.flyxmesh.ios.configChanged"
    static let defaultAppGroup = "group.io.flyxmesh.ios"

    struct Snapshot: Decodable {
        enum State: String, Decodable { case stopped, starting, running, stopping, failed }
        struct Sample: Decodable {
            let date: Date
            let uploadedBytes: Int64
            let downloadedBytes: Int64
        }

        struct Totals: Decodable {
            let uploadedBytes: Int64
            let downloadedBytes: Int64
        }

        let startedAt: Date?
        let updatedAt: Date?
        let totals: Totals?
        let state: State
        let engine: String
        let mode: String
        let activeNodeName: String?
        let activeFeedID: String?
        let samples: [Sample]

        /// Tunnel heartbeat updates `tunnel.json` every second while active.
        /// Treat an active state without a recent heartbeat as stopped so widgets never stick on "已连接".
        static let staleInterval: TimeInterval = 45

        func effectiveState(at now: Date = .now) -> State {
            switch state {
            case .running, .starting, .stopping:
                if let updatedAt, now.timeIntervalSince(updatedAt) > Self.staleInterval {
                    return .stopped
                }
                return state
            case .stopped, .failed:
                return state
            }
        }
    }

    struct Config: Decodable {
        struct Profile: Decodable {
            let id: String
            let name: String
            let feed: String
            let source: String?
            let protocolName: String?

            enum CodingKeys: String, CodingKey {
                case id, name, feed, source
                case protocolName = "protocol"
            }
        }

        struct Meta: Decodable {
            let uploadBytes: Int64?
            let downloadBytes: Int64?
            let totalBytes: Int64?

            enum CodingKeys: String, CodingKey {
                case uploadBytes = "upload_bytes"
                case downloadBytes = "download_bytes"
                case totalBytes = "total_bytes"
            }
        }

        struct Group: Decodable {
            let name: String
            let type: String
            let current: String?
            let members: [String]
        }

        struct Feed: Decodable {
            let id: String
            let name: String
            let kind: String
            let meta: Meta?
            let defaultTarget: String?
            let groups: [Group]?
            let clashGroups: [Group]?

            enum CodingKeys: String, CodingKey {
                case id, name, kind, groups
                case meta = "subscription"
                case clashGroups = "clash_groups"
                case defaultTarget = "default_target"
            }
        }

        var engine: String = "https"
        var mode: String = "rule"
        var active: String = ""
        var activeFeedID: String?
        var groupSelections: [String: String]?
        var profiles: [Profile] = []
        var feeds: [Feed] = []

        var activeProfile: Profile? {
            let candidates = profiles.filter { $0.feed == (activeFeedID ?? "") }
            return candidates.first { $0.id == active }
        }

        var activeFeed: Feed? { feeds.first { $0.id == activeFeedID } }

        var activeNodeName: String? {
            guard let feed = activeFeed, engine == "mihomo" || engine == "singbox" else { return activeProfile?.name }
            let groups: [Group]
            if engine == "mihomo" {
                groups = feed.clashGroups ?? (["clash", "singbox"].contains(feed.kind) ? feed.groups ?? [] : [])
            } else {
                let hasNativeNodes = profiles.contains { $0.feed == feed.id && $0.source == "singbox" }
                groups = feed.kind == "flyx" && !hasNativeNodes ? feed.clashGroups ?? feed.groups ?? [] : feed.groups ?? []
            }
            let selectors = groups.filter { $0.type == "selector" }
            let primary = ["代理", "节点选择", "PROXY", feed.defaultTarget].compactMap { $0 }
                .lazy.compactMap { name in selectors.first { $0.name.caseInsensitiveCompare(name) == .orderedSame } }.first
                ?? selectors.first ?? groups.first { $0.type != "direct" }
            var group = primary
            var visited = Set<String>()
            while let current = group, visited.insert(current.name).inserted {
                if current.type == "direct" { return "DIRECT" }
                let picked = groupSelections?[current.name].flatMap { current.members.contains($0) ? $0 : nil }
                guard let member = picked ?? current.current ?? (current.type == "selector" ? current.members.first : nil)
                else { return current.name }
                group = groups.first { $0.name == member }
                if group == nil { return member }
            }
            return primary?.name ?? activeProfile?.name
        }
    }

    static func load() -> (Snapshot?, Config) {
        guard let dir = sharedDirectory() else { return (nil, Config()) }
        let decoder = JSONDecoder()
        let snapshot = (try? Data(contentsOf: dir.appendingPathComponent("tunnel.json")))
            .flatMap { try? decoder.decode(Snapshot.self, from: $0) }
        let config = (try? Data(contentsOf: dir.appendingPathComponent("config.json")))
            .flatMap { try? decoder.decode(Config.self, from: $0) } ?? Config()
        return (snapshot, config)
    }

    @discardableResult
    static func updateMode(_ mode: String) -> String? {
        guard ["rule", "global", "direct"].contains(mode) else { return nil }
        return changeMode { _ in mode }
    }

    @discardableResult
    static func cycleMode() -> String? {
        changeMode { current in
            switch current {
            case "rule": "global"
            case "global": "direct"
            default: "rule"
            }
        }
    }

    private static func changeMode(_ select: (String) -> String) -> String? {
        guard let directory = sharedDirectory() else { return nil }
        let configURL = directory.appendingPathComponent("config.json")
        let snapshotURL = directory.appendingPathComponent("tunnel.json")
        let mode = try? SharedStateLock.withLock(in: directory) {
            var config = try readObject(configURL)
            let mode = select(config["mode"] as? String ?? "rule")
            config["mode"] = mode
            try writeObject(config, to: configURL)
            if var snapshot = try? readObject(snapshotURL) {
                snapshot["mode"] = mode
                try? writeObject(snapshot, to: snapshotURL)
            }
            return mode
        }
        if mode != nil {
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                CFNotificationName(configChangedNotification as CFString), nil, nil, true)
        }
        return mode
    }

    static func markStopped() {
        guard let directory = sharedDirectory() else { return }
        let snapshotURL = directory.appendingPathComponent("tunnel.json")
        _ = try? SharedStateLock.withLock(in: directory) {
            guard var snapshot = try? readObject(snapshotURL) else { return }
            let state = snapshot["state"] as? String
            guard state != "stopped", state != "failed" else { return }
            snapshot["state"] = "stopped"
            snapshot.removeValue(forKey: "startedAt")
            snapshot.removeValue(forKey: "localProxyPort")
            snapshot["samples"] = []
            snapshot["updatedAt"] = Date().timeIntervalSinceReferenceDate
            try? writeObject(snapshot, to: snapshotURL)
        }
    }

    private static func readObject(_ url: URL) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return object
    }

    private static func writeObject(_ object: [String: Any], to url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func engineShortTitle(_ raw: String) -> String {
        switch raw {
        case "https": return "HTTPS"
        case "mihomo": return "Mihomo"
        case "singbox": return "sing-box"
        case "xray": return "Xray"
        default: return raw
        }
    }

    static func modeTitle(_ raw: String) -> String {
        switch raw {
        case "global": return "全局"
        case "direct": return "直连"
        default: return "规则"
        }
    }

    private static func sharedDirectory() -> URL? {
        let files = FileManager.default
        for group in candidateAppGroups() {
            if let container = files.containerURL(forSecurityApplicationGroupIdentifier: group) {
                return container.appendingPathComponent("FlyxMesh", isDirectory: true)
            }
        }
        return try? files.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            .appendingPathComponent("FlyxMesh", isDirectory: true)
    }

    private static func candidateAppGroups(bundle: Bundle = .main) -> [String] {
        let bundleURL = bundle.bundleURL
        let isExtension = bundleURL.pathExtension == "appex"
        let hostURL = bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        let host = isExtension && hostURL.pathExtension == "app" ? Bundle(url: hostURL) : nil

        var candidates = ([bundle] + [host].compactMap { $0 }).flatMap { source -> [String] in
            guard let url = source.url(forResource: "embedded", withExtension: "mobileprovision"),
                  let data = try? Data(contentsOf: url) else { return [] }
            return parseProvisioningAppGroups(from: data)
        }
        if let identifier = host?.bundleIdentifier ?? bundle.bundleIdentifier {
            let base = isExtension && host == nil && identifier.hasSuffix(".widget")
                ? String(identifier.dropLast(".widget".count)) : identifier
            candidates.append("group.\(base)")
        }
        candidates.append(defaultAppGroup)
        var seen = Set<String>()
        return candidates.filter { seen.insert($0).inserted }
    }

    private static func parseProvisioningAppGroups(from data: Data) -> [String] {
        guard let start = data.range(of: Data("<plist".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.upperBound..<data.endIndex),
              let profile = (try? PropertyListSerialization.propertyList(
                from: data.subdata(in: start.lowerBound..<end.upperBound), options: [], format: nil
              )) as? [String: Any],
              let entitlements = profile["Entitlements"] as? [String: Any] else { return [] }
        return entitlements["com.apple.security.application-groups"] as? [String] ?? []
    }
}
