import Foundation

nonisolated enum IndexView: String, CaseIterable, Identifiable, Hashable, Sendable {
    case processed
    case archived

    var id: String { rawValue }

    var title: String {
        switch self {
        case .processed: return "Processed"
        case .archived: return "Archived"
        }
    }

    var systemImage: String {
        switch self {
        case .processed: return "tray.full"
        case .archived: return "archivebox"
        }
    }

    var toggled: IndexView {
        switch self {
        case .processed: return .archived
        case .archived: return .processed
        }
    }

    func matches(_ inbox: Inbox) -> Bool {
        switch self {
        case .processed: return inbox.processed && !inbox.archived
        case .archived: return inbox.archived
        }
    }
}

nonisolated enum SidebarSelection: Hashable, Identifiable, Sendable {
    case view(IndexView)
    case tag(String)

    var id: String {
        switch self {
        case .view(let view):
            return "view:\(view.rawValue)"
        case .tag(let name):
            return "tag:\(name.lowercased())"
        }
    }
}

nonisolated enum InboxFilter {
    /// Mirrors `macronx-tui/src/app.rs::rebuild_tags`:
    /// Returns only tags that exist on inboxes matching `view`, sorted case-insensitively,
    /// preserving metadata/colors from `apiTags`.
    static func availableTags(
        inboxes: [Inbox],
        apiTags: [Tag],
        view: IndexView
    ) -> [Tag] {
        var seen = Set<String>()
        var result: [Tag] = []

        for inbox in inboxes where view.matches(inbox) {
            guard let rawTag = inbox.tag?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawTag.isEmpty else {
                continue
            }
            let key = rawTag.lowercased()
            guard seen.insert(key).inserted else { continue }

            if let match = apiTags.first(where: { $0.name.lowercased() == key }) {
                result.append(match)
            } else {
                result.append(Tag(name: rawTag, color: nil))
            }
        }

        result.sort { $0.name.lowercased() < $1.name.lowercased() }
        return result
    }

    /// Mirrors `macronx-tui/src/app.rs::apply_filter`, plus optional local search query.
    static func filteredInboxes(
        inboxes: [Inbox],
        view: IndexView,
        selectedTag: String?,
        searchQuery: String = ""
    ) -> [Inbox] {
        let normalizedTag = selectedTag?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return inboxes.filter { inbox in
            guard view.matches(inbox) else { return false }

            if let normalizedTag, !normalizedTag.isEmpty {
                let inboxTag = inbox.tag?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
                if inboxTag != normalizedTag { return false }
            }

            if !query.isEmpty {
                let haystack = [
                    inbox.name,
                    inbox.summary ?? "",
                    inbox.source,
                    inbox.tag ?? "",
                    inbox.body ?? ""
                ]
                return haystack.contains { $0.lowercased().contains(query) }
            }

            return true
        }
    }

    static func retainTagIfAvailable(_ selectedTag: String?, in tags: [Tag]) -> String? {
        guard let selectedTag else { return nil }
        let key = selectedTag.lowercased()
        return tags.first(where: { $0.name.lowercased() == key })?.name
    }
}
