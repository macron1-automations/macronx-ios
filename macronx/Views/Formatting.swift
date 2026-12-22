import Foundation
import SwiftUI

nonisolated enum Formatting {
    private static let months: [(short: String, long: String, num: String)] = [
        ("Jan", "January", "01"),
        ("Feb", "February", "02"),
        ("Mar", "March", "03"),
        ("Apr", "April", "04"),
        ("May", "May", "05"),
        ("Jun", "June", "06"),
        ("Jul", "July", "07"),
        ("Aug", "August", "08"),
        ("Sep", "September", "09"),
        ("Oct", "October", "10"),
        ("Nov", "November", "11"),
        ("Dec", "December", "12")
    ]

    private struct TimestampParts {
        let date: Substring
        let year: Substring
        let month: Substring
        let day: Substring
        let hhmm: Substring?

        static func parse(_ s: String) -> TimestampParts? {
            guard s.count >= 10 else { return nil }
            let endIdx = s.index(s.startIndex, offsetBy: 10)
            let date = s[s.startIndex..<endIdx]
            let parts = date.split(separator: "-", omittingEmptySubsequences: false)
            guard parts.count == 3 else { return nil }

            let hhmm: Substring?
            if s.count >= 16 {
                let startTime = s.index(s.startIndex, offsetBy: 11)
                let endTime = s.index(s.startIndex, offsetBy: 16)
                hhmm = s[startTime..<endTime]
            } else {
                hhmm = nil
            }

            return TimestampParts(
                date: date,
                year: parts[0],
                month: parts[1],
                day: parts[2],
                hhmm: hhmm
            )
        }

        var monthShort: String {
            months.first(where: { $0.num == month })?.short ?? String(month)
        }

        var monthLong: String {
            months.first(where: { $0.num == month })?.long ?? String(month)
        }

        var trimmedDay: String {
            let stripped = day.drop(while: { $0 == "0" })
            return stripped.isEmpty ? "0" : String(stripped)
        }
    }

    /// Mirrors `macronx-tui/src/format.rs::date_short`: `"Jun 12, 2026"`
    static func dateShort(_ raw: String) -> String {
        guard let ts = TimestampParts.parse(raw) else { return raw }
        return "\(ts.monthShort) \(ts.trimmedDay), \(ts.year)"
    }

    /// Mirrors `macronx-tui/src/format.rs::datetime_long`: `"June 12, 2026 at 20:40 UTC"`
    static func dateTimeLong(_ raw: String) -> String {
        guard let ts = TimestampParts.parse(raw), let hhmm = ts.hhmm else { return raw }
        return "\(ts.monthLong) \(ts.trimmedDay), \(ts.year) at \(hhmm) UTC"
    }

    /// Mirrors `macronx-tui/src/format.rs::datetime_compact`: `"2026-06-12 20:40"`
    static func dateTimeCompact(_ raw: String) -> String {
        guard let ts = TimestampParts.parse(raw), let hhmm = ts.hhmm else { return raw }
        return "\(ts.date) \(hhmm)"
    }

    /// Mirrors `macronx-tui/src/ui/sidebar.rs::human_size`: `"5.1M"`, `"12K"`, `"42B"`
    static func humanSize(_ bytes: Int64) -> String {
        let kb: Double = 1024.0
        let mb: Double = kb * 1024.0
        let b = Double(max(bytes, 0))
        if b >= mb {
            return String(format: "%.1fM", b / mb)
        } else if b >= kb {
            return String(format: "%.0fK", b / kb)
        } else {
            return "\(max(bytes, 0))B"
        }
    }

    /// Mirrors `macronx-tui/src/ui/sidebar.rs::format_duration`: `"02:45"`
    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(Int(seconds.rounded(.down)), 0)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

enum TagPalette {
    /// Mirrors `macronx-tui/src/ui/inbox_list.rs::tag_color`.
    static func color(for rawColor: String?) -> Color {
        guard let raw = rawColor?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !raw.isEmpty else {
            return .secondary
        }
        if raw.contains("purple") || raw.contains("violet") { return .purple }
        if raw.contains("blue") || raw.contains("indigo") { return .blue }
        if raw.contains("green") || raw.contains("emerald") { return .green }
        if raw.contains("red") || raw.contains("rose") { return .red }
        if raw.contains("orange") || raw.contains("amber") { return .orange }
        if raw.contains("pink") { return .pink }
        if raw.contains("cyan") || raw.contains("teal") { return .cyan }
        if raw.contains("gray") || raw.contains("grey") { return .gray }
        if let hex = Color(hex: raw) { return hex }
        return .primary
    }
}

private extension Color {
    init?(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else {
            return nil
        }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
