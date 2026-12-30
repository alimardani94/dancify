// Gets a dancer ready for the Dancers folder:
//
//   swift tools/pack-dancer.swift Some.dancer Dancers/cast-some.glb
//
// The app draws dancers with many textures at 1024 pixels, so anything larger only makes the download longer.
// Prints what CastFile.all needs.
import AppKit
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count == 3 else { print("usage: swift tools/pack-dancer.swift in.dancer out.glb"); exit(1) }
let input = try Data(contentsOf: URL(fileURLWithPath: args[1]))
var glb = input
if args[1].hasSuffix(".dancer") {
    let all = try PropertyListSerialization.propertyList(from: input, format: nil) as! [String: Any]
    glb = (all["files"] as! [String: Data])[(all["dancer"] as! [String: Any])["file"] as! String]!
}
func word(_ d: Data, _ at: Int) -> Int { Int(d[d.startIndex + at]) | Int(d[d.startIndex + at + 1]) << 8 | Int(d[d.startIndex + at + 2]) << 16 | Int(d[d.startIndex + at + 3]) << 24 }
let length = word(glb, 12)
var json = try JSONSerialization.jsonObject(with: glb.subdata(in: 20..<(20 + length))) as! [String: Any]
let start = 20 + length + 8, blob = glb.subdata(in: start..<(start + word(glb, 20 + length)))
var views = json["bufferViews"] as! [[String: Any]], images = json["images"] as? [[String: Any]] ?? []
let most = images.count > 3 ? 1024 : 2048
var smaller: [Int: Data] = [:]
func bytes(_ view: Int) -> Data { let v = views[view], from = v["byteOffset"] as? Int ?? 0; return blob.subdata(in: from..<(from + (v["byteLength"] as! Int))) }

for (i, image) in images.enumerated() {
    guard let view = image["bufferView"] as? Int, let source = CGImageSourceCreateWithData(bytes(view) as CFData, nil), let about = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { continue }
    let side = max(about[kCGImagePropertyPixelWidth] as! Int, about[kCGImagePropertyPixelHeight] as! Int)
    // The same way the app makes them smaller.
    guard side > most, let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: most, kCGImageSourceCreateThumbnailWithTransform: false] as CFDictionary) else { continue }
    let hasAlpha = about[kCGImagePropertyHasAlpha] as? Bool ?? false, out = NSMutableData()
    let to = CGImageDestinationCreateWithData(out, (hasAlpha ? UTType.png : .jpeg).identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(to, small, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
    guard CGImageDestinationFinalize(to), out.length < bytes(view).count else { continue }
    smaller[view] = out as Data
    images[i]["mimeType"] = hasAlpha ? "image/png" : "image/jpeg"
}
var packed = Data()
for i in views.indices {
    let d = smaller[i] ?? bytes(i)
    packed.append(Data(count: (4 - packed.count % 4) % 4))
    views[i]["byteOffset"] = packed.count; views[i]["byteLength"] = d.count
    packed.append(d)
}
packed.append(Data(count: (4 - packed.count % 4) % 4))
json["bufferViews"] = views; json["images"] = images
var buffer = (json["buffers"] as! [[String: Any]])[0]
buffer["byteLength"] = packed.count
json["buffers"] = [buffer]
var text = try JSONSerialization.data(withJSONObject: json)
text.append(Data(repeating: 32, count: (4 - text.count % 4) % 4))
func le(_ n: Int) -> Data { withUnsafeBytes(of: UInt32(n).littleEndian) { Data($0) } }
let out = Data("glTF".utf8) + le(2) + le(28 + text.count + packed.count) + le(text.count) + Data("JSON".utf8) + text + le(packed.count) + Data("BIN\0".utf8) + packed
try out.write(to: URL(fileURLWithPath: args[2]))
print("\(glb.count) → bytes: \(out.count), sha256: \"\(SHA256.hash(data: out).map { String(format: "%02x", $0) }.joined())\", \(smaller.count) pictures made smaller")
