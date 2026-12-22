import Foundation
import Observation
import SwiftUI
import UIKit

enum ConnectionState: Equatable {
    case unknown
    case connecting
    case connected
    case needsToken
    case unauthorized
    case failed(String)

    var isError: Bool {
        switch self {
        case .failed, .unauthorized: return true
        default: return false
        }
    }
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let isError: Bool
}

enum AssetLoadState: Equatable {
    case loading
    case ready
    case failed(String)
}

enum ActiveSheet: Identifiable {
    case settings
    case attachments(inbox: Inbox)

    var id: String {
        switch self {
        case .settings: return "settings"
        case .attachments(let inbox): return "attachments:\(inbox.id)"
        }
    }
}

@MainActor
@Observable
final class MacronXStore {
    // Configuration
    var baseURL: String
    var apiToken: String
    var savedHosts: [String]
    var connectionState: ConnectionState = .unknown

    // Server Data
    var inboxes: [Inbox] = []
    var apiTags: [Tag] = []
    var availableTags: [Tag] = []
    var filteredInboxes: [Inbox] = []
    var currentInbox: Inbox?

    // Selection & Filters
    var indexView: IndexView = .processed
    var selectedTag: String?
    var selectedInboxID: Int64?
    var searchQuery: String = ""

    // Attachments & Media (lazy per attachment ID, mirroring macronx-tui)
    var selectedAttachmentID: Int64?
    var assetStates: [Int64: AssetLoadState] = [:]
    var rawBytesCache: [Int64: Data] = [:]
    var previewFileURL: URL?
    let audio = AudioPlaybackManager()

    // UI State
    var isBootstrapping = true
    var isLoadingList = false
    var isLoadingDetail = false
    var isInspectorVisible = true
    var toast: ToastMessage?
    var presentedSheet: ActiveSheet?

    private let client: MacronXAPIClient
    private var detailTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var downloadTasks: [Int64: Task<Void, Never>] = [:]
    private var hasBootstrapped = false

    init() {
        let initialURL = EndpointConfig.loadBaseURL()
        let initialToken = TokenStore.loadToken()
        self.baseURL = initialURL
        self.apiToken = initialToken
        self.savedHosts = EndpointConfig.loadSavedHosts()
        self.client = MacronXAPIClient(baseURL: initialURL, apiToken: initialToken)
    }

    // MARK: - Computed Properties

