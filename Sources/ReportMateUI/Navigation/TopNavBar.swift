import SwiftUI

/// The web app's header navigation: Dashboard, Devices, Events, then every
/// report as its own tab. Only when the window is too narrow for all of them
/// do the reports collapse into a menu, like the web's Reports dropdown. The
/// bar carries nothing else: the API endpoint lives in Settings, and a red dot
/// appears here only while the connection is failing.
struct TopNavBar: View {
    @Environment(AppState.self) private var appState
    /// Sharing one row with other controls (an embedded single-row header): no
    /// padding, background or status dot of its own, and the reports fold into
    /// the menu only when the width the row leaves cannot hold them.
    var fitsRow = false

    var body: some View {
        HStack(spacing: 12) {
            // The same tabs on every page, a device page included: the bar never changes
            // shape on navigation, so the toolbar never re-lays itself out mid-transition.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    ForEach(AppSection.fleet) { tab($0) }
                    Divider().frame(height: 18).padding(.horizontal, 4)
                    ForEach(reports) { tab($0) }
                }
                HStack(spacing: 4) {
                    ForEach(AppSection.fleet) { tab($0) }
                    reportsMenu
                }
            }
            if !fitsRow { Spacer(minLength: 8) }
            // Sharing a row, the row's own buttons and the page carry these states.
            if !fitsRow, let problem = appState.authProblem {
                Circle().fill(Color.red).frame(width: 7, height: 7).help(problem)
            } else if !fitsRow, !appState.isConfigured {
                Circle().fill(Color.gray).frame(width: 7, height: 7).help("Not connected: set the API endpoint in Settings")
            }
        }
        .padding(.horizontal, fitsRow ? 0 : 14)
        .padding(.vertical, fitsRow ? 0 : 7)
        .background(fitsRow ? Color.clear : Color.cardBackground)
        .overlay(alignment: .bottom) { if !fitsRow { Divider() } }
    }

    private var reports: [AppSection] { appState.visibleSections.filter(\.isReport) }

    private func select(_ section: AppSection) {
        appState.path = NavigationPath()
        appState.section = section
    }

    private func tab(_ section: AppSection) -> some View {
        let active = appState.highlightedSection == section
        return Button { select(section) } label: {
            HStack(spacing: 5) {
                Image(systemName: section.systemImage).appFont(fixed: 11)
                // Sized for the bold form so the active tab neither truncates nor
                // shifts its neighbours when the weight changes.
                ZStack {
                    Text(section.title).appFont(.callout, weight: .semibold).hidden()
                    Text(section.title).appFont(.callout, weight: active ? .semibold : .regular)
                }
                .fixedSize()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(active ? section.accent.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(active ? section.accent : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(section.keyEquivalent.map { "\(section.title) (⌘\($0.character))" } ?? section.title)
    }

    private var reportsMenu: some View {
        let current = appState.highlightedSection.flatMap { $0.isReport ? $0 : nil }
        return Menu {
            ForEach(reports) { section in
                Button { select(section) } label: { Label(section.title, systemImage: section.systemImage) }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: current?.systemImage ?? "doc.text.magnifyingglass").appFont(fixed: 11)
                Text(current.map { "Reports · \($0.title)" } ?? "Reports").appFont(.callout, weight: current == nil ? .regular : .semibold)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(current.map { $0.accent.opacity(0.14) } ?? Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(current?.accent ?? Color.secondary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}
