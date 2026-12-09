// Mints short Collection codes: swift scripts/license/codes.swift <count> > codes.txt
// Prints the codes (keep them private: each is a paid Collection) and appends their hashes to
// Resources/codes.bin, which ships in the app. Codes minted after a release work from the next one.
import CryptoKit
import Foundation

let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
let count = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 0 : 0
let binURL = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
    .appendingPathComponent("../../Resources/codes.bin").standardized

var known = Set<Data>()
if let d = try? Data(contentsOf: binURL) {
    for i in stride(from: 0, to: d.count - 11, by: 12) { known.insert(d.subdata(in: i..<i + 12)) }
}
var out = Data()
var rng = SystemRandomNumberGenerator()
var made = 0
while made < count {
    let code = String((0..<16).map { _ in alphabet[Int(rng.next(upperBound: UInt32(32)))] })
    let hash = Data(SHA256.hash(data: Data(("chuxue/code/" + code).utf8)).prefix(12))
    guard known.insert(hash).inserted else { continue }
    out.append(hash)
    let g = Array(code)
    print(stride(from: 0, to: 16, by: 4).map { String(g[$0..<$0 + 4]) }.joined(separator: "-"))
    made += 1
}
if !FileManager.default.fileExists(atPath: binURL.path) { FileManager.default.createFile(atPath: binURL.path, contents: nil) }
let h = try FileHandle(forWritingTo: binURL)
h.seekToEndOfFile()
h.write(out)
try h.close()
FileHandle.standardError.write("\(made) codes; \(known.count) in \(binURL.lastPathComponent)\n".data(using: .utf8)!)
