import UIKit
import Vision
import DXCore

/// Turns a downloaded Hepburn map into pixels and reads the time from its title
enum HepburnImage {
    static func decode(_ data: Data) throws -> (map: HepburnMap, title: String) {
        guard HepburnMap.isPNG(data), let cg = UIImage(data: data)?.cgImage else { throw HepburnError.notImage }
        let w = cg.width
        let h = cg.height
        guard w == HepburnMap.width, h == HepburnMap.height else { throw HepburnError.wrongSize(w, h) }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw HepburnError.notImage }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let base = ctx.data else { throw HepburnError.notImage }
        let map = try HepburnMap(width: w, height: h, rgba: Data(bytes: base, count: w * h * 4))
        return (map, title(cg))
    }

    /// The lettering in the top tenth of the picture
    static func title(_ cg: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.regionOfInterest = CGRect(x: 0, y: 0.9, width: 1, height: 0.1)
        do {
            try VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        } catch {
            return ""
        }
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: " ")
    }
}
