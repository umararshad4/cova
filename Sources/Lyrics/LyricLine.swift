import Foundation

/// One timestamped line of an LRC file.
struct LyricLine: Equatable {
    var time: TimeInterval
    var text: String
}

/// Parses LRC, the format every lyrics source has agreed on since Winamp.
///
/// Pure, and worth the file: the format has three timestamp shapes in the wild, a line can carry
/// several timestamps (a repeated chorus), and metadata tags look exactly like timestamps until you
/// check whether the bracket contains digits.
enum LRC {
    /// `[mm:ss.xx]`, `[mm:ss.xxx]` or `[mm:ss]`, one or more per line.
    private static let stamp = try? NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]"#)

    static func parse(_ raw: String) -> [LyricLine] {
        guard let stamp else { return [] }
        var lines: [LyricLine] = []

        for line in raw.split(separator: "\n", omittingEmptySubsequences: false) {
            let text = String(line)
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            let matches = stamp.matches(in: text, range: range)
            // No timestamp means a metadata tag (`[ar:…]`) or a blank line. Neither is a lyric.
            guard !matches.isEmpty, let last = matches.last,
                  let contentRange = Range(NSRange(location: last.range.upperBound,
                                                   length: range.length - last.range.upperBound),
                                           in: text)
            else { continue }

            let content = text[contentRange].trimmingCharacters(in: .whitespaces)
            for match in matches {
                guard let time = seconds(from: match, in: text) else { continue }
                lines.append(LyricLine(time: time, text: content))
            }
        }
        return lines.sorted { $0.time < $1.time }
    }

    private static func seconds(from match: NSTextCheckingResult, in text: String) -> TimeInterval? {
        func group(_ index: Int) -> String? {
            guard index < match.numberOfRanges,
                  let range = Range(match.range(at: index), in: text) else { return nil }
            return String(text[range])
        }
        guard let minutes = group(1).flatMap(Double.init),
              let secs = group(2).flatMap(Double.init)
        else { return nil }
        // A two-digit fraction is hundredths, a three-digit one is milliseconds. Treating "50" as
        // 50 ms rather than 500 ms drifts every line by half a second.
        var fraction = 0.0
        if let raw = group(3), let value = Double(raw) {
            fraction = value / pow(10, Double(raw.count))
        }
        return minutes * 60 + secs + fraction
    }

    /// Which line is showing at `position`, and the one after it.
    ///
    /// Binary search rather than a scan: this is asked on every frame of a `TimelineView` while a
    /// song plays, and a linear walk over a four-minute song is a hundred comparisons a frame.
    static func index(at position: TimeInterval, in lines: [LyricLine]) -> Int? {
        guard !lines.isEmpty, position >= lines[0].time else { return nil }
        var low = 0
        var high = lines.count - 1
        var best = 0
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= position {
                best = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return best
    }
}
