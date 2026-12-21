import Foundation
import SwiftUI
import UIKit

struct FeedbackDiagnostics: Equatable {
    let appVersion: String
    let osVersion: String
}

enum FeedbackContact {
    static let emailAddress = "return_panyang@163.com"

    static func mailURL(
        message: String = "",
        diagnostics: FeedbackDiagnostics = FeedbackPayloadBuilder().diagnosticsProvider()
    ) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = emailAddress
        var bodyLines: [String] = []
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            bodyLines.append(trimmed)
            bodyLines.append("")
        }
        bodyLines.append("App: \(diagnostics.appVersion)")
        bodyLines.append("OS: \(diagnostics.osVersion)")
        components.queryItems = [
            URLQueryItem(name: "subject", value: BSLocalization.text("BeforeShow 反馈")),
            URLQueryItem(name: "body", value: bodyLines.joined(separator: "\n"))
        ]
        return components.url
    }
}

struct FeedbackDraft: Equatable {
    var message: String
}

struct FeedbackPayload: Equatable {
    let message: String
    let diagnostics: FeedbackDiagnostics
}

enum FeedbackValidationError: Error, Equatable {
    case emptyMessage
    case messageTooLong
}

struct FeedbackPayloadBuilder {
    static let maximumMessageLength = 2_000

    var diagnosticsProvider: () -> FeedbackDiagnostics

    init(diagnosticsProvider: @escaping () -> FeedbackDiagnostics = {
        FeedbackDiagnostics(
            appVersion: AppVersionInformation.current.marketingVersion,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString
        )
    }) {
        self.diagnosticsProvider = diagnosticsProvider
    }

    init(appVersion: AppVersionInformation, osVersion: String) {
        self.init {
            FeedbackDiagnostics(appVersion: appVersion.marketingVersion, osVersion: osVersion)
        }
    }

    static func messageLength(_ message: String) -> Int {
        message.unicodeScalars.count
    }

    func build(from draft: FeedbackDraft) throws -> FeedbackPayload {
        let trimmedMessage = draft.message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedMessage.isEmpty else {
            throw FeedbackValidationError.emptyMessage
        }
        guard Self.messageLength(draft.message) <= Self.maximumMessageLength else {
            throw FeedbackValidationError.messageTooLong
        }

        return FeedbackPayload(
            message: trimmedMessage,
            diagnostics: diagnosticsProvider()
        )
    }
}

enum FeedbackSubmissionError: Error, Equatable {
    case networkFailure
    case messageTooLong
    case rateLimited
    case rejected
}

struct RemoteFeedbackSubmissionService {
    var client: BeforeShowCloudClient

    func submit(_ payload: FeedbackPayload) async throws {
        let data: Data
        do {
            data = try await client.postJSON(
                path: "submitFeedback",
                body: RequestBody(
                    appInstanceId: client.credentials.appInstanceId,
                    appSignature: client.credentials.appSignature,
                    message: payload.message,
                    appVersion: payload.diagnostics.appVersion,
                    osVersion: payload.diagnostics.osVersion
                )
            )
        } catch {
            throw FeedbackSubmissionError.networkFailure
        }

        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw FeedbackSubmissionError.rejected
        }
        guard response.ok else {
            switch response.error?.code {
            case "MESSAGE_TOO_LONG":
                throw FeedbackSubmissionError.messageTooLong
            case "RATE_LIMITED":
                throw FeedbackSubmissionError.rateLimited
            default:
                throw FeedbackSubmissionError.rejected
            }
        }
    }

    private struct RequestBody: Encodable {
        let appInstanceId: String
        let appSignature: String
        let message: String
        let appVersion: String
        let osVersion: String
    }

    private struct Response: Decodable {
        let ok: Bool
        let error: BackendError?
    }

    private struct BackendError: Decodable {
        let code: String
    }
}
