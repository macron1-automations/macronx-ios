import Foundation

nonisolated enum EndpointConfig {
    static let defaultHost = "http://localhost:3000"
    static let defaultPresetHosts = [defaultHost]

    private static let baseURLKey = "macronx.endpoint.baseURL"
    private static let savedHostsKey = "macronx.endpoint.savedHosts"

    /// Trims whitespace, defaults to `http://` when scheme is omitted,
    /// strips trailing slashes, and strips a trailing `/api/v1` suffix.
    static func normalizeURL(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return "" }

        let lower = value.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            value = "http://\(value)"
        }

        while value.hasSuffix("/") {
            value.removeLast()
        }

        if value.lowercased().hasSuffix("/api/v1") {
            value = String(value.dropLast(7))
        }

        while value.hasSuffix("/") {
            value.removeLast()
        }

        return value
    }

    static func isValidEndpoint(_ raw: String) -> Bool {
        let normalized = normalizeURL(raw)
        guard !normalized.isEmpty,
              let components = URLComponents(string: normalized),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            return false
        }
        return true
    }

    static func resolveURL(_ rawURL: String, baseURL: String) -> URL? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let lower = trimmed.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return URL(string: trimmed)
        }

        let normalizedBase = normalizeURL(baseURL)
        let separator = trimmed.hasPrefix("/") ? "" : "/"
        return URL(string: "\(normalizedBase)\(separator)\(trimmed)")
    }

    static func isSameOrigin(_ url: URL, as baseURLString: String) -> Bool {
        guard let base = URL(string: normalizeURL(baseURLString)),
              let urlHost = url.host?.lowercased(),
              let baseHost = base.host?.lowercased(),
              let urlScheme = url.scheme?.lowercased(),
              let baseScheme = base.scheme?.lowercased() else {
            return false
        }
        let urlPort = url.port ?? (urlScheme == "https" ? 443 : 80)
        let basePort = base.port ?? (baseScheme == "https" ? 443 : 80)
        return urlScheme == baseScheme && urlHost == baseHost && urlPort == basePort
    }

    static func displayHost(for urlString: String) -> String {
        let normalized = normalizeURL(urlString)
        guard let components = URLComponents(string: normalized),
              let host = components.host else {
            return normalized
        }
        if let port = components.port {
            return "\(host):\(port)"
        }
        return host
    }

    static func loadBaseURL(userDefaults: UserDefaults = .standard) -> String {
        let stored = userDefaults.string(forKey: baseURLKey) ?? defaultHost
        let normalized = normalizeURL(stored)
        return isValidEndpoint(normalized) ? normalized : defaultHost
    }

    static func saveBaseURL(_ raw: String, userDefaults: UserDefaults = .standard) {
        let normalized = normalizeURL(raw)
        userDefaults.set(normalized, forKey: baseURLKey)
    }

    static func loadSavedHosts(userDefaults: UserDefaults = .standard) -> [String] {
        var hosts = userDefaults.stringArray(forKey: savedHostsKey) ?? []
        for preset in defaultPresetHosts where !hosts.contains(preset) {
            hosts.append(preset)
        }
        return deduplicated(hosts)
    }

    static func saveSavedHosts(_ hosts: [String], userDefaults: UserDefaults = .standard) {
        userDefaults.set(deduplicated(hosts), forKey: savedHostsKey)
    }

    static func addSavedHost(_ raw: String, userDefaults: UserDefaults = .standard) -> [String] {
        let normalized = normalizeURL(raw)
        guard isValidEndpoint(normalized) else {
            return loadSavedHosts(userDefaults: userDefaults)
        }
        var hosts = loadSavedHosts(userDefaults: userDefaults)
        if !hosts.contains(normalized) {
            hosts.insert(normalized, at: 0)
        }
        saveSavedHosts(hosts, userDefaults: userDefaults)
        return hosts
    }

    static func removeSavedHost(_ raw: String, userDefaults: UserDefaults = .standard) -> [String] {
        let normalized = normalizeURL(raw)
        let hosts = loadSavedHosts(userDefaults: userDefaults).filter { $0 != normalized }
        saveSavedHosts(hosts, userDefaults: userDefaults)
        return hosts
    }

    private static func deduplicated(_ hosts: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for host in hosts {
            let normalized = normalizeURL(host)
            if isValidEndpoint(normalized), seen.insert(normalized).inserted {
                result.append(normalized)
            }
        }
        return result
    }
}
