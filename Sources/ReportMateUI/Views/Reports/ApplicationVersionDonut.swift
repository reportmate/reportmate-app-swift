import Charts
import SwiftUI
import ReportMateKit

struct ApplicationVersionDonut: View {
    let card: VersionCard
    let selected: [String]
    let toggle: (String, String) -> Void
    @State private var otherExpanded = false

    private struct Slice: Identifiable {
        let version: String?
        let count: Int
        let color: Color
        let selected: Bool

        var id: String { version.map { "version:\($0)" } ?? "other" }
        var label: String {
            guard let version else { return "Other versions" }
            if Self.isUnknown(version) { return "Unknown" }
            return Self.sortKey(version) == version ? "v\(version)" : version
        }

        static func isUnknown(_ version: String) -> Bool {
            let value = version.trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty || value.lowercased() == "unknown"
        }

        static func sortKey(_ version: String) -> String {
            if version.lowercased().hasPrefix("v"), version.dropFirst().first?.isNumber == true {
                return String(version.dropFirst())
            }
            return version
        }
    }

    var body: some View {
        let entries = card.versions.filter { $0.count > 0 }.sorted {
            let aUnknown = Slice.isUnknown($0.version), bUnknown = Slice.isUnknown($1.version)
            if aUnknown != bUnknown { return !aUnknown }
            return ApplicationsReport.compareVersions(Slice.sortKey($0.version), Slice.sortKey($1.version)) == .orderedDescending
        }
        let total = entries.reduce(0) { $0 + $1.count }
        let knownCount = entries.filter { !Slice.isUnknown($0.version) }.count
        let versions = entries.enumerated().map { index, entry in
            Slice(version: entry.version, count: entry.count,
                  color: index < knownCount ? OSVersionWidget.temperatureColor(index: index, total: knownCount, lighten: false) : Color(hex: "#6b7280"),
                  selected: selected.contains(ApplicationsReport.versionFilter(app: card.name, version: entry.version)))
        }
        // Keep the age endpoints visible. Give the remaining slots to the largest slices.
        let middle = versions.indices.filter { $0 > 0 && $0 != knownCount - 1 && Double(versions[$0].count) >= Double(total) * 0.02 }
            .sorted { versions[$0].count > versions[$1].count }.prefix(4)
        let visible = Set(middle).union([0, knownCount - 1])
        let other = versions.indices.filter { !visible.contains($0) }.map { versions[$0] }
        let slices = other.count > 1
            ? versions.indices.filter { visible.contains($0) }.map { versions[$0] } + [
                Slice(version: nil, count: other.reduce(0) { $0 + $1.count }, color: Color(hex: "#6b7280"),
                      selected: other.contains(where: \.selected))
            ]
            : versions
        let hasSelection = versions.contains(where: \.selected)
        let maxCount = slices.map(\.count).max() ?? 1

        if total > 0 {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(card.name).appFont(.callout, weight: .semibold).lineLimit(1).help(card.name)
                    Spacer()
                    Text("\(card.total.formatted()) \(card.total == 1 ? "device" : "devices")")
                        .appFont(.caption2).foregroundStyle(.secondary)
                }
                HStack(alignment: .center, spacing: 12) {
                    Chart(slices) { slice in
                        SectorMark(angle: .value("Devices", slice.count), innerRadius: .ratio(0.66), angularInset: 0.4)
                            .foregroundStyle(slice.color)
                            .opacity(hasSelection && !slice.selected ? 0.35 : 1)
                    }
                    .chartLegend(.hidden)
                    .frame(width: 130, height: 130)
                    .accessibilityHidden(true)

                    VStack(spacing: 4) {
                        ForEach(slices) { slice in
                            row(slice, total: total, maxCount: maxCount, otherCount: other.count)
                        }
                        if otherExpanded && other.count > 1 {
                            ForEach(other) { slice in
                                row(slice, total: total, maxCount: maxCount, otherCount: 0).padding(.leading, 10)
                            }
                        }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(Color.subtleBackground, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.cardBorder))
        }
    }

    private func row(_ slice: Slice, total: Int, maxCount: Int, otherCount: Int) -> some View {
        Button {
            if let version = slice.version { toggle(version, card.name) }
            else { otherExpanded.toggle() }
        } label: {
            HStack(spacing: 6) {
                Text(slice.version == nil ? "\(slice.label) (\(otherCount))" : slice.label)
                    .appFont(.caption, weight: slice.selected ? .bold : .medium)
                    .lineLimit(1)
                if slice.version == nil {
                    Image(systemName: otherExpanded ? "chevron.down" : "chevron.right").appFont(.caption2)
                }
                Spacer(minLength: 4)
                let count = slice.count.formatted()
                let barWidth = min(68, max(68 * Double(slice.count) / Double(maxCount), Double(count.count * 7 + 12)))
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.15))
                    RoundedRectangle(cornerRadius: 4).fill(slice.color)
                        .frame(width: barWidth)
                        .overlay(alignment: .trailing) {
                            Text(count).appFont(.caption2, weight: .semibold).monospacedDigit()
                                .foregroundStyle(slice.version == nil || Slice.isUnknown(slice.version ?? "") ? Color.white : Color.black)
                                .padding(.trailing, 5)
                        }
                }
                .frame(width: 68, height: 18)
                let share = (Double(slice.count) / Double(total)).formatted(.percent.precision(.fractionLength(0...1)))
                Text(share).appFont(.caption2).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 36, alignment: .trailing)
            }
            .padding(4)
            .frame(maxWidth: .infinity)
            .background(slice.selected ? Color.blue.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(slice.label)
        .accessibilityAddTraits(slice.selected ? .isSelected : [])
    }
}
