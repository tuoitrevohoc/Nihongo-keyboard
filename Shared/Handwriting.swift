import CoreGraphics
import Foundation

/// Handwritten character recognition by template matching against the strokes
/// of ~7,000 kana and kanji (data/handwriting.bin, from KanjiVG).
/// Each stroke is resampled to a few points, the character is scaled to its
/// bounding box, and drawn strokes are aligned in order with each template's.
/// tools/handwriting.py is the reference implementation; tools/make_handwriting.py --test measures it.
final class HandwritingRecognizer {
    static let shared = HandwritingRecognizer()

    private struct Template {
        var character: String
        var offset: Int   // into `points`, in bytes
        var strokes: Int
    }

    private var templates: [Template] = []
    private var points: [UInt8] = []
    private var pointsPerStroke = 5
    private static let skip: Float = 70

    var isAvailable: Bool { !templates.isEmpty }

    private init() {
        guard let url = Bundle.main.url(forResource: "handwriting", withExtension: "bin")
                ?? Bundle.main.builtInPlugInsURL.flatMap({
                    Bundle(url: $0.appendingPathComponent("NihongoKeyboard.appex"))?.url(forResource: "handwriting", withExtension: "bin")
                }),
              let data = try? Data(contentsOf: url), data.count > 9,
              data.prefix(4) == Data("ZHW1".utf8) else { return }
        let bytes = [UInt8](data)
        func u32(_ at: Int) -> Int {
            Int(bytes[at]) | Int(bytes[at + 1]) << 8 | Int(bytes[at + 2]) << 16 | Int(bytes[at + 3]) << 24
        }
        let count = u32(4)
        pointsPerStroke = Int(bytes[8])
        var offset = 9
        templates.reserveCapacity(count)
        points.reserveCapacity(bytes.count)
        for _ in 0..<count {
            guard offset + 5 <= bytes.count, let scalar = Unicode.Scalar(u32(offset)) else { break }
            let strokes = Int(bytes[offset + 4])
            offset += 5
            let length = strokes * pointsPerStroke * 2
            guard offset + length <= bytes.count else { break }
            templates.append(Template(character: String(Character(scalar)), offset: points.count, strokes: strokes))
            points.append(contentsOf: bytes[offset..<offset + length])
            offset += length
        }
    }

    /// Best matches for the drawn strokes, best first.
    func recognize(_ drawn: [[CGPoint]], limit: Int = 12) -> [String] {
        let strokes = drawn.filter { !$0.isEmpty }
        guard !strokes.isEmpty, isAvailable else { return [] }
        let input = Self.normalize(strokes.map { Self.resample($0, count: pointsPerStroke) })
        let n = input.count
        var scored: [(Float, Int)] = []
        scored.reserveCapacity(2000)
        var previous = [Float](repeating: 0, count: 64), current = previous
        points.withUnsafeBufferPointer { buffer in
            for (index, template) in templates.enumerated() where abs(template.strokes - n) <= 3 {
                let m = template.strokes
                if previous.count < m + 1 { previous = .init(repeating: 0, count: m + 1); current = previous }
                for j in 0...m { previous[j] = Float(j) * Self.skip }
                for i in 1...n {
                    current[0] = Float(i) * Self.skip
                    let a = input[i - 1]
                    for j in 1...m {
                        let base = template.offset + (j - 1) * pointsPerStroke * 2
                        var cost: Float = 0
                        for k in 0..<pointsPerStroke {
                            let dx = a[k].x - Float(buffer[base + k * 2])
                            let dy = a[k].y - Float(buffer[base + k * 2 + 1])
                            cost += (dx * dx + dy * dy).squareRoot()
                        }
                        cost /= Float(pointsPerStroke)
                        current[j] = min(previous[j - 1] + cost, previous[j] + Self.skip, current[j - 1] + Self.skip)
                    }
                    swap(&previous, &current)
                }
                scored.append((previous[m] / Float(max(n, m)), index))
            }
        }
        // Templates are stored most frequent first; a stable sort keeps that order on ties.
        return scored.enumerated().sorted { ($0.element.0, $0.offset) < ($1.element.0, $1.offset) }
            .prefix(limit).map { templates[$0.element.1].character }
    }

    private struct Point { var x: Float; var y: Float }

    private static func resample(_ stroke: [CGPoint], count: Int) -> [Point] {
        let pts = stroke.map { Point(x: Float($0.x), y: Float($0.y)) }
        guard pts.count > 1 else { return Array(repeating: pts[0], count: count) }
        var lengths: [Float] = [0]
        for (a, b) in zip(pts, pts.dropFirst()) {
            lengths.append(lengths.last! + ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot())
        }
        let total = lengths.last!
        guard total > 0 else { return Array(repeating: pts[0], count: count) }
        var out: [Point] = [], j = 0
        for k in 0..<count {
            let target = total * Float(k) / Float(count - 1)
            while j < pts.count - 2, lengths[j + 1] < target { j += 1 }
            let span = lengths[j + 1] - lengths[j]
            let t = span == 0 ? 0 : min(max((target - lengths[j]) / span, 0), 1)
            out.append(Point(x: pts[j].x + (pts[j + 1].x - pts[j].x) * t, y: pts[j].y + (pts[j + 1].y - pts[j].y) * t))
        }
        return out
    }

    /// Bounding box into 0-255, aspect kept, centred (as in tools/handwriting.py).
    private static func normalize(_ strokes: [[Point]]) -> [[Point]] {
        let all = strokes.flatMap { $0 }
        let minX = all.map(\.x).min()!, maxX = all.map(\.x).max()!
        let minY = all.map(\.y).min()!, maxY = all.map(\.y).max()!
        let w = maxX - minX, h = maxY - minY
        let scale = 255 / max(w, h, 1e-6)
        let ox = (255 - w * scale) / 2 - minX * scale
        let oy = (255 - h * scale) / 2 - minY * scale
        return strokes.map { $0.map { Point(x: $0.x * scale + ox, y: $0.y * scale + oy) } }
    }
}
