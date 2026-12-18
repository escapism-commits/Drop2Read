import Foundation
import CryptoKit

// No Keychain access. Only the public key goes to stdout.
let key = Curve25519.Signing.PrivateKey()
try key.rawRepresentation.base64EncodedData().write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .withoutOverwriting)
print(key.publicKey.rawRepresentation.base64EncodedString())
