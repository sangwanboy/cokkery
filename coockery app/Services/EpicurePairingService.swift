import Foundation
import Accelerate

/// On-device ingredient-affinity engine backed by the bundled Epicure embeddings.
///
/// Loads `epicure.bin` (L2-normalized Float32 embeddings + named flavor/cuisine/USDA
/// axis directions) and `epicure_index.json` (names + matcher dictionary). All scores
/// are pure functions of the bundled artefacts — no network, no model inference.
///
/// `shared` is an OPTIONAL: if the resources are missing or fail validation the whole
/// service is `nil` and callers (see `EpicureGrounding`) degrade to no grounding.
final class EpicurePairingService {
    static let shared: EpicurePairingService? = EpicurePairingService()

    struct Pairing { let a: String; let b: String; let score: Float }
    struct Neighbor { let name: String; let sim: Float }
    struct AxisValue { let axis: String; let score: Float }

    let n: Int            // ingredient count (1790)
    let d: Int            // embedding dims (300)
    let axisCount: Int    // named axes (36)

    private let emb: [Float]    // owned copy, n*d, row-major, unit rows
    private let dirs: [Float]   // owned copy, axisCount*d, row-major, unit
    private let names: [String]
    private let axisNames: [String]
    private let nameToRow: [String: Int]
    let cuisineRange: Range<Int>
    let flavorRange: Range<Int>

    private struct Index: Decodable {
        let names: [String]
        let axisNames: [String]
        let categories: [String]
        let nameToRow: [String: Int]
    }

    private init?() {
        guard let binURL = Bundle.main.url(forResource: "epicure", withExtension: "bin"),
              let raw = try? Data(contentsOf: binURL, options: .mappedIfSafe),
              let idxURL = Bundle.main.url(forResource: "epicure_index", withExtension: "json"),
              let idxData = try? Data(contentsOf: idxURL),
              let idx = try? JSONDecoder().decode(Index.self, from: idxData)
        else {
            #if DEBUG
            assertionFailure("EpicurePairingService: missing/invalid resources — grounding disabled.")
            #endif
            return nil
        }

        // Validate header + copy the Float blocks out of the mmap WITHOUT escaping
        // the closure's base pointer (copyMemory = memcpy, no alignment assumption).
        let parsed: (n: Int, d: Int, a: Int, emb: [Float], dirs: [Float])? =
        raw.withUnsafeBytes { rawBuf -> (Int, Int, Int, [Float], [Float])? in
            guard rawBuf.count >= 32 else { return nil }
            let bytes = rawBuf.bindMemory(to: UInt8.self)
            // MAGIC == "EPIC"
            guard bytes[0] == 0x45, bytes[1] == 0x50, bytes[2] == 0x49, bytes[3] == 0x43 else { return nil }
            guard bytes[4] == 1 else { return nil } // version
            func u32(_ off: Int) -> Int {
                Int(UInt32(bytes[off]) | UInt32(bytes[off + 1]) << 8
                    | UInt32(bytes[off + 2]) << 16 | UInt32(bytes[off + 3]) << 24)
            }
            let N = u32(8), D = u32(12), A = u32(16)
            guard N > 0, D > 0, A > 0 else { return nil }
            let embCount = N * D, dirCount = A * D
            // 32 header + emb + dirs + (p10,p90) + 4-byte/row meta
            let expected = 32 + embCount * 4 + dirCount * 4 + A * 4 * 2 + N * 4
            guard expected == rawBuf.count else { return nil }
            var off = 32
            func floats(_ count: Int) -> [Float] {
                let arr = [Float](unsafeUninitializedCapacity: count) { dst, filled in
                    let src = rawBuf.baseAddress!.advanced(by: off)
                    UnsafeMutableRawPointer(dst.baseAddress!).copyMemory(from: src, byteCount: count * 4)
                    filled = count
                }
                off += count * 4
                return arr
            }
            let e = floats(embCount), dr = floats(dirCount)
            // p10/p90 and per-row meta are not needed at runtime by the current grounding;
            // they remain in the file for future use and are covered by the size check above.
            return (N, D, A, e, dr)
        }

        guard let p = parsed else {
            #if DEBUG
            assertionFailure("EpicurePairingService: header/size validation failed.")
            #endif
            return nil
        }

        self.n = p.n
        self.d = p.d
        self.axisCount = p.a
        self.emb = p.emb
        self.dirs = p.dirs
        self.names = idx.names
        self.axisNames = idx.axisNames
        self.nameToRow = idx.nameToRow

        // Derive axis ranges from the sidecar axis-name prefixes (source of truth),
        // not from hardcoded counts. Layout is [cuisine…, cf_…, usda_…].
        let firstFlavor = idx.axisNames.firstIndex { $0.hasPrefix("cf_") } ?? idx.axisNames.count
        let firstUsda = idx.axisNames.firstIndex { $0.hasPrefix("usda_") } ?? idx.axisNames.count
        self.cuisineRange = 0..<firstFlavor
        self.flavorRange = firstFlavor..<firstUsda

        guard idx.axisNames.count == p.a, idx.names.count == p.n else {
            #if DEBUG
            assertionFailure("EpicurePairingService: sidecar/header desync.")
            #endif
            return nil
        }
    }

    // MARK: - Name resolution (de-pluralize → exact → modifier-strip → word-overlap)

