// Minimal App Store Connect API client: signs an ES256 JWT with the .p8 key and sends one request.
// Usage: swift asc-request.swift <key.p8> <key id> <issuer id> <METHOD> <path> [json body file]
// Prints the response body; exits 1 on an HTTP error.
import Foundation
import CryptoKit

let a = CommandLine.arguments
guard a.count >= 6 else { FileHandle.standardError.write(Data("usage: asc-request key.p8 keyID issuer METHOD path [body]\n".utf8)); exit(2) }
let key = try P256.Signing.PrivateKey(pemRepresentation: String(contentsOfFile: a[1], encoding: .utf8))
func b64url(_ d: Data) -> String {
    d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
}
let now = Int(Date().timeIntervalSince1970)
let header = try JSONSerialization.data(withJSONObject: ["alg": "ES256", "kid": a[2], "typ": "JWT"])
let claims = try JSONSerialization.data(withJSONObject: ["iss": a[3], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"])
let signingInput = b64url(header) + "." + b64url(claims)
let jwt = signingInput + "." + b64url(try key.signature(for: Data(signingInput.utf8)).rawRepresentation)

var req = URLRequest(url: URL(string: "https://api.appstoreconnect.apple.com" + a[5])!)
req.httpMethod = a[4]
req.setValue("Bearer \(jwt)", forHTTPHeaderField: "Authorization")
if a.count > 6 { req.httpBody = try Data(contentsOf: URL(fileURLWithPath: a[6])); req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
let (data, resp) = try await URLSession.shared.data(for: req)
FileHandle.standardOutput.write(data)
exit((resp as! HTTPURLResponse).statusCode < 300 ? 0 : 1)
