import Foundation
import Testing
@testable import macronx

struct EndpointConfigTests {
    @Test func normalizesURL() {
        #expect(EndpointConfig.normalizeURL("  localhost:3000/  ") == "http://localhost:3000")
        #expect(EndpointConfig.normalizeURL("http://192.168.1.20:3000/api/v1/") == "http://192.168.1.20:3000")
        #expect(EndpointConfig.normalizeURL("https://macronx.example.com/API/V1") == "https://macronx.example.com")
        #expect(EndpointConfig.normalizeURL("") == "")
    }

    @Test func validatesEndpoints() {
        #expect(EndpointConfig.isValidEndpoint("http://localhost:3000"))
        #expect(EndpointConfig.isValidEndpoint("192.168.1.5:3000"))
        #expect(EndpointConfig.isValidEndpoint("https://osint.internal"))
        #expect(!EndpointConfig.isValidEndpoint(""))
        #expect(!EndpointConfig.isValidEndpoint("ftp://localhost:3000"))
    }

    @Test func resolvesRelativeAndAbsoluteURLs() {
        let base = "http://localhost:3000"
        #expect(
            EndpointConfig.resolveURL("/rails/active_storage/blobs/1/photo.jpg", baseURL: base)?.absoluteString
                == "http://localhost:3000/rails/active_storage/blobs/1/photo.jpg"
        )
        #expect(
            EndpointConfig.resolveURL("https://cdn.example.com/audio.mp3", baseURL: base)?.absoluteString
                == "https://cdn.example.com/audio.mp3"
        )
    }

    @Test func detectsSameOrigin() {
        let base = "http://localhost:3000"
        let same = URL(string: "http://localhost:3000/api/v1/inboxes")!
        let differentHost = URL(string: "https://s3.amazonaws.com/bucket/file.jpg")!
        let differentPort = URL(string: "http://localhost:9000/file.jpg")!

        #expect(EndpointConfig.isSameOrigin(same, as: base))
        #expect(!EndpointConfig.isSameOrigin(differentHost, as: base))
        #expect(!EndpointConfig.isSameOrigin(differentPort, as: base))
    }

    @Test func persistsSavedHosts() {
        let suiteName = "macronx.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(EndpointConfig.loadSavedHosts(userDefaults: defaults) == [EndpointConfig.defaultHost])

        let added = EndpointConfig.addSavedHost("http://192.168.1.50:3000/", userDefaults: defaults)
        #expect(added.first == "http://192.168.1.50:3000")
        #expect(added.contains(EndpointConfig.defaultHost))

        let removed = EndpointConfig.removeSavedHost("http://192.168.1.50:3000", userDefaults: defaults)
        #expect(!removed.contains("http://192.168.1.50:3000"))
    }
}

struct MacronXModelsTests {
    @Test func decodesAttachmentsAndHelpers() throws {
        let json = """
        {
            "id": 42,
            "name": "Field Case",
            "source": "radiology",
            "attachments": [
                {
                    "id": 66,
                    "filename": "photo.jpg",
                    "content_type": "image/jpeg",
                    "byte_size": 5129556,
                    "url": "https://example.dev/photo.jpg"
                },
                {
                    "id": 67,
                    "filename": "voice-note.mp3",
                    "content_type": "audio/mpeg",
                    "byte_size": 1024,
                    "url": "https://example.dev/audio.mp3"
                }
            ]
        }
        """.data(using: .utf8)!

        let inbox = try JSONDecoder().decode(Inbox.self, from: json)
        #expect(inbox.attachments.count == 2)
        #expect(inbox.attachments[0].isImage)
        #expect(!inbox.attachments[0].isAudio)
        #expect(inbox.attachments[0].typeTag == "[IMG]")
        #expect(inbox.attachments[1].isAudio)
        #expect(inbox.attachments[1].typeTag == "[AUD]")
        #expect(inbox.attachments[1].byteSize == 1024)
        #expect(inbox.hasImage)
        #expect(inbox.hasAudio)
        #expect(inbox.firstAudioID == 67)
    }

    @Test func defaultsMissingFieldsAndHandlesNullStrings() throws {
        let json = """
        {
            "id": 1,
            "name": null,
            "source": null,
            "created_at": null
        }
        """.data(using: .utf8)!

        let inbox = try JSONDecoder().decode(Inbox.self, from: json)
        #expect(inbox.name == "")
        #expect(inbox.displayName == "item #1")
        #expect(inbox.source == "")
        #expect(inbox.createdAt == "")
        #expect(inbox.attachments.isEmpty)
        #expect(!inbox.processed)
        #expect(!inbox.archived)
    }
}

