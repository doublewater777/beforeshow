import Foundation
import UIKit

/// App-instance credentials for CloudBase functions (accountless).
struct BeforeShowAppCredentials: Equatable, Sendable {
    var appInstanceId: String
    var appSignature: String
}

enum BeforeShowCloudClientError: Error, Equatable {
    case networkFailure
}

/// Single CloudBase HTTP seam for iOS.
///
/// Owns root host, app credentials, and POST JSON transport.
/// Feature remotes such as link parsing map domain payloads only.
///
/// Deletion test: without this client, baseURL + signature + HTTP envelope scatter
/// across AddShowFlowViews and remote services.
struct BeforeShowCloudClient: Sendable {
    var rootURL: URL
    var credentials: BeforeShowAppCredentials
    var session: URLSessionProtocol

    static let productionRootURL = URL(
        string: "https://beforeshow-d2g0gv0zz4cc249dc-1312569550.ap-shanghai.app.tcloudbase.com"
    )!

    static let productionAppSignature = "beforeshow-app-signature-v1"

    @MainActor
    static func productionAppInstanceId() -> String {
        UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
    }

    @MainActor
    static func production(session: URLSessionProtocol = URLSession.shared) -> BeforeShowCloudClient {
        BeforeShowCloudClient(
            rootURL: productionRootURL,
            credentials: BeforeShowAppCredentials(
                appInstanceId: productionAppInstanceId(),
                appSignature: productionAppSignature
            ),
            session: session
        )
    }

    func url(path: String) -> URL {
        let trimmed = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return rootURL.appendingPathComponent(trimmed)
    }

    /// POST JSON body; returns response body on HTTP 2xx.
    func postJSON(path: String, body: some Encodable) async throws -> Data {
        try await postJSON(url: url(path: path), body: body)
    }

    /// POST JSON body to an explicit endpoint (e.g. Cloudflare Pages overseas edge).
    func postJSON(url targetURL: URL, body: some Encodable) async throws -> Data {
        var request = URLRequest(url: targetURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 90
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        }
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw BeforeShowCloudClientError.networkFailure
        }
        return data
    }

}
