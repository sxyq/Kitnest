import Foundation

// MARK: - FuzzyMatcher（FSearch 式模糊匹配引擎）
//
// 对标 GitHub 开源项目 FSearch（cboxdoerfer/fsearch，Windows「Everything」的
// 开源跨平台复刻）的核心搜索体验：
//   · 模糊匹配：query 与候选串按「子序列」匹配——字符按顺序出现即可命中，
//     不要求连续（"dcf" 也能命中 DocumentConverter.swift）；
//   · 即时精排：fzf 风格评分——连续匹配奖励、词边界奖励（分隔符/驼峰边界
//     后的首字符）、gap 惩罚（命中点越分散分越低）、靠前奖励。
// 返回命中字符的下标区间，供搜索结果行做「匹配高亮」（重点突出）。
//
// 与 FSearch 的实现差异（macOS 环境所致）：FSearch 启动时对全盘建内存索引后
// 即时过滤；我们借用系统 Spotlight（mdfind，毫秒级）做模糊预过滤，本地再精排，
// 效果等价且无需常驻后台索引进程。

public struct FuzzyMatch: Equatable, Sendable {
    /// 综合得分（越大越相关，用于结果排序）
    public let score: Int
    /// 命中字符在目标串中的下标（升序，用于高亮）
    public let indices: [Int]

    public init(score: Int, indices: [Int]) {
        self.score = score
        self.indices = indices
    }
}

public enum FuzzyMatcher {

    /// 词边界字符（其后首字符视为词首，给予边界奖励）
    private static let boundaryCharacters: Set<Character> = [
        "/", ".", "_", "-", " ", "@", "#", "(", ")", "[", "]", "{", "}",
    ]

    /// 模糊匹配入口（大小写不敏感）。nil = 不匹配。
    ///
    /// v292 实测：原实现每次把目标串转成 `Array<Character>`（每字符 16B），
    /// 127B 的路径要分配约 2KB；文件名索引单次查询会对几十万条候选各调一次。
    /// 不含回车的纯 ASCII 改走 UTF-8 字节快路径（1 字节 = 1 字符 = 1 个字素簇），
    /// 含非 ASCII 或 CRLF 时原样使用下面的字素簇实现。
    public static func match(_ pattern: String, in target: String) -> FuzzyMatch? {
        switch asciiMatch(pattern, in: target) {
        case .hit(let match): return match
        case .miss: return nil
        case .notApplicable: break
        }
        return unicodeMatch(pattern, in: target)
    }

    private enum FastResult {
        case notApplicable
        case miss
        case hit(FuzzyMatch)
    }

    private enum BooleanResult {
        case notApplicable
        case miss
        case hit
    }

    private static func asciiMatch(_ pattern: String, in target: String) -> FastResult {
        // 借用字符串的连续 UTF-8 存储，避免每条候选复制查询和目标数组。
        var pattern = pattern
        return pattern.withUTF8 { query -> FastResult in
            guard !query.isEmpty else { return .miss }
            for b in query where b >= 0x80 || b == 13 { return .notApplicable }
            var target = target
            return target.withUTF8 { bytes -> FastResult in
                // 混合文本的组合标记、CRLF 会改变字素簇边界，不能仅凭命中前缀选字节路径。
                for byte in bytes where byte >= 0x80 || byte == 13 { return .notApplicable }
                guard bytes.count >= query.count else { return .miss }
                if query.count > 32 {
                    let last = bytes.count - query.count
                    for start in 0...last {
                        guard asciiLower(bytes[start]) == asciiLower(query[0]) else { continue }
                        var matched = 1
                        while matched < query.count {
                            guard asciiLower(bytes[start + matched]) == asciiLower(query[matched]) else { break }
                            matched += 1
                        }
                        if matched == query.count {
                            let range = start..<(start + query.count)
                            return .hit(FuzzyMatch(score: 160 + query.count * 16, indices: Array(range)))
                        }
                    }
                    return .miss
                }

                var indices: [Int] = []
                indices.reserveCapacity(query.count)
                var cursor = 0
                for wanted in query {
                    let want = asciiLower(wanted)
                    var found = -1
                    while cursor < bytes.count {
                        if asciiLower(bytes[cursor]) == want { found = cursor; cursor += 1; break }
                        cursor += 1
                    }
                    guard found >= 0 else { return .miss }
                    indices.append(found)
                }
                return .hit(FuzzyMatch(score: rateASCII(indices: indices, original: bytes), indices: indices))
            }
        }
    }

    private static func asciiLower(_ b: UInt8) -> UInt8 { (b >= 65 && b <= 90) ? b + 32 : b }

    private static let asciiBoundary: Set<UInt8> = [
        47, 46, 95, 45, 32, 64, 35, 40, 41, 91, 93, 123, 125,
    ]

