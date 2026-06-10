import Foundation
import Security
import Observation

/// Reads a Google Cloud service account JSON from Keychain and produces an OAuth 2.0 access token
/// for Vertex AI. Tokens are cached with their `expires_in` TTL.
@MainActor
@Observable
final class VertexAuth {
    static let shared = VertexAuth()

    private(set) var cachedToken: String?
    private(set) var cachedTokenExpiresAt: Date?
    private var inFlight: Task<String, Error>?

    private let keychain: KeychainService
    private let session: URLSession

    init(keychain: KeychainService = .shared, session: URLSession = .shared) {
        self.keychain = keychain
        self.session = session
    }

    struct ServiceAccount: Decodable {
        let type: String
        let projectID: String
        let privateKeyID: String
        let privateKey: String
        let clientEmail: String
        let tokenURI: String

        enum CodingKeys: String, CodingKey {
            case type
            case projectID    = "project_id"
            case privateKeyID = "private_key_id"
            case privateKey   = "private_key"
            case clientEmail  = "client_email"
            case tokenURI     = "token_uri"
        }
    }

    enum AuthError: LocalizedError {
        case missingServiceAccount
        case invalidJSON(String)
        case invalidPrivateKey
        case signingFailed(String)
        case tokenExchangeFailed(Int, String)

        var errorDescription: String? {
            switch self {
            case .missingServiceAccount: return "Add your Vertex AI service account JSON in Profile."
            case .invalidJSON(let m): return "Service account JSON is malformed: \(m)"
            case .invalidPrivateKey: return "Couldn't read the private key from the service account."
            case .signingFailed(let m): return "Failed to sign auth token: \(m)"
            case .tokenExchangeFailed(let code, let body):
                return "Google rejected the auth request (\(code)): \(body.prefix(120))"
            }
        }
    }

    var projectID: String? {
        guard let sa = loadServiceAccount() else { return nil }
        return sa.projectID
    }

    /// Returns a valid access token, refreshing if necessary. Concurrent callers share one in-flight refresh.
    func accessToken() async throws -> String {
        if let token = cachedToken, let exp = cachedTokenExpiresAt, exp.timeIntervalSinceNow > 60 {
            return token
        }
        if let task = inFlight { return try await task.value }
        let task = Task { [weak self] () throws -> String in
            guard let self else { throw AuthError.missingServiceAccount }
            let token = try await self.mintToken()
            self.inFlight = nil          // clear BEFORE this task's value is observed by awaiters
            return token
        }
        inFlight = task
        do {
            return try await task.value
        } catch {
            inFlight = nil               // a failed mint must not pin a dead task
            throw error
        }
    }

    func invalidateCache() {
        cachedToken = nil
        cachedTokenExpiresAt = nil
    }

    // MARK: - Private

    private func loadServiceAccount() -> ServiceAccount? {
        guard let json = keychain.get(.vertexServiceAccountJSON),
              let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(ServiceAccount.self, from: data)
    }

    private func mintToken() async throws -> String {
        guard let sa = loadServiceAccount() else { throw AuthError.missingServiceAccount }

        // 1) Build JWT
        let now = Int(Date().timeIntervalSince1970)
        let header: [String: Any] = ["alg": "RS256", "typ": "JWT", "kid": sa.privateKeyID]
        let claim: [String: Any] = [
            "iss": sa.clientEmail,
            "scope": "https://www.googleapis.com/auth/cloud-platform",
            "aud": sa.tokenURI,
            "iat": now,
            "exp": now + 3600
        ]
        let headerB64 = try b64UrlEncode(jsonObject: header)
        let claimB64  = try b64UrlEncode(jsonObject: claim)
        let signingInput = "\(headerB64).\(claimB64)"

        // 2) Sign with RS256 (SHA-256 / PKCS#1 v1.5)
        let signature = try sign(input: signingInput, pemPrivateKey: sa.privateKey)
        let sigB64 = base64URL(signature)
        let jwt = "\(signingInput).\(sigB64)"

        // 3) Exchange JWT for access token
        var req = URLRequest(url: URL(string: sa.tokenURI)!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "content-type")
        let body = "grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer&assertion=\(jwt)"
        req.httpBody = body.data(using: .utf8)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw AuthError.tokenExchangeFailed(-1, "no HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let bodyStr = String(data: data, encoding: .utf8) ?? ""
            throw AuthError.tokenExchangeFailed(http.statusCode, bodyStr)
        }
        struct TokenResponse: Decodable {
            let access_token: String
            let expires_in: Int
        }
        let token = try JSONDecoder().decode(TokenResponse.self, from: data)
        cachedToken = token.access_token
        cachedTokenExpiresAt = Date().addingTimeInterval(TimeInterval(token.expires_in))
        return token.access_token
    }

