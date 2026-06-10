import Testing
import XCTest
import Foundation
@testable import coockery_app

// MARK: - Fixture RSA-2048 PKCS#8 private key (throwaway — test use only)
//
// Generated once with:
//   openssl genrsa 2048 | openssl pkcs8 -topk8 -nocrypt -out test_key_pkcs8.pem
// The corresponding service-account JSON points its token_uri at the stub host
// "https://stub.vertexauth.test/token" which is intercepted by StubURLProtocol.

private let fixturePrivateKeyPEM = """
-----BEGIN PRIVATE KEY-----
MIIEvgIBADANBgkqhkiG9w0BAQEFAASCBKgwggSkAgEAAoIBAQDLQut7K3qFDL/7
WrByrofV9YVW9wYk/JQDYmkKktpUNtA6RKEo6IKSVl7WJQ7Dj4gQYOJmIYvllWxs
bO3h0/4wVDAAInWz7kGpbLksRtbVH3ENWT6QbHhq0szTd2zLw0xaHIR3Ow+GrBAX
FrdNNMsQQC8802hecsv34u9t3IMWbuByZcOxdJd6uWQfQ5R9rIinTFNUtgExCzo0
qaTRrWq0/xn8wpEgPsWQ9PzfTqOJYs8J0E7aW76rKoFOVfMBoZwLYhon3ftoQk0P
lFshmDPI64M1Cd0XPpF0vjEy+iNapZFrynGurEELuLiAmk5W7hFVLWbzaY6yCpX7
bHkYX2EjAgMBAAECggEBAIiPomQzVvKTGV0HlirGpc6TUQ2Xk5I//DW15XrMJVGV
LhsnxtsUM72bt8XKSfwLr8/JN/KEMViDJsBGAyDJbCsONN2ySUAlIApzWImt4mJ3
6F2eixE/PzwN+r1MrFTOFrsoE7uDe6/wZDMO+QIvKQr3BIWqR6HFINKfrlsyXwQv
MIQDLG9FmaQkRRFXP7ddp5AwQtCAc/k1sakA/EbAmF7UV1SKhuav2Ua/562c67vr
Z2260O2CeNqA03ymO6uuvu+g1HnZy2r/ElH8b4Hg0q+DfLNLaD1S3M9m0pmU8f/7
PjdyFoDjlJb1qmy2cuL7xkD25zsH+UWxwOG3vcSoPnECgYEA+Lyw7nimRsND6/eZ
VyAWS34D/2ymJUiFem0D9r4QlHhhDDfNgEfvDGkejHUy8b5O7tisFOxJcgbEaB1i
PYatC6OhVfWidkDJpcLIECs0HKibDpiwGwBFPn+0HbLPErQsfbHkmcJIupCQ6CXz
AU2FN3eG3QpAYh7lzE2N3upVHKkCgYEA0TJMWGoFnpAcEh07kXlwo77zIkpb8HsB
JGltGftT9OLceQ6vwOZpetkwgKxolXHZGt3vSQP/+KVvgu9e6DtgOcjs16Vs50Ye
zQEGQx+Ngy3WOwYD4wcxo3UdOk6s8Uih2CIzZFthEalM6UzXCXIMMka9Pdhxs/yc
broI6JYWwusCgYBQ/zjqXtVeg6VxiI4hZex8pstseJfd2jDE/gzlY10Iy+5mSSGd
HU+FjhGJkXyGZf9UHbBjm9IK1JNOiAr+mAVvndgiortFoLFJThVR1o/AqVLcvPHT
yRHDWVhwt1Jg99TpFW2oeDCwt/TH89ue1/yCZGTBQ95VVVRlY/fH2CzhCQKBgEEV
GeVjzq2+/cyw5YhjtKRs0q13XtUZH4jZd8TeiQcl0Rukcw9bX7OFgG53tO3Rho6y
PzCDGw6bQW8F04wCdPRlSzHn2FK3YPu8dttJJLiL+RtRysHFyi6lT9uFAI7sXtWk
BkMRnshk2HW4nynkHmFB2rwz62Poki5smDrr/tbTAoGBANtZbziFDJj9xXgHT/Gl
C/tk/hxCg5G/HjnVxQDZK620Eh+F0tzrtWVuwKeRm2w9XiOuggGE1wO4e5arrFXz
Lq1D+QMB6BI2GYOu/aaeQmeNQWsHE4kMpECxPirzLfm6XlkYOgY0uoflI4M9R8As
Da7BIxLwt6E7MHGfoVaNkKdN
-----END PRIVATE KEY-----
"""

// MARK: - Stub URLProtocol

