import Foundation

nonisolated struct Inbox: Codable, Identifiable, Hashable, Sendable {
    let id: Int64
    let name: String
    let source: String
    let tag: String?
    let summary: String?
    let body: String?
    let createdAt: String
    let updatedAt: String?
    let attachments: [Attachment]
    let processed: Bool
    let archived: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case source
        case tag
        case summary
        case body
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case attachments
        case processed
        case archived
    }

    init(
        id: Int64,
        name: String = "",
        source: String = "",
        tag: String? = nil,
        summary: String? = nil,
        body: String? = nil,
        createdAt: String = "",
        updatedAt: String? = nil,
        attachments: [Attachment] = [],
        processed: Bool = false,
        archived: Bool = false
    ) {
        self.id = id
        self.name = name
        self.source = source
        self.tag = tag
        self.summary = summary
        self.body = body
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.attachments = attachments
        self.processed = processed
        self.archived = archived
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int64.self, forKey: .id)
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.source = try container.decodeIfPresent(String.self, forKey: .source) ?? ""
        self.tag = try container.decodeIfPresent(String.self, forKey: .tag)
        self.summary = try container.decodeIfPresent(String.self, forKey: .summary)
        self.body = try container.decodeIfPresent(String.self, forKey: .body)
        self.createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        self.updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt)
        self.attachments = try container.decodeIfPresent([Attachment].self, forKey: .attachments) ?? []
        self.processed = try container.decodeIfPresent(Bool.self, forKey: .processed) ?? false
        self.archived = try container.decodeIfPresent(Bool.self, forKey: .archived) ?? false
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "item #\(id)" : trimmed
    }

    var firstAudioID: Int64? {
        attachments.first(where: { $0.isAudio })?.id
    }

    var hasImage: Bool {
        attachments.contains(where: { $0.isImage })
    }

    var hasAudio: Bool {
        attachments.contains(where: { $0.isAudio })
    }
}

nonisolated struct Attachment: Codable, Identifiable, Hashable, Sendable {
    let id: Int64
    let filename: String
    let contentType: String
    let byteSize: Int64
    let url: String

    enum CodingKeys: String, CodingKey {
        case id
        case filename
        case contentType = "content_type"
        case byteSize = "byte_size"
        case url
    }

    init(
        id: Int64,
        filename: String = "",
        contentType: String = "",
        byteSize: Int64 = 0,
        url: String = ""
    ) {
        self.id = id
        self.filename = filename
        self.contentType = contentType
        self.byteSize = byteSize
        self.url = url
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int64.self, forKey: .id)
        self.filename = try container.decodeIfPresent(String.self, forKey: .filename) ?? ""
        self.contentType = try container.decodeIfPresent(String.self, forKey: .contentType) ?? ""
        self.byteSize = try container.decodeIfPresent(Int64.self, forKey: .byteSize) ?? 0
        self.url = try container.decodeIfPresent(String.self, forKey: .url) ?? ""
    }

    var isImage: Bool {
        contentType.lowercased().hasPrefix("image/")
    }

    var isAudio: Bool {
        contentType.lowercased().hasPrefix("audio/")
    }

    var typeTag: String {
        if isImage { return "[IMG]" }
        if isAudio { return "[AUD]" }
        return "[FILE]"
    }

    var systemImage: String {
        if isImage { return "photo" }
        if isAudio { return "waveform" }
        return "doc"
    }

    var sanitizedFilename: String {
        let base = filename
            .split(whereSeparator: { $0 == "/" || $0 == "\\" })
            .last
            .map(String.init)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return base.isEmpty ? "attachment" : base
    }
}

nonisolated struct Tag: Codable, Hashable, Identifiable, Sendable {
    let name: String
    let color: String?

    var id: String { name.lowercased() }

    init(name: String = "", color: String? = nil) {
        self.name = name
        self.color = color
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.color = try container.decodeIfPresent(String.self, forKey: .color)
    }
}

nonisolated struct APIErrorEnvelope: Decodable, Sendable {
    let error: String?
    let message: String?
    let details: [String]?
}
