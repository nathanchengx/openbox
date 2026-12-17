import Foundation

/// Only the person at the Mac can choose a model. Never accept a server URL
/// or arbitrary model name from a paired browser.
enum Ollama {
    private struct Catalog: Decodable {
        struct Entry: Decodable {
            let name: String
            let remote_host: String?
            let remote_model: String?
        }
        let models: [Entry]
    }

    static func localModels() async throws -> [String] {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 3
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        let client = URLSession(configuration: configuration)
        defer { client.invalidateAndCancel() }
        let url = URL(string: "http://127.0.0.1:11434/api/tags")!
        let (data, response) = try await client.data(from: url)
        guard response.url == url, (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.cannotConnectToHost)
        }
        return try names(from: data)
    }

    static func names(from data: Data) throws -> [String] {
        let entries = try JSONDecoder().decode(Catalog.self, from: data).models
        return entries.compactMap { entry -> String? in
            let name = entry.name
            guard entry.remote_host == nil, entry.remote_model == nil,
                  !name.lowercased().contains("cloud"),
                  name.range(of: "^[a-zA-Z0-9][a-zA-Z0-9_./:-]{0,180}$", options: .regularExpression) != nil
            else { return nil }
            return name
        }.sorted()
    }
}
