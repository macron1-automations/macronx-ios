import Foundation

nonisolated enum MacronXAPIError: LocalizedError, Sendable {
    case invalidEndpoint(String)
    case missingToken
    case unauthorized
    case network(String)
    case http(statusCode: Int, message: String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint(let value):
            return "Invalid endpoint URL: \(value)"
        case .missingToken:
            return "API token is not configured. Open Settings to add your Bearer token."
        case .unauthorized:
            return "Unauthorized (401). Check your API token in Settings."
        case .network(let message):
            return message
        case .http(let statusCode, let message):
            return "Server returned \(statusCode): \(message)"
        case .decoding(let message):
            return "Failed to decode server response: \(message)"
        }
    }

    var isUnauthorized: Bool {
        if case .unauthorized = self { return true }
        if case .http(let code, _) = self { return code == 401 }
        return false
    }
}

nonisolated struct ConnectionTestResult: Equatable, Sendable {
    let inboxCount: Int
    let tagCount: Int
}

actor MacronXAPIClient {
    private var baseURL: String
    private var apiToken: String
    private let session: URLSession
    private let decoder: JSONDecoder

    init(baseURL: String, apiToken: String, session: URLSession = .shared) {
        self.baseURL = EndpointConfig.normalizeURL(baseURL)
        self.apiToken = apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        self.session = session
        self.decoder = JSONDecoder()
    }

    func updateConfiguration(baseURL: String, apiToken: String) {
        self.baseURL = EndpointConfig.normalizeURL(baseURL)
        self.apiToken = apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Connection Test

    func testConnection(baseURL candidateURL: String, apiToken candidateToken: String) async throws -> ConnectionTestResult {
        let normalized = EndpointConfig.normalizeURL(candidateURL)
        let trimmedToken = candidateToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard EndpointConfig.isValidEndpoint(normalized) else {
            throw MacronXAPIError.invalidEndpoint(candidateURL)
        }
        guard !trimmedToken.isEmpty else {
            throw MacronXAPIError.missingToken
        }

        let inboxesURL = try makeURL(path: "/api/v1/inboxes", baseURL: normalized)
        let tagsURL = try makeURL(path: "/api/v1/tags", baseURL: normalized)

        let inboxesData = try await send(makeJSONRequest(url: inboxesURL, method: "GET", token: trimmedToken))
        let inboxes = try decode([Inbox].self, from: inboxesData)

        let tagsData = try await send(makeJSONRequest(url: tagsURL, method: "GET", token: trimmedToken))
        let tags = try decode([Tag].self, from: tagsData)

        return ConnectionTestResult(inboxCount: inboxes.count, tagCount: tags.count)
    }

    // MARK: - Inboxes

    func listInboxes() async throws -> [Inbox] {
        try ensureConfigured()
        let url = try makeURL(path: "/api/v1/inboxes")
        let data = try await send(makeJSONRequest(url: url, method: "GET", token: apiToken))
        return try decode([Inbox].self, from: data)
    }

    func getInbox(id: Int64) async throws -> Inbox {
        try ensureConfigured()
        let url = try makeURL(path: "/api/v1/inboxes/\(id)")
        let data = try await send(makeJSONRequest(url: url, method: "GET", token: apiToken))
        return try decode(Inbox.self, from: data)
    }

    func archiveInbox(id: Int64) async throws -> Inbox {
        try ensureConfigured()
        let url = try makeURL(path: "/api/v1/inboxes/\(id)/archive")
        let data = try await send(makeJSONRequest(url: url, method: "PATCH", token: apiToken))
        return try decode(Inbox.self, from: data)
    }

    func unarchiveInbox(id: Int64) async throws -> Inbox {
        try ensureConfigured()
        let url = try makeURL(path: "/api/v1/inboxes/\(id)/unarchive")
        let data = try await send(makeJSONRequest(url: url, method: "PATCH", token: apiToken))
        return try decode(Inbox.self, from: data)
    }

    // MARK: - Tags

    func listTags() async throws -> [Tag] {
        try ensureConfigured()
        let url = try makeURL(path: "/api/v1/tags")
        let data = try await send(makeJSONRequest(url: url, method: "GET", token: apiToken))
        return try decode([Tag].self, from: data)
    }

    // MARK: - Attachments

    func fetchBytes(urlString: String) async throws -> Data {
        guard let resolvedURL = EndpointConfig.resolveURL(urlString, baseURL: baseURL) else {
            throw MacronXAPIError.invalidEndpoint(urlString)
        }

        var request = URLRequest(url: resolvedURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 60

        // Only send the Bearer token to the configured API origin so signed
        // external storage URLs never receive our API credentials.
        if !apiToken.isEmpty && EndpointConfig.isSameOrigin(resolvedURL, as: baseURL) {
            request.setValue("Bearer \(apiToken)", forHTTPHeaderField: "Authorization")
        }

        return try await send(request)
    }

    // MARK: - Helpers

    private func ensureConfigured() throws {
        guard EndpointConfig.isValidEndpoint(baseURL) else {
            throw MacronXAPIError.invalidEndpoint(baseURL)
        }
        guard !apiToken.isEmpty else {
            throw MacronXAPIError.missingToken
        }
    }

    private func makeURL(path: String, baseURL overrideBase: String? = nil) throws -> URL {
        let base = overrideBase ?? self.baseURL
        guard EndpointConfig.isValidEndpoint(base),
              var components = URLComponents(string: base) else {
            throw MacronXAPIError.invalidEndpoint(base)
        }
        let existingPath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = existingPath + path
        guard let url = components.url else {
            throw MacronXAPIError.invalidEndpoint("\(base)\(path)")
        }
        return url
    }

    private func makeJSONRequest(url: URL, method: String, token: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw MacronXAPIError.network(error.localizedDescription)
        } catch {
            throw MacronXAPIError.network("Failed to connect to server: \(error.localizedDescription)")
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw MacronXAPIError.network("Invalid server response.")
        }

        if httpResponse.statusCode == 401 {
            throw MacronXAPIError.unauthorized
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            if let apiError = try? decoder.decode(APIErrorEnvelope.self, from: data) {
                let base = apiError.error ?? apiError.message ?? "Request failed"
                let details = (apiError.details ?? []).joined(separator: ", ")
                let message = details.isEmpty ? base : "\(base) (\(details))"
                throw MacronXAPIError.http(statusCode: httpResponse.statusCode, message: message)
            }
            let fallback = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Request failed"
            throw MacronXAPIError.http(
                statusCode: httpResponse.statusCode,
                message: fallback.isEmpty ? "Request failed" : String(fallback.prefix(300))
            )
        }

        return data
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try decoder.decode(type, from: data)
        } catch {
            let preview = String(data: data.prefix(400), encoding: .utf8) ?? "<binary>"
            throw MacronXAPIError.decoding("\(error.localizedDescription) (\(preview))")
        }
    }
}
