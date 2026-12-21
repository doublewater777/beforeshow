import XCTest
@testable import BeforeShow

final class BeforeShowCloudClientTests: XCTestCase {
    @MainActor
    func testProductionConfigUsesSingleHostAndSignature() {
        let client = BeforeShowCloudClient.production(
            session: CapturingCloudURLSession(data: Data(), statusCode: 200)
        )
        XCTAssertEqual(
            client.rootURL.absoluteString,
            "https://beforeshow-d2g0gv0zz4cc249dc-1312569550.ap-shanghai.app.tcloudbase.com"
        )
        XCTAssertEqual(client.credentials.appSignature, "beforeshow-app-signature-v1")
        XCTAssertFalse(client.credentials.appInstanceId.isEmpty)
        XCTAssertEqual(
            client.url(path: "/parseShowLink").absoluteString,
            "https://beforeshow-d2g0gv0zz4cc249dc-1312569550.ap-shanghai.app.tcloudbase.com/parseShowLink"
        )
    }

    func testPostJSONPostsToPathAndReturnsBodyOnSuccess() async throws {
        let session = CapturingCloudURLSession(
            data: #"{"ok":true}"#.data(using: .utf8)!,
            statusCode: 200
        )
        let client = BeforeShowCloudClient(
            rootURL: URL(string: "https://example.com")!,
            credentials: BeforeShowAppCredentials(appInstanceId: "id", appSignature: "sig"),
            session: session
        )

        struct Body: Encodable {
            let hello: String
        }

        let data = try await client.postJSON(path: "parseShowLink", body: Body(hello: "world"))
        XCTAssertEqual(String(data: data, encoding: .utf8), #"{"ok":true}"#)

        let request = await session.lastRequest()
        XCTAssertEqual(request?.url?.absoluteString, "https://example.com/parseShowLink")
        XCTAssertEqual(request?.httpMethod, "POST")
        XCTAssertEqual(request?.value(forHTTPHeaderField: "Content-Type"), "application/json")
    }

    func testPostJSONThrowsOnNonSuccessStatus() async {
        let client = BeforeShowCloudClient(
            rootURL: URL(string: "https://example.com")!,
            credentials: BeforeShowAppCredentials(appInstanceId: "id", appSignature: "sig"),
            session: CapturingCloudURLSession(data: Data(), statusCode: 500)
        )

        struct Body: Encodable {
            let hello: String
        }

        do {
            _ = try await client.postJSON(path: "parseShowLink", body: Body(hello: "x"))
            XCTFail("expected networkFailure")
        } catch let error as BeforeShowCloudClientError {
            XCTAssertEqual(error, .networkFailure)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testFeedbackSubmissionPostsOnlyMessageAndMinimalDiagnostics() async throws {
        let session = CapturingCloudURLSession(
            data: #"{"ok":true,"feedbackId":"feedback-id"}"#.data(using: .utf8)!,
            statusCode: 200
        )
        let client = BeforeShowCloudClient(
            rootURL: URL(string: "https://example.com")!,
            credentials: BeforeShowAppCredentials(
                appInstanceId: "instance-id",
                appSignature: "app-signature"
            ),
            session: session
        )
        let service = RemoteFeedbackSubmissionService(client: client)

        try await service.submit(FeedbackPayload(
            message: "希望这里更顺手",
            diagnostics: FeedbackDiagnostics(appVersion: "1.0", osVersion: "iOS 26.0")
        ))

        let capturedRequest = await session.lastRequest()
        let request = try XCTUnwrap(capturedRequest)
        XCTAssertEqual(request.url?.absoluteString, "https://example.com/submitFeedback")

        let bodyData = try XCTUnwrap(request.httpBody)
        let body = try XCTUnwrap(
            JSONSerialization.jsonObject(with: bodyData) as? [String: String]
        )
        XCTAssertEqual(
            Set(body.keys),
            Set(["appInstanceId", "appSignature", "message", "appVersion", "osVersion"])
        )
        XCTAssertEqual(body["appInstanceId"], "instance-id")
        XCTAssertEqual(body["appSignature"], "app-signature")
        XCTAssertEqual(body["message"], "希望这里更顺手")
        XCTAssertEqual(body["appVersion"], "1.0")
        XCTAssertEqual(body["osVersion"], "iOS 26.0")
    }

    func testFeedbackSubmissionPreservesBackendValidationAndRateLimitErrors() async {
        for (response, expectedError) in [
            (#"{"ok":false,"error":{"code":"MESSAGE_TOO_LONG"}}"#, FeedbackSubmissionError.messageTooLong),
            (#"{"ok":false,"error":{"code":"RATE_LIMITED"}}"#, FeedbackSubmissionError.rateLimited)
        ] {
            let client = BeforeShowCloudClient(
                rootURL: URL(string: "https://example.com")!,
                credentials: BeforeShowAppCredentials(appInstanceId: "id", appSignature: "sig"),
                session: CapturingCloudURLSession(
                    data: response.data(using: .utf8)!,
                    statusCode: 200
                )
            )

            do {
                try await RemoteFeedbackSubmissionService(client: client).submit(FeedbackPayload(
                    message: "设置页卡住",
                    diagnostics: FeedbackDiagnostics(appVersion: "1.0", osVersion: "iOS 26.0")
                ))
                XCTFail("expected \(expectedError)")
            } catch let error as FeedbackSubmissionError {
                XCTAssertEqual(error, expectedError)
            } catch {
                XCTFail("unexpected \(error)")
            }
        }
    }

    func testFeedbackSubmissionMapsUnknownBackendFailureToRejected() async {
        let client = BeforeShowCloudClient(
            rootURL: URL(string: "https://example.com")!,
            credentials: BeforeShowAppCredentials(appInstanceId: "id", appSignature: "sig"),
            session: CapturingCloudURLSession(
                data: #"{"ok":false,"error":{"code":"STORE_FAILED"}}"#.data(using: .utf8)!,
                statusCode: 200
            )
        )

        do {
            try await RemoteFeedbackSubmissionService(client: client).submit(FeedbackPayload(
                message: "设置页卡住",
                diagnostics: FeedbackDiagnostics(appVersion: "1.0", osVersion: "iOS 26.0")
            ))
            XCTFail("expected rejected")
        } catch let error as FeedbackSubmissionError {
            XCTAssertEqual(error, .rejected)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testRemoteLinkParserRetriesOnceOnTransientConnectionLossAndSucceeds() async throws {
        let successBody = """
        {
            "ok": true,
            "draft": {
                "name": "栖霞山·银河左岸跨年音乐节",
                "city": "南京",
                "date": "2026-12-31",
                "startTime": "14:30",
                "venueName": "南京栖霞山·银河左岸音乐节",
                "venueAddr": "江苏省南京市栖霞区刀枪河路15号",
                "artist": "梁博",
                "coverImageURL": null,
                "artistAvatarURLs": [],
                "priceRange": "",
                "source": "damai"
            }
        }
        """
        let session = SequencedCloudURLSession(outcomes: [
            .failure(URLError(.networkConnectionLost)),
            .success(Data(successBody.utf8), 200)
        ])
        let service = RemoteShowLinkParsingService(
            client: BeforeShowCloudClient(
                rootURL: URL(string: "https://example.com")!,
                credentials: BeforeShowAppCredentials(appInstanceId: "id", appSignature: "sig"),
                session: session
            ),
            retryDelayNanoseconds: 0
        )

        let draft = try await service.parse(link: "https://m.damai.cn/shows/item.html?itemId=123")
        XCTAssertEqual(draft.name, "栖霞山·银河左岸跨年音乐节")
        XCTAssertTrue(draft.recognizedFields.contains(.date))
        let attempts = await session.requestCount()
        XCTAssertEqual(attempts, 2)
    }

    func testRemoteLinkParserPropagatesCancellationWithoutRetryingOrReportingNetworkFailure() async {
        let session = SequencedCloudURLSession(outcomes: [
            .failure(URLError(.cancelled))
        ])
        let service = RemoteShowLinkParsingService(
            client: BeforeShowCloudClient(
                rootURL: URL(string: "https://example.com")!,
                credentials: BeforeShowAppCredentials(appInstanceId: "id", appSignature: "sig"),
                session: session
            ),
            retryDelayNanoseconds: 0
        )

        do {
            _ = try await service.parse(link: "https://m.damai.cn/shows/item.html?itemId=123")
            XCTFail("expected CancellationError")
        } catch is CancellationError {
            let attempts = await session.requestCount()
            XCTAssertEqual(attempts, 1)
        } catch {
            XCTFail("expected CancellationError, got \(error)")
        }
    }

    func testRemoteLinkParserKeepsTBADateShowAsUnconfirmedDateDraft() async throws {
        let tbaBody = """
        {
            "ok": true,
            "draft": {
                "name": "moon tang 25＋1 tour 佛山站",
                "city": "佛山",
                "date": "",
                "startTime": "",
                "venueName": "ALSO LIVE",
                "venueAddr": "怡和路6号ALSO(C座2层)",
                "artist": "moon tang",
                "coverImageURL": "https://example.com/cover.jpg",
                "artistAvatarURLs": ["https://example.com/avatar.jpg"],
                "priceRange": "价格待定",
                "source": "damai"
            }
        }
        """
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let fixedNow = cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 20, minute: 42))!
        let expectedDay = cal.date(from: DateComponents(year: 2027, month: 1, day: 18))!

        let service = RemoteShowLinkParsingService(
            client: BeforeShowCloudClient(
                rootURL: URL(string: "https://example.com")!,
                credentials: BeforeShowAppCredentials(appInstanceId: "id", appSignature: "sig"),
                session: CapturingCloudURLSession(data: Data(tbaBody.utf8), statusCode: 200)
            ),
            calendar: cal,
            retryDelayNanoseconds: 0,
            now: { fixedNow }
        )

        let draft = try await service.parse(link: "https://m.damai.cn/shows/item.html?itemId=999")
        XCTAssertEqual(draft.name, "moon tang 25＋1 tour 佛山站")
        XCTAssertEqual(draft.city, "佛山")
        XCTAssertEqual(draft.venueName, "ALSO LIVE")
        XCTAssertEqual(draft.artists, [ArtistSlot(name: "moon tang", avatarURL: "https://example.com/avatar.jpg")])
        XCTAssertEqual(draft.date, expectedDay)
        XCTAssertNil(draft.startTime)
        XCTAssertFalse(draft.recognizedFields.contains(.date))
        XCTAssertTrue(draft.recognizedFields.contains(.name))
        XCTAssertTrue(draft.recognizedFields.contains(.venueName))
    }

    func testRemoteLinkParserStillRejectsMalformedDateOrEmptyIdentity() async {
        let malformedDateBody = """
        {
            "ok": true,
            "draft": {
                "name": "测试演出",
                "city": "上海",
                "date": "2026-02-31",
                "venueName": "场馆",
                "venueAddr": "",
                "artist": "艺人",
                "priceRange": "",
                "source": "damai"
            }
        }
        """
        let emptyIdentityBody = """
        {
            "ok": true,
            "draft": {
                "name": "",
                "city": "",
                "date": "",
                "venueName": "",
                "venueAddr": "",
                "artist": "",
                "priceRange": "",
                "source": "damai"
            }
        }
        """

        for payload in [malformedDateBody, emptyIdentityBody] {
            let service = RemoteShowLinkParsingService(
                client: BeforeShowCloudClient(
                    rootURL: URL(string: "https://example.com")!,
                    credentials: BeforeShowAppCredentials(appInstanceId: "id", appSignature: "sig"),
                    session: CapturingCloudURLSession(data: Data(payload.utf8), statusCode: 200)
                ),
                retryDelayNanoseconds: 0
            )
            do {
                _ = try await service.parse(link: "https://m.damai.cn/shows/item.html?itemId=1")
                XCTFail("expected invalidResponse")
            } catch let error as ShowLinkParsingError {
                XCTAssertEqual(error, .invalidResponse)
            } catch {
                XCTFail("unexpected \(error)")
            }
        }
    }

    func testLinkDraftParserRejectsPlainTextWithoutCallingNetworkAndExtractsShareLink() async throws {
        let session = SequencedCloudURLSession(outcomes: [
            .success(Data(#"{"ok":false,"error":{"code":"UNSUPPORTED_PLATFORM","message":"x"}}"#.utf8), 200)
        ])
        let service = RemoteShowLinkParsingService(
            client: BeforeShowCloudClient(
                rootURL: URL(string: "https://example.com")!,
                credentials: BeforeShowAppCredentials(appInstanceId: "id", appSignature: "sig"),
                session: session
            ),
            retryDelayNanoseconds: 0
        )
        let parser = ShowLinkDraftParser(service: service)

        do {
            _ = try await parser.draft(from: "【免票】后顽Howan「202X，我们还没有变成未来人」冬季巡演杭州站")
            XCTFail("expected unsupportedSource")
        } catch let error as ShowLinkParsingError {
            XCTAssertEqual(error, .unsupportedSource)
        }
        let plainTextRequests = await session.requestCount()
        XCTAssertEqual(plainTextRequests, 0)

        XCTAssertEqual(
            ShowLinkDraftParser.extractedOrNormalizedLink("【大麦】演唱会 https://m.damai.cn/item.htm?id=123 复制打开"),
            "https://m.damai.cn/item.htm?id=123"
        )
    }

    func testFeedbackContactMailURLIncludesDiagnosticsAndOptionalMessage() throws {
        let diagnostics = FeedbackDiagnostics(appVersion: "1.1.5", osVersion: "iOS 27.2")
        let url = try XCTUnwrap(FeedbackContact.mailURL(message: "附一张截图", diagnostics: diagnostics))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.scheme, "mailto")
        XCTAssertEqual(components.path, FeedbackContact.emailAddress)
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).compactMap { item in
            item.value.map { (item.name, $0) }
        })
        XCTAssertFalse((query["subject"] ?? "").isEmpty)
        XCTAssertTrue((query["body"] ?? "").contains("附一张截图"))
        XCTAssertTrue((query["body"] ?? "").contains("App: 1.1.5"))
        XCTAssertTrue((query["body"] ?? "").contains("OS: iOS 27.2"))
    }
}

private actor SequencedCloudURLSession: URLSessionProtocol {
    enum Outcome: Sendable {
        case success(Data, Int)
        case failure(Error)
    }

    private var outcomes: [Outcome]
    private var count = 0

    init(outcomes: [Outcome]) {
        self.outcomes = outcomes
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        count += 1
        let outcome = outcomes.isEmpty ? .failure(URLError(.unknown)) : outcomes.removeFirst()
        switch outcome {
        case .success(let data, let statusCode):
            let response = HTTPURLResponse(
                url: request.url ?? URL(string: "https://example.com")!,
                statusCode: statusCode,
                httpVersion: nil,
                headerFields: nil
            )!
            return (data, response)
        case .failure(let error):
            throw error
        }
    }

    func requestCount() -> Int { count }
}

private actor CapturingCloudURLSession: URLSessionProtocol {
    var data: Data
    var statusCode: Int
    private var last: URLRequest?

    init(data: Data, statusCode: Int) {
        self.data = data
        self.statusCode = statusCode
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        last = request
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.com")!,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: nil
        )!
        return (data, response)
    }

    func lastRequest() -> URLRequest? { last }
}