    private static func rateASCII(indices: [Int], original: UnsafeBufferPointer<UInt8>) -> Int {
        var total = 16 * indices.count
        var streak = 0
        for (j, i) in indices.enumerated() {
            if j > 0, indices[j - 1] == i - 1 { streak += 1 } else { streak = 0 }
            total += streak * 8
            if i == 0 {
                total += 14
            } else {
                let previous = original[i - 1]
                if asciiBoundary.contains(previous) {
                    total += 14
                } else if previous >= 97, previous <= 122, original[i] >= 65, original[i] <= 90 {
                    total += 10
                }
            }
            total += max(0, 8 - i / 2)
            if j > 0 {
                let gap = i - indices[j - 1] - 1
                total -= min(gap, 8)
            }
        }
        return total
    }

    private static func unicodeMatch(_ pattern: String, in target: String) -> FuzzyMatch? {
        let query = Array(pattern.lowercased())
        let lowered = Array(target.lowercased())
        guard !query.isEmpty, lowered.count >= query.count else { return nil }

        // 病态长查询（>32 字符）退化为精确子串直查，避免逐字回溯开销
        if query.count > 32 {
            guard let range = lowered.firstRange(of: query) else { return nil }
            return FuzzyMatch(score: 160 + query.count * 16, indices: Array(range))
        }

        // ① 贪心可行性：为 query 每个字符找「最早出现」位置
        var indices: [Int] = []
        indices.reserveCapacity(query.count)
        var cursor = 0
        for character in query {
            guard cursor < lowered.count,
                  let hit = lowered[cursor...].firstIndex(of: character) else { return nil }
            indices.append(hit)
            cursor = hit + 1
        }

        // 2026-11-25（二轮复核）：indices 是对 lowered（lowercased 数组）算的，
        // 而 rate 用它去索引 original（未转换数组）。大小写转换一旦改变长度
        //（如 "İ"→"i̇" 变两字符），索引就会越界或错位打分。长度一致才用
        // 位置评分，否则退化为长度无关的保守分。
        // 2026-11-26 修复（二轮 low）：长度不一致时再夹一次上界，保证返回的下标
        // 不会越出原串（高亮按 Set 判定不崩，但会整体错位）。
        let originalArray = Array(target)
        let sameLength = originalArray.count == lowered.count
        let score = sameLength ? rate(indices: indices, original: originalArray) : 16 * indices.count
        let safeIndices = sameLength ? indices : indices.filter { $0 < originalArray.count }
        return FuzzyMatch(score: score, indices: safeIndices)
    }

    /// 是否模糊命中（不关心得分与位置）
    ///
    /// v172（性能审阅）：原来直接 `match(...) != nil` —— 为了回答一个是非题，
    /// 会建 indices 数组、再转一次 `Array(target)` 算评分。
    /// 搜索面板每敲一个字对 200–800 条各调一次，这些全是白做。
    /// 这里走**纯子序列判定**：单趟扫描，零额外数组分配。
    public static func isMatch(_ pattern: String, in target: String) -> Bool {
        switch asciiIsMatch(pattern, in: target) {
        case .hit: return true
        case .miss: return false
        case .notApplicable: break
        }
        let query = pattern.lowercased()
        guard !query.isEmpty else { return false }
        var rest = query.makeIterator()
        guard var want = rest.next() else { return false }
        for ch in target.lowercased() where ch == want {
            guard let next = rest.next() else { return true }
            want = next
        }
        return false
    }

    private static func asciiIsMatch(_ pattern: String, in target: String) -> BooleanResult {
        var pattern = pattern
        return pattern.withUTF8 { query -> BooleanResult in
            guard !query.isEmpty else { return .miss }
            for byte in query where byte >= 0x80 || byte == 13 { return .notApplicable }
            var target = target
            return target.withUTF8 { bytes -> BooleanResult in
                for byte in bytes where byte >= 0x80 || byte == 13 { return .notApplicable }
                guard bytes.count >= query.count else { return .miss }
                var matched = 0
                for byte in bytes {
                    if asciiLower(byte) == asciiLower(query[matched]) {
                        matched += 1
                        if matched == query.count { return .hit }
                    }
                }
                return .miss
            }
        }
    }

    // MARK: 评分（fzf 风格简化版，全整型）

    private static func rate(indices: [Int], original: [Character]) -> Int {
        var total = 16 * indices.count
        var streak = 0
        for (j, i) in indices.enumerated() {
            // 连续匹配奖励：连续段越长加成越多
            if j > 0, indices[j - 1] == i - 1 { streak += 1 } else { streak = 0 }
            total += streak * 8
            // 词边界奖励：串首 / 分隔符后 / 驼峰边界（如 "fS" 的 S）
            if i == 0 {
                total += 14
            } else {
                let previous = original[i - 1]
                if boundaryCharacters.contains(previous) {
                    total += 14
                } else if previous.isLowercase, original[i].isUppercase {
                    total += 10
                }
            }
            // 靠前奖励：命中越早越好（线性衰减，16 字符后归零）
            total += max(0, 8 - i / 2)
            // gap 惩罚：与前一命中点之间跨度越大越扣（单段上限 8）
            if j > 0 {
                let gap = i - indices[j - 1] - 1
                total -= min(gap, 8)
            }
        }
        return total
    }
}