struct InboxFilteringTests {
    private func sampleInbox(id: Int64, processed: Bool, archived: Bool, tag: String?) -> Inbox {
        Inbox(id: id, name: "inbox-\(id)", source: "test", tag: tag, processed: processed, archived: archived)
    }

    @Test func processedAndArchivedViewsMatchStrictly() {
        let items = [
            sampleInbox(id: 1, processed: true, archived: false, tag: nil),
            sampleInbox(id: 2, processed: false, archived: false, tag: nil),
            sampleInbox(id: 3, processed: true, archived: true, tag: nil),
            sampleInbox(id: 4, processed: false, archived: true, tag: nil)
        ]

        let processed = InboxFilter.filteredInboxes(inboxes: items, view: .processed, selectedTag: nil)
        #expect(processed.map(\.id) == [1])

        let archived = InboxFilter.filteredInboxes(inboxes: items, view: .archived, selectedTag: nil)
        #expect(archived.map(\.id) == [3, 4])
    }

    @Test func tagsFilterDynamicallyByViewAndPreserveColors() {
        let items = [
            sampleInbox(id: 1, processed: true, archived: false, tag: "dev"),
            sampleInbox(id: 2, processed: true, archived: false, tag: "news"),
            sampleInbox(id: 3, processed: true, archived: true, tag: "audio-research"),
            sampleInbox(id: 4, processed: false, archived: true, tag: "audio-research")
        ]
        let apiTags = [
            Tag(name: "dev", color: "blue"),
            Tag(name: "news", color: "green"),
            Tag(name: "audio-research", color: "purple"),
            Tag(name: "empty-tag", color: nil)
        ]

        let processedTags = InboxFilter.availableTags(inboxes: items, apiTags: apiTags, view: .processed)
        #expect(processedTags.map(\.name) == ["dev", "news"])
        #expect(processedTags[0].color == "blue")
        #expect(processedTags[1].color == "green")

        let archivedTags = InboxFilter.availableTags(inboxes: items, apiTags: apiTags, view: .archived)
        #expect(archivedTags.map(\.name) == ["audio-research"])
        #expect(archivedTags[0].color == "purple")
    }

    @Test func tagRetentionAndFallback() {
        let tags = [Tag(name: "common"), Tag(name: "dev")]
        #expect(InboxFilter.retainTagIfAvailable("common", in: tags) == "common")
        #expect(InboxFilter.retainTagIfAvailable("archived-only", in: tags) == nil)
        #expect(InboxFilter.retainTagIfAvailable(nil, in: tags) == nil)
    }
}

struct FormattingTests {
    @Test func formatsDocumentedTimestamps() {
        let ts = "2026-06-12T20:40:00.000Z"
        #expect(Formatting.dateShort(ts) == "Jun 12, 2026")
        #expect(Formatting.dateTimeLong(ts) == "June 12, 2026 at 20:40 UTC")
        #expect(Formatting.dateTimeCompact(ts) == "2026-06-12 20:40")
        #expect(Formatting.dateShort("2026-06-02T09:05:00Z") == "Jun 2, 2026")
    }

    @Test func fallsBackOnInvalidTimestamps() {
        #expect(Formatting.dateShort("n/a") == "n/a")
        #expect(Formatting.dateTimeLong("") == "")
        #expect(Formatting.dateTimeCompact("2026-06-12") == "2026-06-12")
    }

    @Test func formatsSizesAndDurations() {
        #expect(Formatting.humanSize(512) == "512B")
        #expect(Formatting.humanSize(2048) == "2K")
        #expect(Formatting.humanSize(5_242_880) == "5.0M")
        #expect(Formatting.duration(125) == "02:05")
    }
}

struct MarkdownBlockParserTests {
    @Test func parsesHeadingsQuotesCodeAndText() {
        let md = """
        # Executive Brief
        This is **important** context.
        > Field note

        ```json
        {"key": "**literal**"}
        ```
        """
        let blocks = MarkdownBlockParser.parse(md)
        #expect(blocks.count == 6)

        if case .heading(_, let level, let text) = blocks[0] {
            #expect(level == 1)
            #expect(text == "Executive Brief")
        } else {
            Issue.record("Expected heading block")
        }

        if case .text(_, let text) = blocks[1] {
            #expect(text == "This is **important** context.")
        } else {
            Issue.record("Expected text block")
        }

        if case .blockquote(_, let text) = blocks[2] {
            #expect(text == "Field note")
        } else {
            Issue.record("Expected blockquote block")
        }

        if case .codeBlock(_, let lang, let code) = blocks[4] {
            #expect(lang == "json")
            #expect(code == "{\"key\": \"**literal**\"}")
        } else {
            Issue.record("Expected code block")
        }
    }
}