/// Thread-safe mutable state for the stub — reset per test.
final class StubURLProtocol: URLProtocol {
    // Injected per-test behaviour.
    nonisolated(unsafe) static var requestCount: Int = 0
    nonisolated(unsafe) static var responseProvider: ((URLRequest) -> (Data, HTTPURLResponse))? = nil
    nonisolated(unsafe) static var delay: TimeInterval = 0

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "stub.vertexauth.test"
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        StubURLProtocol.requestCount += 1
        let req = request
        let provider = StubURLProtocol.responseProvider ?? { _ in
            let body = #"{"access_token":"test_token","expires_in":3600}"#.data(using: .utf8)!
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (body, resp)
        }
        let delayNs = UInt64(StubURLProtocol.delay * 1_000_000_000)
        let client = self.client
        if delayNs > 0 {
            Task {
                try? await Task.sleep(nanoseconds: delayNs)
                let (data, response) = provider(req)
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            }
        } else {
            let (data, response) = provider(req)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}

// MARK: - Helpers

/// Builds a fixture service-account JSON that points its token_uri at the stub host.
private func makeFixtureServiceAccountJSON() -> String {
    """
    {
      "type": "service_account",
      "project_id": "test-project",
      "private_key_id": "key-001",
      "private_key": \(JSON.string(fixturePrivateKeyPEM)),
      "client_email": "test@test-project.iam.gserviceaccount.com",
      "token_uri": "https://stub.vertexauth.test/token"
    }
    """
}

/// Minimal JSON string escaper for embedding multiline PEM in JSON.
private enum JSON {
    static func string(_ s: String) -> String {
        let escaped = s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
        return "\"\(escaped)\""
    }
}

/// Builds a URLSession configured with StubURLProtocol.
private func makeStubSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [StubURLProtocol.self]
    return URLSession(configuration: config)
}

// MARK: - VertexAuthTests

@MainActor
@Suite(.serialized)
struct VertexAuthTests {

    // Seed + teardown helpers (called manually per test — Swift Testing has no setUp/tearDown).
    private func seedFixtureCredential() throws {
        try KeychainService.shared.set(makeFixtureServiceAccountJSON(), for: .vertexServiceAccountJSON)
    }

    private func removeFixtureCredential() {
        try? KeychainService.shared.delete(.vertexServiceAccountJSON)
    }

    // MARK: 1 — tokenExchangeUsesInjectedSession

    @Test func tokenExchangeUsesInjectedSession() async throws {
        try seedFixtureCredential()
        defer { removeFixtureCredential() }

        StubURLProtocol.requestCount = 0
        StubURLProtocol.delay = 0
        StubURLProtocol.responseProvider = nil  // default: 200 + {"access_token":"test_token","expires_in":3600}

        let auth = VertexAuth(session: makeStubSession())
        let token = try await auth.accessToken()

        #expect(token == "test_token")
        #expect(auth.cachedToken == "test_token")
        #expect(auth.cachedTokenExpiresAt != nil)
        #expect(StubURLProtocol.requestCount == 1, "Expected exactly one token-exchange request via the injected session")
    }

    // MARK: 2 — concurrentCallersShareOneMint

    @Test func concurrentCallersShareOneMint() async throws {
        try seedFixtureCredential()
        defer { removeFixtureCredential() }

        StubURLProtocol.requestCount = 0
        // 50ms delay so all concurrent callers arrive before the first one finishes.
        StubURLProtocol.delay = 0.05
        StubURLProtocol.responseProvider = nil

        let auth = VertexAuth(session: makeStubSession())

        // Launch 5 concurrent accessToken() calls.
        let results = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<5 {
                group.addTask { try await auth.accessToken() }
            }
            var tokens: [String] = []
            for try await t in group { tokens.append(t) }
            return tokens
        }

        #expect(results.count == 5)
        #expect(results.allSatisfy { $0 == "test_token" }, "All callers should receive the same token")
        // Single-flight: only 1 token-exchange request should have been made.
        #expect(StubURLProtocol.requestCount == 1, "Expected single-flight: only 1 mint request, got \(StubURLProtocol.requestCount)")
    }

    // MARK: 3 — failedMintClearsInFlight

    @Test func failedMintClearsInFlight() async throws {
        try seedFixtureCredential()
        defer { removeFixtureCredential() }

        StubURLProtocol.requestCount = 0
        StubURLProtocol.delay = 0

        // First call: 401 (simulates Google rejection)
        var callCount = 0
        StubURLProtocol.responseProvider = { req in
            callCount += 1
            if callCount == 1 {
                let body = #"{"error":"unauthorized"}"#.data(using: .utf8)!
                let resp = HTTPURLResponse(url: req.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
                return (body, resp)
            } else {
                let body = #"{"access_token":"recovered_token","expires_in":3600}"#.data(using: .utf8)!
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (body, resp)
            }
        }

        let auth = VertexAuth(session: makeStubSession())

        // First call must throw.
        var firstCallThrew = false
        do {
            _ = try await auth.accessToken()
        } catch {
            firstCallThrew = true
        }
        #expect(firstCallThrew, "First call should throw on 401")

        // Second call should succeed — inFlight must have been cleared by the first failure.
        let token = try await auth.accessToken()
        #expect(token == "recovered_token", "Second call should succeed after inFlight is cleared")
        #expect(StubURLProtocol.requestCount == 2, "Expected exactly 2 network requests")
    }
}
