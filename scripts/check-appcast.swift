// Checks an appcast against the files it points to and the app's public EdDSA key, the way
// Sparkle will: every enclosure (full update and deltas) must name a file in <dir> with that
// length and a valid sparkle:edSignature for SUPublicEDKey. Used by scripts/release.sh.
//
//   swift scripts/check-appcast.swift <appcast.xml> <dir> <SUPublicEDKey> [--allow-remote-legacy [version]]
import CryptoKit
import Foundation

let args = CommandLine.arguments
let remote = args.count >= 5 && args[4] == "--allow-remote-legacy"
guard args.count == 4 || (remote && args.count <= 6) else {
    FileHandle.standardError.write("usage: check-appcast.swift <appcast.xml> <dir> <SUPublicEDKey> [--allow-remote-legacy [version]]\n".data(using: .utf8)!)
    exit(2)
}
let dir = URL(fileURLWithPath: args[2], isDirectory: true)
guard let keyData = Data(base64Encoded: args[3]),
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData) else {
    print("check-appcast: SUPublicEDKey is not a valid Ed25519 public key")
    exit(1)
}
let doc = try XMLDocument(contentsOf: URL(fileURLWithPath: args[1]), options: [])
func fail(_ reason: String) -> Never {
    print("FAIL  " + reason)
    exit(1)
}
func field(_ item: XMLElement, _ tag: String) -> String? {
    let nodes = (item.children ?? []).filter { $0.name == "sparkle:" + tag }
    guard nodes.count == 1, nodes[0].uri == "http://www.andymatuschak.org/xml-namespaces/sparkle" else { return nil }
    return nodes[0].stringValue
}
let items = try doc.nodes(forXPath: "/rss/channel/item").compactMap { $0 as? XMLElement }
guard let current = items.last, let version = field(current, "shortVersionString"),
      field(current, "version") == version, items.count == (remote ? 2 : 1),
      args.count != 6 || version == args[5] else { fail("unexpected appcast items or version") }
if remote {
    let legacy = items[0]
    let old = try legacy.nodes(forXPath: ".//enclosure").compactMap { $0 as? XMLElement }
    guard field(legacy, "shortVersionString") == "0.1.18.1", field(legacy, "version") == "0.1.18.1",
          field(legacy, "minimumSystemVersion") == "26.0", old.count == 1,
          old[0].attribute(forName: "url")?.stringValue == "https://github.com/jdrly/swtor-on-mac/releases/download/v0.1.18.1/SWTOR-on-Mac-0.1.18.1.dmg",
          old[0].attribute(forName: "length")?.stringValue == "22636728",
          old[0].attributes?.first(where: { $0.name == "sparkle:edSignature" })?.stringValue == "1zvW674wk2DBS+RVnEXOE+HighLr5tizlkCI01f8YqmhI1nBOiIE1F3GNBdwyq/Pp5Ju0lvxLnfpqgMX83mPBg==",
          version.hasPrefix("0.3.") else { fail("expected the pinned 0.1.18.1 update first") }
}
if version.hasPrefix("0.3.") && field(current, "minimumSystemVersion") != "27.0" {
    fail("0.3 requires macOS 27.0")
}
let full = try current.nodes(forXPath: "./enclosure")
guard full.count == 1 else { fail("expected one full update") }
let enclosures = try current.nodes(forXPath: ".//enclosure").compactMap { $0 as? XMLElement }
var failures = 0
for enclosure in enclosures {
    func attribute(_ name: String) -> String? {
        enclosure.attributes?.first { $0.name == name || $0.localName == name }?.stringValue
    }
    guard let url = attribute("url").flatMap(URL.init(string:)),
          let length = attribute("length").flatMap(Int.init),
          let signature = attribute("sparkle:edSignature").flatMap({ Data(base64Encoded: $0) }) else {
        print("FAIL  enclosure without url, length or sparkle:edSignature: \(enclosure.xmlString)")
        failures += 1
        continue
    }
    let name = url.lastPathComponent
    if enclosure === full[0] && name != "SWTOR-on-Mac-\(version).dmg" {
        fail("wrong full update filename")
    }
    guard let data = try? Data(contentsOf: dir.appendingPathComponent(name), options: .mappedIfSafe) else {
        print("FAIL  \(name): not in \(dir.path)")
        failures += 1
        continue
    }
    if data.count != length {
        print("FAIL  \(name): \(data.count) bytes, the appcast says \(length)")
        failures += 1
    } else if !key.isValidSignature(signature, for: data) {
        print("FAIL  \(name): sparkle:edSignature does not verify with SUPublicEDKey")
        failures += 1
    } else {
        print("ok    \(name) (\(length) bytes, signature valid) <- \(url.absoluteString)")
    }
}
if enclosures.isEmpty {
    print("FAIL  no enclosures in the appcast")
    failures += 1
}
exit(failures == 0 ? 0 : 1)
