// Would installed copies accept this update? check-update.swift <Info.plist> <image> <appcast>
import CryptoKit
import Foundation

let paths = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
let info = NSDictionary(contentsOf: paths[0])!
let feed = try String(contentsOf: paths[2], encoding: .utf8)
let signature = feed.firstMatch(of: #/edSignature="([^"]+)"/#)!.1
let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: info["SUPublicEDKey"] as! String)!)
guard key.isValidSignature(Data(base64Encoded: String(signature))!, for: try Data(contentsOf: paths[1])) else {
    print("The update key does not match the one in the app.")
    exit(1)
}
print("ok: installed copies accept this update")