    /// Resolve a free-text ingredient name to a row index, or nil if no confident match.
    func resolve(_ raw: String) -> Int? {
        let key = normalize(raw)
        if key.isEmpty { return nil }
        if let r = nameToRow[key] { return r }

        let dp = dePluralize(key)
        if dp != key, let r = nameToRow[dp] { return r }

        let stripped = stripModifiers(dp)
        if stripped != dp, !stripped.isEmpty {
            if let r = nameToRow[stripped] { return r }
            let sdp = dePluralize(stripped)
            if sdp != stripped, let r = nameToRow[sdp] { return r }
        }

        return wordOverlapMatch(stripped.isEmpty ? dp : stripped)
    }

    private func normalize(_ s: String) -> String {
        let lowered = s.lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        return lowered.split(whereSeparator: { $0 == " " }).joined(separator: " ")
    }

    private func dePluralize(_ s: String) -> String {
        if s.hasSuffix("ies"), s.count > 4 { return String(s.dropLast(3)) + "y" }
        if s.hasSuffix("es"), s.count > 3 { return String(s.dropLast(2)) }
        if s.hasSuffix("s"), !s.hasSuffix("ss"), s.count > 3 { return String(s.dropLast()) }
        return s
    }

    /// Common cooking descriptors that don't change which ingredient row applies.
    private static let modifiers: Set<String> = [
        "fresh", "dried", "ground", "chopped", "minced", "sliced", "diced", "grated",
        "raw", "cooked", "roasted", "toasted", "ripe", "large", "small", "medium",
        "whole", "boneless", "skinless", "frozen", "canned", "organic", "extra",
        "virgin", "fine", "coarse", "smoked", "crushed", "shredded", "peeled",
    ]

    private func stripModifiers(_ s: String) -> String {
        let kept = s.split(separator: " ").map(String.init).filter { !Self.modifiers.contains($0) }
        return kept.joined(separator: " ")
    }

    /// Conservative last-resort match: among names that share words with the query,
    /// pick the highest Jaccard overlap and require ≥ 0.5 (avoids "chicken stock"→"chicken").
    private func wordOverlapMatch(_ s: String) -> Int? {
        let qWords = Set(s.split(separator: " ").map(String.init))
        guard !qWords.isEmpty else { return nil }
        var bestRow: Int?
        var bestScore: Double = 0.5  // threshold
        for (row, name) in names.enumerated() {
            let nWords = Set(name.split(separator: " ").map(String.init))
            if nWords.isEmpty { continue }
            let inter = qWords.intersection(nWords).count
            if inter == 0 { continue }
            let union = qWords.union(nWords).count
            let jac = Double(inter) / Double(union)
            if jac > bestScore { bestScore = jac; bestRow = row }
        }
        return bestRow
    }

    // MARK: - Scores

    /// Cosine affinity (== dot product of two unit vectors), rounded to 2 dp.
    func pairingScore(_ a: String, _ b: String) -> Pairing? {
        guard let ra = resolve(a), let rb = resolve(b), ra != rb else { return nil }
        let s = emb.withUnsafeBufferPointer { buf -> Float in
            cblas_sdot(Int32(d), buf.baseAddress! + ra * d, 1, buf.baseAddress! + rb * d, 1)
        }
        return Pairing(a: names[ra], b: names[rb], score: (s * 100).rounded() / 100)
    }

    /// Top-k nearest ingredients by cosine. Used only for a genuinely-resolved ingredient.
    func neighbors(_ name: String, topK: Int = 5) -> [Neighbor] {
        guard let r = resolve(name) else { return [] }
        var sims = [Float](repeating: 0, count: n)
        emb.withUnsafeBufferPointer { buf in
            cblas_sgemv(CblasRowMajor, CblasNoTrans, Int32(n), Int32(d), 1,
                        buf.baseAddress!, Int32(d), buf.baseAddress! + r * d, 1, 0, &sims, 1)
        }
        sims[r] = -.infinity
        let order = sims.indices.sorted { sims[$0] > sims[$1] }.prefix(topK)
        return order.map { Neighbor(name: names[$0], sim: sims[$0]) }
    }

    /// Dominant flavor axes + best-fit cuisine for the *set* (mean → unit → axis dots).
    /// Validated by EpicureGroundingTests against [tomato,basil,garlic].
    func centroidFlavorAndCuisine(_ ingredients: [String], topFlavors: Int = 3)
        -> (flavors: [AxisValue], cuisine: AxisValue?) {
        let rows = ingredients.compactMap(resolve)
        guard !rows.isEmpty else { return ([], nil) }
        var c = [Float](repeating: 0, count: d)
        emb.withUnsafeBufferPointer { buf in
            for r in rows { cblas_saxpy(Int32(d), 1, buf.baseAddress! + r * d, 1, &c, 1) }
        }
        cblas_sscal(Int32(d), 1 / Float(rows.count), &c, 1)
        let nrm = cblas_snrm2(Int32(d), c, 1)
        if nrm > 0 { cblas_sscal(Int32(d), 1 / nrm, &c, 1) }
        let flavors = axisProfile(vec: c, range: flavorRange, top: topFlavors)
        let cuisine = axisProfile(vec: c, range: cuisineRange, top: 1).first
        return (flavors, cuisine)
    }

    private func axisProfile(vec: [Float], range: Range<Int>, top: Int) -> [AxisValue] {
        var out: [AxisValue] = []
        dirs.withUnsafeBufferPointer { db in
            vec.withUnsafeBufferPointer { vb in
                for a in range {
                    let s = cblas_sdot(Int32(d), vb.baseAddress!, 1, db.baseAddress! + a * d, 1)
                    out.append(AxisValue(axis: axisNames[a], score: s))
                }
            }
        }
        return Array(out.sorted { $0.score > $1.score }.prefix(top))
    }
}
