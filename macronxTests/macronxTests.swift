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

    @Test func parsesDividersAndRespectsCodeFences() {
        let md = """
        ---
        ***
        ___
        - - -
        --
        ```md
        ---
        ```
        """
        let blocks = MarkdownBlockParser.parse(md)
        #expect(blocks.count == 6)

        for index in 0..<4 {
            if case .divider = blocks[index] {
                // expected
            } else {
                Issue.record("Expected divider at index \(index), got \(blocks[index])")
            }
        }

        if case .text(_, let text) = blocks[4] {
            #expect(text == "--")
        } else {
            Issue.record("Expected '--' to remain text")
        }

        if case .codeBlock(_, let lang, let code) = blocks[5] {
            #expect(lang == "md")
            #expect(code == "---")
        } else {
            Issue.record("Expected code block containing literal divider")
        }
    }

    @Test func parsesUnorderedAndOrderedListItems() {
        let md = """
        - First bullet
          * Nested star
            + Deep plus
        1. First step
        2) Second step
          10. Indented step
        *italic* and **bold**
        3.14 is a number
        - - -
        """
        let blocks = MarkdownBlockParser.parse(md)
        #expect(blocks.count == 9)

        let expectedItems: [(Int, MarkdownListMarker, String)] = [
            (0, .bullet, "First bullet"),
            (1, .bullet, "Nested star"),
            (2, .bullet, "Deep plus"),
            (0, .ordered(1), "First step"),
            (0, .ordered(2), "Second step"),
            (1, .ordered(10), "Indented step")
        ]

        for (index, expected) in expectedItems.enumerated() {
            if case .listItem(_, let indent, let marker, let text) = blocks[index] {
                #expect(indent == expected.0)
                #expect(marker == expected.1)
                #expect(text == expected.2)
            } else {
                Issue.record("Expected list item at index \(index), got \(blocks[index])")
            }
        }

        if case .text(_, let text) = blocks[6] {
            #expect(text == "*italic* and **bold**")
        } else {
            Issue.record("Expected emphasis line to remain text")
        }

        if case .text(_, let text) = blocks[7] {
            #expect(text == "3.14 is a number")
        } else {
            Issue.record("Expected decimal line to remain text")
        }

        if case .divider = blocks[8] {
            // expected
        } else {
            Issue.record("Expected '- - -' to parse as divider")
        }
    }

    @Test func parsesTablesWithAlignmentsAndEscapes() {
        let md = """
        | Item | Status | Count |
        | :--- | :---: | ---: |
        | Alpha \\| Beta | `ok | ready` | 3 |
        | Gamma | Pending |
        | Delta | Done | 7 | extra |
        """
        let blocks = MarkdownBlockParser.parse(md)
        #expect(blocks.count == 1)

        if case .table(_, let headers, let alignments, let rows) = blocks[0] {
            #expect(headers == ["Item", "Status", "Count"])
            #expect(alignments == [.leading, .center, .trailing])
            #expect(rows == [
                ["Alpha | Beta", "`ok | ready`", "3"],
                ["Gamma", "Pending", ""],
                ["Delta", "Done", "7"]
            ])
        } else {
            Issue.record("Expected table block, got \(blocks)")
        }
    }

    @Test func parsesTablesWithoutOuterPipesAndRejectsPlainDividerSequence() {
        let md = """
        Name | Value
        --- | ---
        Host | localhost

        Heading line
        ---
        ```
        A | B
        --- | ---
        1 | 2
        ```
        """
        let blocks = MarkdownBlockParser.parse(md)
        #expect(blocks.count == 5)

        if case .table(_, let headers, let alignments, let rows) = blocks[0] {
            #expect(headers == ["Name", "Value"])
            #expect(alignments == [.leading, .leading])
            #expect(rows == [["Host", "localhost"]])
        } else {
            Issue.record("Expected table without outer pipes")
        }

        if case .spacer = blocks[1] {
            // expected
        } else {
            Issue.record("Expected spacer")
        }

        if case .text(_, let text) = blocks[2] {
            #expect(text == "Heading line")
        } else {
            Issue.record("Expected plain text before divider")
        }

        if case .divider = blocks[3] {
            // expected
        } else {
            Issue.record("Expected divider after plain text")
        }

        if case .codeBlock = blocks[4] {
            // expected
        } else {
            Issue.record("Expected fenced table to stay a code block")
        }
    }
}