    var hasToken: Bool {
        !apiToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var currentListTitle: String {
        if let tag = selectedTag {
            return tag
        }
        return indexView.title
    }

    var processedCount: Int {
        inboxes.filter { IndexView.processed.matches($0) }.count
    }

    var archivedCount: Int {
        inboxes.filter { IndexView.archived.matches($0) }.count
    }

    func count(forTag tagName: String) -> Int {
        let key = tagName.lowercased()
        return inboxes.filter {
            indexView.matches($0) && ($0.tag?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key)
        }.count
    }

    var selectedInboxSummary: Inbox? {
        guard let id = selectedInboxID else { return nil }
        return inboxes.first(where: { $0.id == id })
    }

    var activeAttachments: [Attachment] {
        guard let id = selectedInboxID,
              let detail = currentInbox,
              detail.id == id else {
            return []
        }
        return detail.attachments
    }

    var selectedAttachment: Attachment? {
        let attachments = activeAttachments
        guard !attachments.isEmpty else { return nil }
        if let id = selectedAttachmentID,
           let match = attachments.first(where: { $0.id == id }) {
            return match
        }
        return attachments.first
    }

    var hasAudioToPlay: Bool {
        audio.activeAttachmentID != nil || activeAttachments.contains(where: { $0.isAudio })
    }

    func tagColor(for tagName: String?) -> Color {
        guard let key = tagName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !key.isEmpty else {
            return .secondary
        }
        let raw = apiTags.first(where: { $0.name.lowercased() == key })?.color
            ?? availableTags.first(where: { $0.name.lowercased() == key })?.color
        return TagPalette.color(for: raw)
    }

    func image(for attachmentID: Int64) -> UIImage? {
        guard let data = rawBytesCache[attachmentID] else { return nil }
        return UIImage(data: data)
    }

    // MARK: - Bootstrap & Settings

    func bootstrapIfNeeded() async {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true
        defer { isBootstrapping = false }

        guard hasToken else {
            connectionState = .needsToken
            presentedSheet = .settings
            return
        }

        await reloadAll()
        if connectionState == .unauthorized {
            presentedSheet = .settings
        }
    }

    func testConnection(to rawURL: String, token: String) async -> Result<ConnectionTestResult, Error> {
        do {
            let result = try await client.testConnection(baseURL: rawURL, apiToken: token)
            return .success(result)
        } catch {
            return .failure(error)
        }
    }

    func applySettings(endpoint rawURL: String, token rawToken: String) async {
        let normalized = EndpointConfig.normalizeURL(rawURL)
        guard EndpointConfig.isValidEndpoint(normalized) else {
            showToast("Invalid server endpoint URL", isError: true)
            return
        }

        let trimmedToken = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        EndpointConfig.saveBaseURL(normalized)
        TokenStore.saveToken(trimmedToken)

        self.baseURL = normalized
        self.apiToken = trimmedToken
        self.savedHosts = EndpointConfig.addSavedHost(normalized)

        await client.updateConfiguration(baseURL: normalized, apiToken: trimmedToken)

        // Reset cached data when switching server/credentials
        audio.stop()
        cancelAllDownloads()
        rawBytesCache.removeAll()
        assetStates.removeAll()
        selectedInboxID = nil
        currentInbox = nil
        selectedAttachmentID = nil

        guard hasToken else {
            inboxes = []
            apiTags = []
            rebuildTagsAndFilter()
            connectionState = .needsToken
            showToast("API token cleared", isError: false)
            return
        }

        await reloadAll()
        if case .connected = connectionState {
            showToast("Connected to \(EndpointConfig.displayHost(for: normalized))", isError: false)
        }
    }

    func removeHost(_ host: String) {
        savedHosts = EndpointConfig.removeSavedHost(host)
    }

    // MARK: - Loading

    func reloadAll() async {
        guard hasToken else {
            connectionState = .needsToken
            return
        }

        isLoadingList = true
        if connectionState != .connected {
            connectionState = .connecting
        }
        defer { isLoadingList = false }

        do {
            let fetchedInboxes = try await client.listInboxes()
            let fetchedTags = (try? await client.listTags()) ?? apiTags

            self.inboxes = fetchedInboxes
            self.apiTags = fetchedTags
            self.connectionState = .connected
            rebuildTagsAndFilter()

            if let currentID = selectedInboxID,
               !inboxes.contains(where: { $0.id == currentID }) {
                selectedInboxID = nil
                currentInbox = nil
                audio.stop()
            }
        } catch let apiError as MacronXAPIError where apiError.isUnauthorized {
            connectionState = .unauthorized
            showToast(apiError.localizedDescription, isError: true)
        } catch {
            connectionState = .failed(error.localizedDescription)
            showToast("Error loading inboxes: \(error.localizedDescription)", isError: true)
        }
    }

    func loadDetail(id: Int64) async {
        isLoadingDetail = true
        defer { isLoadingDetail = false }

        do {
            let detail = try await client.getInbox(id: id)
            guard selectedInboxID == id else { return }

            audio.stop()
            currentInbox = detail

            // Update matching summary row in place with fresh server data.
            if let idx = inboxes.firstIndex(where: { $0.id == id }) {
                inboxes[idx] = detail
                rebuildTagsAndFilter(preserveSelection: true)
            }

            if let firstAtt = detail.attachments.first {
                selectedAttachmentID = firstAtt.id
                if isInspectorVisible {
                    requestAttachment(firstAtt)
                }
            } else {
                selectedAttachmentID = nil
            }
        } catch is CancellationError {
            // Ignored when switching rapidly between items.
        } catch let apiError as MacronXAPIError where apiError.isUnauthorized {
            connectionState = .unauthorized
            showToast(apiError.localizedDescription, isError: true)
        } catch {
            showToast("Error loading inbox: \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Selection & Filtering

    func selectView(_ view: IndexView) {
        if indexView == view { return }
        indexView = view
        rebuildTagsAndFilter()
    }

    func toggleIndexView() {
        indexView = indexView.toggled
        rebuildTagsAndFilter()
    }

    func selectTag(_ tagName: String?) {
        selectedTag = tagName
        applyFilter()
    }

    func setSearchQuery(_ query: String) {
        searchQuery = query
        applyFilter()
    }

    func selectInbox(id: Int64?) {
        guard selectedInboxID != id else { return }
        audio.stop()
        detailTask?.cancel()
        selectedInboxID = id
        selectedAttachmentID = nil

        guard let id else {
            currentInbox = nil
            return
        }

        currentInbox = nil
        detailTask = Task {
            await loadDetail(id: id)
        }
    }

    func selectAttachment(_ attachment: Attachment) {
        selectedAttachmentID = attachment.id
        requestAttachment(attachment)
    }

    func toggleInspector() {
        isInspectorVisible.toggle()
        if isInspectorVisible, let selected = selectedAttachment {
            requestAttachment(selected)
        }
    }

    private func rebuildTagsAndFilter(preserveSelection: Bool = false) {
        let previousTag = selectedTag
        availableTags = InboxFilter.availableTags(
            inboxes: inboxes,
            apiTags: apiTags,
            view: indexView
        )
        // Retain selected tag if it exists in the active view, otherwise fall back to All.
        selectedTag = InboxFilter.retainTagIfAvailable(previousTag, in: availableTags)
        applyFilter(preserveSelection: preserveSelection)
    }

    private func applyFilter(preserveSelection: Bool = false) {
        filteredInboxes = InboxFilter.filteredInboxes(
            inboxes: inboxes,
            view: indexView,
            selectedTag: selectedTag,
            searchQuery: searchQuery
        )

        if !preserveSelection,
           let currentID = selectedInboxID,
           !filteredInboxes.contains(where: { $0.id == currentID }) {
            // Mirror macronx-tui: clamp cleanly if the selected item was archived/filtered out.
            if let first = filteredInboxes.first {
                selectInbox(id: first.id)
            } else {
                audio.stop()
                selectedInboxID = nil
                currentInbox = nil
                selectedAttachmentID = nil
            }
        }
    }

    // MARK: - Archive / Unarchive

    func toggleArchive(inbox: Inbox) async {
        let isArchiving = !inbox.archived
        let label = inbox.displayName

        do {
            let updated: Inbox
            if isArchiving {
                updated = try await client.archiveInbox(id: inbox.id)
            } else {
                updated = try await client.unarchiveInbox(id: inbox.id)
            }

            if let idx = inboxes.firstIndex(where: { $0.id == inbox.id }) {
                inboxes[idx] = updated
            }
            if currentInbox?.id == inbox.id {
                currentInbox = updated
            }

            rebuildTagsAndFilter()
            showToast(isArchiving ? "Archived “\(label)”" : "Unarchived “\(label)”", isError: false)
        } catch let apiError as MacronXAPIError where apiError.isUnauthorized {
            connectionState = .unauthorized
            showToast(apiError.localizedDescription, isError: true)
        } catch {
            let verb = isArchiving ? "archiving" : "unarchiving"
            showToast("Error \(verb) inbox: \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Clipboard

    func copyBody(of inbox: Inbox) {
        guard let body = inbox.body, !body.isEmpty else {
            showToast("No body to copy", isError: true)
            return
        }
        UIPasteboard.general.string = body
        showToast("Copied \(body.count) characters", isError: false)
    }

    // MARK: - Lazy Attachment Downloads & Audio

    func requestAttachment(_ attachment: Attachment, autoPlayAudio: Bool = false) {
        if rawBytesCache[attachment.id] != nil {
            assetStates[attachment.id] = .ready
            if autoPlayAudio && attachment.isAudio {
                playCachedAudio(attachment)
            }
            return
        }
        guard downloadTasks[attachment.id] == nil else { return }
        guard !attachment.url.isEmpty else {
            assetStates[attachment.id] = .failed("Attachment URL is missing.")
            return
        }

        assetStates[attachment.id] = .loading
        let urlString = attachment.url
        let id = attachment.id

        downloadTasks[id] = Task { [weak self] in
            guard let self else { return }
            defer { self.downloadTasks.removeValue(forKey: id) }

            do {
                let data = try await self.client.fetchBytes(urlString: urlString)
                guard !Task.isCancelled else { return }
                self.rawBytesCache[id] = data
                self.assetStates[id] = .ready
                if autoPlayAudio && attachment.isAudio && self.selectedAttachment?.id == id {
                    self.playCachedAudio(attachment)
                }
            } catch is CancellationError {
                self.assetStates.removeValue(forKey: id)
            } catch {
                self.assetStates[id] = .failed(error.localizedDescription)
            }
        }
    }

    func toggleAudioPlayback() {
        let target: Attachment?
        if let selected = selectedAttachment, selected.isAudio {
            target = selected
        } else {
            target = activeAttachments.first(where: { $0.isAudio })
        }

        guard let attachment = target else {
            showToast("No audio attachments", isError: false)
            return
        }

        selectedAttachmentID = attachment.id
        if audio.activeAttachmentID == attachment.id {
            audio.togglePlayPause()
            return
        }

        if rawBytesCache[attachment.id] != nil {
            playCachedAudio(attachment)
        } else {
            showToast("Loading audio…", isError: false)
            requestAttachment(attachment, autoPlayAudio: true)
        }
    }

    func playAttachment(_ attachment: Attachment) {
        selectedAttachmentID = attachment.id
        if rawBytesCache[attachment.id] != nil {
            playCachedAudio(attachment)
        } else {
            requestAttachment(attachment, autoPlayAudio: true)
        }
    }

    private func playCachedAudio(_ attachment: Attachment) {
        guard let data = rawBytesCache[attachment.id] else { return }
        audio.loadAndPlay(attachmentID: attachment.id, data: data, filename: attachment.sanitizedFilename)
        if let error = audio.lastError {
            showToast(error, isError: true)
        }
    }

    func openAttachmentPreview(_ attachment: Attachment) async {
        if rawBytesCache[attachment.id] == nil {
            requestAttachment(attachment)
            await downloadTasks[attachment.id]?.value
        }
        guard let data = rawBytesCache[attachment.id] else {
            if case .failed(let message) = assetStates[attachment.id] {
                showToast("Open failed: \(message)", isError: true)
            } else {
                showToast("Attachment not downloaded yet", isError: true)
            }
            return
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacronXAttachments", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let fileURL = directory.appendingPathComponent("\(attachment.id)-\(attachment.sanitizedFilename)")
            try data.write(to: fileURL, options: .atomic)
            previewFileURL = fileURL
        } catch {
            showToast("Open failed: \(error.localizedDescription)", isError: true)
        }
    }

    func temporaryFileURL(for attachment: Attachment) -> URL? {
        guard let data = rawBytesCache[attachment.id] else { return nil }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacronXAttachments", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = directory.appendingPathComponent("\(attachment.id)-\(attachment.sanitizedFilename)")
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            try? data.write(to: fileURL, options: .atomic)
        }
        return fileURL
    }

    private func cancelAllDownloads() {
        for task in downloadTasks.values {
            task.cancel()
        }
        downloadTasks.removeAll()
    }

    // MARK: - Toasts

    func showToast(_ text: String, isError: Bool) {
        toastTask?.cancel()
        toast = ToastMessage(text: text, isError: isError)
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(isError ? 4.0 : 2.5))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    func dismissToast() {
        toastTask?.cancel()
        toast = nil
    }
}