    private func b64UrlEncode(jsonObject obj: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])
        return base64URL(data)
    }

    private func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func sign(input: String, pemPrivateKey: String) throws -> Data {
        let key = try secKey(fromPEM: pemPrivateKey)
        guard let inputData = input.data(using: .utf8) else {
            throw AuthError.signingFailed("input to data")
        }
        var error: Unmanaged<CFError>?
        guard let sig = SecKeyCreateSignature(
            key,
            .rsaSignatureMessagePKCS1v15SHA256,
            inputData as CFData,
            &error
        ) as Data? else {
            let msg = error?.takeRetainedValue().localizedDescription ?? "unknown"
            throw AuthError.signingFailed(msg)
        }
        return sig
    }

    private func secKey(fromPEM pem: String) throws -> SecKey {
        // Strip PEM armor and whitespace
        let body = pem
            .replacingOccurrences(of: "-----BEGIN PRIVATE KEY-----", with: "")
            .replacingOccurrences(of: "-----END PRIVATE KEY-----", with: "")
            .replacingOccurrences(of: "-----BEGIN RSA PRIVATE KEY-----", with: "")
            .replacingOccurrences(of: "-----END RSA PRIVATE KEY-----", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
        guard let der = Data(base64Encoded: body) else { throw AuthError.invalidPrivateKey }

        // Service-account PEMs are PKCS#8 (BEGIN PRIVATE KEY). Strip the PKCS#8 wrapper to PKCS#1.
        let pkcs1 = (try? Self.pkcs1(fromPKCS8: der)) ?? der

        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecAttrKeySizeInBits as String: 2048
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(pkcs1 as CFData, attrs as CFDictionary, &error) else {
            let msg = error?.takeRetainedValue().localizedDescription ?? "SecKeyCreateWithData failed"
            throw AuthError.signingFailed(msg)
        }
        return key
    }

    /// Strip the PKCS#8 PrivateKeyInfo wrapper to get the raw PKCS#1 RSAPrivateKey.
    /// PKCS#8 layout: SEQUENCE { version, algorithm, OCTET STRING(rsaPrivateKey) }
    /// We walk to the OCTET STRING and return its contents.
    private static func pkcs1(fromPKCS8 der: Data) throws -> Data {
        let bytes = [UInt8](der)
        guard bytes.count > 30, bytes[0] == 0x30 else { throw AuthError.invalidPrivateKey }

        var i = 1
        // Skip outer SEQUENCE length
        i += lengthOctets(bytes, at: i).consumed
        // version INTEGER (0x02 0x01 0x00)
        guard bytes[i] == 0x02 else { throw AuthError.invalidPrivateKey }
        let vLen = lengthOctets(bytes, at: i + 1)
        i += 1 + vLen.consumed + vLen.length
        // AlgorithmIdentifier SEQUENCE
        guard bytes[i] == 0x30 else { throw AuthError.invalidPrivateKey }
        let aLen = lengthOctets(bytes, at: i + 1)
        i += 1 + aLen.consumed + aLen.length
        // OCTET STRING
        guard bytes[i] == 0x04 else { throw AuthError.invalidPrivateKey }
        let oLen = lengthOctets(bytes, at: i + 1)
        let start = i + 1 + oLen.consumed
        let end = start + oLen.length
        guard end <= bytes.count else { throw AuthError.invalidPrivateKey }
        return Data(bytes[start..<end])
    }

    private static func lengthOctets(_ bytes: [UInt8], at index: Int) -> (length: Int, consumed: Int) {
        let first = bytes[index]
        if first & 0x80 == 0 {
            return (Int(first), 1)
        }
        let count = Int(first & 0x7F)
        var length = 0
        for i in 0..<count { length = length << 8 | Int(bytes[index + 1 + i]) }
        return (length, 1 + count)
    }
}
