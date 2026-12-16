import Foundation
import Security

struct Identity: Decodable {
    let sub, email, iss, nonce: String
    let aud: Audience
    let exp: TimeInterval

    struct Audience: Decodable {
        let values: [String]

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let value = try? container.decode(String.self) { values = [value] }
            else { values = try container.decode([String].self) }
        }
    }

    static func verify(_ jwt: String, audience: String, nonce: String) async throws -> Identity {
        struct Header: Decodable { let alg, kid: String }
        struct KeySet: Decodable { let keys: [Key] }

        let parts = jwt.split(separator: ".")
        guard parts.count == 3 else { throw ChatError.login }
        let decoder = JSONDecoder()
        let header = try decoder.decode(Header.self, from: decode(parts[0]))
        guard header.alg == "RS256" else { throw ChatError.login }

        let (data, _) = try await URLSession.shared.data(from: OAuth.issuer.appending(path: ".well-known/jwks.json"))
        let keys = try decoder.decode(KeySet.self, from: data).keys
        let message = Data("\(parts[0]).\(parts[1])".utf8)
        let signature = try decode(parts[2])
        guard let key = keys.first(where: { $0.kid == header.kid && $0.kty == "RSA" }),
              let publicKey = try key.publicKey(),
              SecKeyVerifySignature(publicKey, .rsaSignatureMessagePKCS1v15SHA256,
                                    message as CFData, signature as CFData, nil) else { throw ChatError.login }

        let claims = try decoder.decode(Identity.self, from: decode(parts[1]))
        guard claims.iss == OAuth.issuer.absoluteString, claims.aud.values.contains(audience),
              claims.exp > Date.now.timeIntervalSince1970, claims.nonce == nonce else { throw ChatError.login }
        return claims
    }

    private static func decode(_ part: Substring) throws -> Data {
        var base64 = part.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let result = Data(base64Encoded: base64) else { throw ChatError.login }
        return result
    }

    private struct Key: Decodable {
        let kid, kty: String
        let n, e: String?

        // Security expects an RSA public key as a DER sequence of modulus and exponent.
        func publicKey() throws -> SecKey? {
            guard let n, let e else { throw ChatError.login }
            func der(_ tag: UInt8, _ data: Data) -> Data {
                let count = data.count
                let length: [UInt8] = count < 128 ? [UInt8(count)] :
                    count < 256 ? [0x81, UInt8(count)] : [0x82, UInt8(count >> 8), UInt8(count & 255)]
                return Data([tag] + length) + data
            }
            func integer(_ value: String) throws -> Data {
                let data = try Identity.decode(value[...])
                return der(2, (data.first ?? 0) >= 128 ? Data([0]) + data : data)
            }
            let bytes = try der(0x30, integer(n) + integer(e))
            let attributes = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic] as CFDictionary
            return SecKeyCreateWithData(bytes as CFData, attributes, nil)
        }
    }
}
