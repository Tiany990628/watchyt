import Foundation

/// Personal server HLS streaming (Oracle backend remuxes YouTube adaptive
/// tracks to HLS). Single config point: change baseURL here if the backend
/// moves. The token lives in GeneratedSecrets.swift, which is gitignored
/// and written by CI from a GitHub Actions secret — never committed.
enum ServerStream {
    static let baseURL = "https://ns1.shielddns.us.ci:9443"

    static var isConfigured: Bool { !GeneratedSecrets.serverToken.isEmpty }

    static func url(videoID: String, quality: Int) -> URL? {
        guard isConfigured else { return nil }
        var components = URLComponents(string: "\(baseURL)/yt/\(videoID)/index.m3u8")
        components?.queryItems = [
            URLQueryItem(name: "q", value: "\(quality)"),
            URLQueryItem(name: "k", value: GeneratedSecrets.serverToken)
        ]
        return components?.url
    }
}
