import SwiftUI
import ReportMateKit

/// Application-wide state: configuration, the API client, navigation, the
/// global platform filter and the shared device list that powers search.
@MainActor
@Observable
final class AppState {
    // MARK: Configuration

    private(set) var configuration: AppConfiguration
    private(set) var api: ReportMateAPI
    var settings: SettingsDocument = .defaults
    var settingsLoaded = false

    /// Whether the fleet shows Installs. True until the API says otherwise.
    private(set) var showInstalls = true

    /// The report sections offered in navigation and menus.
    var visibleSections: [AppSection] {
        AppSection.allCases.filter { InstallsVisibility.shows($0.rawValue, when: showInstalls) }
    }

    /// Set when the last API call failed with 401/403, shown in the toolbar.
    var authProblem: String?

    // MARK: Page models

    /// Each page's data, kept across navigation (see `PageModels`).
    private(set) var pages = PageModels()

    // MARK: Navigation

    var section: AppSection = .dashboard {
        didSet { if section != oldValue, !keepingPath { path = NavigationPath(); history.append(.section(oldValue)); linkQuery = [:] } }
    }
    private var keepingPath = false
    var path = NavigationPath() {
        // Every way back (the Back button, a section change, the stack's own pop)
        // shortens the path; drop the routes it no longer holds so the page on
        // screen, and anything laid out for it, follows.
        didSet { syncRoutes() }
    }
    var showSearch = false
    var refreshRequested = 0
    /// Query from the last `reportmate://` link, consumed by the page it targets.
    var pendingDeepLink: DeepLink?
    /// Filters the visible page contributes to Copy Link.
    var linkQuery: [String: String] = [:]

    /// Show system-managed and trust-store certificates beside the actionable ones,
    /// on the Security report and the device Security tab. Off at launch, so the
    /// certificate figures match the dashboard until someone asks for more.
    var showSystemManagedCertificates = false

    private enum HistoryEntry { case section(AppSection) }
    private var history: [HistoryEntry] = []
    var canGoBack: Bool { !path.isEmpty || !history.isEmpty }

    // MARK: Platform filter

    var platformFilter: PlatformFilter {
        didSet { UserDefaults.standard.set(platformFilter.rawValue, forKey: "platformFilter") }
    }

    var includeArchived: Bool {
        didSet { UserDefaults.standard.set(includeArchived, forKey: "includeArchived") }
    }

    // MARK: Devices (shared by search, the Devices list and drill-downs)

    private(set) var devices: [DeviceSummary] = []
    private(set) var devicesLoading = false
    private(set) var devicesError: String?
    private(set) var devicesLoadedAt: Date?
    private var devicesTask: Task<Void, Never>?

    // MARK: Presentation

    /// True when the dashboard is hosted inside another app's window rather than its own.
    let embedded: Bool
    /// Settings as a sheet, used when embedded: the host app owns the Settings window.
    var settingsSheetShown = false
    /// Which of its own controls the dashboard draws when embedded.
    var chrome: ReportMateChrome = .standard

    /// Whether the dashboard draws its own device search field.
    var showsOwnSearch: Bool { !embedded || chrome.showsSearchField }

    // MARK: Host search

    /// The device query typed into the host's search field, when the host draws
    /// the search field instead of the dashboard. It filters the Devices list.
    private(set) var hostSearchQuery = ""

    /// Take the host's query: any text brings the Devices list forward, filtered
    /// by it, the way the dashboard's own search lands there; clearing it only
    /// clears the filter.
    func searchDevices(_ query: String) {
        guard query != hostSearchQuery else { return }
        hostSearchQuery = query
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if section != .devices { section = .devices }
        if !path.isEmpty { path = NavigationPath() }
    }

    /// Open the device that best matches the host's query; false when none does.
    @discardableResult
    func openBestDeviceMatch() -> Bool {
        guard let match = DeviceSearch.search(devices, query: hostSearchQuery, limit: 1).first else { return false }
        open(device: match.serialNumber)
        return true
    }

    /// Show Settings: the app's Settings window standalone, a sheet when embedded.
    func presentSettings(_ openSettings: OpenSettingsAction) {
        if embedded { settingsSheetShown = true } else { openSettings() }
    }

    /// `configuration` replaces the saved connection for this session; nil loads it
    /// from the app's preferences, the environment, a managed profile and the runner.
    /// The app never reads or writes the Keychain.
    init(configuration supplied: AppConfiguration? = nil, embedded: Bool = false) {
        self.embedded = embedded
        let config = supplied ?? AppConfiguration.load()
        // Leave the non-secret connection where reportmateutil finds it, including one
        // inherited from the runner that was never saved by hand.
        if supplied == nil { config.exportConnection() }
        configuration = config
        api = ReportMateAPI(configuration: config)
        connectionResolving = config.needsEntraResolution
        platformFilter = PlatformFilter(rawValue: UserDefaults.standard.string(forKey: "platformFilter") ?? "") ?? .all
        includeArchived = UserDefaults.standard.bool(forKey: "includeArchived")
    }

    /// True until the connection has settled on its credential (see
    /// `AppConfiguration.needsEntraResolution`). Pages wait for it, so no request goes
    /// out with an inherited passphrase that Entra is about to replace.
    private(set) var connectionResolving = false

    /// Settle the credential before the first request: an Entra sign-in takes the
    /// audience the API advertises, and an admin Mac that only inherited the runner's
    /// endpoint and passphrase moves to Entra when az can mint a token. No shared
    /// secret in the app, and reportmateutil follows through connection.json.
    func resolveConnection() async {
        guard configuration.needsEntraResolution else { connectionResolving = false; return }
        connectionResolving = true
        defer { connectionResolving = false }
        let resolved = await configuration.resolvingEntra()
        guard resolved != configuration else { return }
        update(configuration: resolved)
    }

    var isConfigured: Bool { configuration.isConfigured && !connectionResolving }

    func update(configuration: AppConfiguration) {
        configuration.save()
        self.configuration = configuration
        api = ReportMateAPI(configuration: configuration)
        authProblem = nil
        devices = []
        devicesLoadedAt = nil
        settingsLoaded = false
        showInstalls = true
        let width = pages.dashboardWidth
        pages = PageModels()
        pages.dashboardWidth = width
        refreshRequested += 1
    }

    /// Apply a configuration without persisting (used while testing a connection).
    func preview(configuration: AppConfiguration) -> ReportMateAPI {
        ReportMateAPI(configuration: configuration)
    }

    // MARK: Navigation helpers

    func navigate(to section: AppSection) {
        self.section = section
    }

    func open(device serial: String, tab: DeviceTab? = nil, filter: String? = nil) {
        var tab = tab, filter = filter
        if let requested = tab, !InstallsVisibility.shows(requested.rawValue, when: showInstalls) { tab = nil; filter = nil }
        push(Route.device(serial: serial, tab: tab, filter: filter))
    }

    func openApplicationUsage(_ appName: String, days: Int = 30, usages: [String] = [], catalogs: [String] = [], locations: [String] = []) {
        push(Route.applicationUsage(appName: appName, days: days, usages: usages, catalogs: catalogs, locations: locations))
    }

    func openApplicationCoverage() {
        push(Route.applicationCoverage)
    }

    func openThisMac(tab: DeviceTab? = nil, filter: String? = nil) {
        push(Route.localDevice(tab: tab, filter: filter))
    }

    /// Follow a `reportmate://` link (or a pasted web URL).
    func open(deepLink link: DeepLink) {
        let link = InstallsVisibility.redirect(link, when: showInstalls)
        // The web header carries the global platform toggle as ?platform=mac|win on
        // every page, and leaves it off for All; a link without it keeps the current
        // choice, as the web does.
        // `platform=macOS|Windows` on Management, Hardware or Identity is that report's own
        // filter (the card links use it), not the toggle, so it leaves the toggle alone.
        let reportPlatform: Bool = {
            if case .report(let name) = link.target, ReportLinkFilter.reportPlatformReports.contains(name) { return ["macOS", "Windows"].contains(link.query["platform"] ?? "") }
            return false
        }()
        switch reportPlatform ? nil : link.query["platform"]?.lowercased() {
        case "mac", "macos": platformFilter = .macOS
        case "win", "windows": platformFilter = .windows
        case "all": platformFilter = .all
        default: break
        }
        switch link.target {
        case .dashboard: section = .dashboard
        case .devices: section = .devices; pendingDeepLink = link
        case .device(let serial, let tab):
            if section == .dashboard || section == .devices { section = .devices }
            path = NavigationPath()
            // `tool` and `level` (the Management Tools Errors links) focus the log viewer on the
            // Management tab; they travel as the route's filter, `log:<tool>:<level>`.
            let logFocus = link.query["tool"].map { "log:\($0):\(link.query["level"] ?? "error")" }
            open(device: serial, tab: tab.flatMap(DeviceTab.init(rawValue:)), filter: logFocus ?? link.query["filter"])
        case .events, .eventsFailures: section = .events; pendingDeepLink = link
        case .report(let name):
            guard let s = AppSection(rawValue: name) else { break }
            // `?tab=` picks the module report's tab, as on the web; the tab's own view takes the link.
            var link = link
            let requested = link.query["tab"]
            let isThreats = s == .security && (requested == "threats" || (requested == "vulnerabilities" && link.query["view"] == "threats"))
            let tab = isThreats ? "threats" : ReportTabs.normalized(s, requested)
            if isThreats { link.query["view"] = nil }
            link.query["tab"] = tab.isEmpty ? nil : tab
            pages.reportTabs[s] = tab
            section = s
            if s == .identity, tab == "admins" { path = NavigationPath() }
            pendingDeepLink = link
        case .managementLogs:
            var link = link
            link.query["tab"] = "logs"
            pages.reportTabs[.management] = "logs"
            section = .management
            pendingDeepLink = link
        case .applicationUsage(let app):
            section = .applications
            let list: (String) -> [String] = { link.query[$0]?.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) } ?? [] }
            openApplicationUsage(app, days: Int(link.query["days"] ?? "") ?? 30, usages: list("usages"), catalogs: list("catalogs"), locations: list("locations"))
        case .applicationCoverage: section = .applications; openApplicationCoverage()
        case .settings:
            if embedded { settingsSheetShown = true } else { NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil) }
        case .thisMac:
            // Same treatment as a device link: replace whatever is open and land on the tab.
            section = .devices
            path = NavigationPath()
            openThisMac(tab: link.query["tab"].flatMap(DeviceTab.init(rawValue:)), filter: link.query["filter"])
        }
    }

    /// Take the pending link if it targets `section` and, on a module report, its tab.
    func consumeDeepLink(for section: AppSection, tab: String = "") -> DeepLink? {
        guard let link = pendingDeepLink, self.section == section, (link.query["tab"] ?? "") == tab else { return nil }
        pendingDeepLink = nil
        return link
    }

    /// A link to what is on screen: the pushed route, else the section with its filters.
    var currentDeepLink: DeepLink {
        var link = pageDeepLink
        // A page that carries its own `platform` filter (Management, Hardware, Identity) keeps it.
        guard link.query["platform"] == nil else { return link }
        switch platformFilter {
        case .macOS: link.query["platform"] = "mac"
        case .windows: link.query["platform"] = "win"
        case .all:
            if link.target == .report("identity"), link.query["tab"] == "admins" { link.query["platform"] = "all" }
        }
        return link
    }

    /// The page on screen without the global platform toggle.
    private var pageDeepLink: DeepLink {
        if let route = currentRoute {
            switch route {
            case .device(let serial, let tab, let filter):
                var q: [String: String] = [:]
                if let filter, filter.hasPrefix("log:") {
                    let parts = filter.split(separator: ":", maxSplits: 2).map(String.init)
                    if parts.count == 3 { q["tool"] = parts[1]; q["level"] = parts[2] }
                } else if let filter { q["filter"] = filter }
                return DeepLink(target: .device(serial: serial, tab: tab?.rawValue), query: q)
            case .applicationUsage(let app, let days, let usages, let catalogs, let locations):
                var q = ["days": String(days)]
                if !usages.isEmpty { q["usages"] = usages.joined(separator: ",") }
                if !catalogs.isEmpty { q["catalogs"] = catalogs.joined(separator: ",") }
                if !locations.isEmpty { q["locations"] = locations.joined(separator: ",") }
                return DeepLink(target: .applicationUsage(app: app), query: q)
            case .applicationCoverage: return DeepLink(target: .applicationCoverage)
            case .localDevice(let tab, let filter):
                var q: [String: String] = [:]
                if let tab { q["tab"] = tab.rawValue }
                if let filter { q["filter"] = filter }
                return DeepLink(target: .thisMac, query: q)
            }
        }
        switch section {
        case .dashboard: return DeepLink(target: .dashboard)
        case .devices: return DeepLink(target: .devices, query: linkQuery)
        case .events: return DeepLink(target: linkQuery["failures"] == "1" ? .eventsFailures : .events, query: linkQuery.filter { $0.key != "failures" })
        default:
            // A module report's tab travels as `?tab=`, the way the web links it.
            var q = linkQuery
            let tab = pages.tab(section)
            let isThreats = section == .security && tab == "threats"
            q["tab"] = isThreats ? "vulnerabilities" : tab.isEmpty ? nil : tab
            if isThreats { q["view"] = "threats" }
            return DeepLink(target: .report(section.rawValue), query: q)
        }
    }

    /// The section the top bar highlights. A device page belongs to no section, as on
    /// the web, where `/device/<serial>` highlights no tab; a drill-down such as one
    /// application's usage stays under its report.
    var highlightedSection: AppSection? {
        switch currentRoute {
        case .device, .localDevice: return nil
        default: return section
        }
    }

    /// The route on top of the navigation stack, tracked alongside `path`.
    private(set) var currentRoute: Route?
    private var routeStack: [Route] = []

    private func push(_ route: Route) {
        routeStack.append(route)
        path.append(route)
    }

    private func syncRoutes() {
        if routeStack.count > path.count { routeStack.removeLast(routeStack.count - path.count) }
        if currentRoute != routeStack.last { currentRoute = routeStack.last }
    }

    func goBack() {
        if !path.isEmpty {
            path.removeLast()
        } else if let last = history.popLast() {
            if case .section(let s) = last {
                // Avoid re-recording this hop.
                let saved = history
                section = s
                history = saved
            }
        }
    }

    // MARK: Report tabs and commands

    /// Show one of a module report's tabs; its filters start from what it last had.
    func selectReportTab(_ tab: String, in section: AppSection) {
        guard (section == .security && tab == "threats") || ReportTabs.tabs(for: section).contains(where: { $0.key == tab }) else { return }
        if self.section != section { self.section = section }
        path = NavigationPath()
        linkQuery = [:]
        pages.reportTabs[section] = tab
    }

    /// Step to the next or previous tab of the module report on screen.
    func stepReportTab(by offset: Int) {
        let tabs = ReportTabs.tabs(for: section)
        let current = pages.tab(section)
        let key = section == .security && current == "threats" ? "vulnerabilities" : current
        guard currentRoute == nil, !tabs.isEmpty, let i = tabs.firstIndex(where: { $0.key == key }) else { return }
        selectReportTab(tabs[(i + offset + tabs.count) % tabs.count].key, in: section)
    }

    var hasReportTabs: Bool { currentRoute == nil && !ReportTabs.tabs(for: section).isEmpty }

    /// The CSV export of the report on screen, for File › Export CSV; set by the report.
    var reportExport: (() -> Void)?

    var currentShareURL: String {
        let link = currentDeepLink
        if link.target == .report("identity"), link.query["tab"] == "admins" {
            return currentReportURL
        }
        return configuration.normalizedWebURL.flatMap { link.handoffURL(webBase: $0)?.absoluteString } ?? link.url.absoluteString
    }

    func copyCurrentLink() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(currentShareURL, forType: .string)
    }

    /// The address of what is on screen, for a CSV's provenance column.
    var currentReportURL: String {
        let link = currentDeepLink
        return configuration.normalizedWebURL.flatMap { link.webURL(base: $0)?.absoluteString } ?? link.url.absoluteString
    }

    // MARK: Devices

    /// Load (or reuse) the fleet device list. Cached for five minutes unless forced.
    func loadDevices(force: Bool = false) async {
        if !force, let at = devicesLoadedAt, Date().timeIntervalSince(at) < 300, !devices.isEmpty { return }
        if let task = devicesTask { await task.value; return }
        let task = Task { [weak self] in
            guard let self else { return }
            devicesLoading = true
            devicesError = nil
            do {
                let list = try await api.allDevices(includeArchived: includeArchived)
                devices = list
                devicesLoadedAt = Date()
                authProblem = nil
            } catch let error as APIError where error.isAuthFailure {
                authProblem = error.localizedDescription
                devicesError = error.localizedDescription
            } catch {
                devicesError = error.localizedDescription
            }
            devicesLoading = false
        }
        devicesTask = task
        await task.value
        devicesTask = nil
    }

    /// Devices visible under the global platform filter.
    var filteredDevices: [DeviceSummary] {
        guard platformFilter != .all else { return devices }
        return devices.filter { platformFilter.includes($0.platform) }
    }

    func device(serial: String) -> DeviceSummary? {
        devices.first { $0.serialNumber == serial }
    }

    /// Resolve a typed identifier (serial, asset tag, name) to a serial.
    func resolveIdentifier(_ identifier: String) async -> String? {
        await loadDevices()
        return DeviceSearch.resolve(identifier, in: devices)?.serialNumber ?? identifier
    }

    /// Name lookup used by event rows when the API gave only a serial.
    var deviceNameMap: [String: String] {
        var map: [String: String] = [:]
        for d in devices where d.name.lowercased() != "unknown" && d.name != d.serialNumber {
            map[d.serialNumber] = d.name
            if d.deviceId != d.serialNumber { map[d.deviceId] = d.name }
            if let tag = d.inventory.assetTag { map[tag] = d.name }
        }
        return map
    }

    // MARK: Settings

    func loadSettings() async {
        guard !settingsLoaded, isConfigured else { return }
        await reloadSettings()
    }

    func reloadSettings() async {
        guard isConfigured else { return }
        if let response = try? await api.settings() { apply(response) }
    }

    /// Take a settings response, leaving the Installs report if it is now hidden.
    func apply(_ response: SettingsResponse) {
        settings = response.value
        settingsLoaded = true
        showInstalls = response.showInstalls
        if !showInstalls { leaveInstalls() }
    }

    private func leaveInstalls() {
        history.removeAll { if case .section(.installs) = $0 { return true } else { return false } }
        if pendingDeepLink?.target == .report("installs") { pendingDeepLink = nil }
        guard section == .installs else { return }
        // A device opened from the report stays on screen; Back then lands on the dashboard.
        keepingPath = true
        section = .dashboard
        keepingPath = false
        linkQuery = [:]
    }

    /// Record an API error, surfacing auth failures in the toolbar.
    func note(_ error: Error) {
        if let apiError = error as? APIError, apiError.isAuthFailure {
            authProblem = apiError.localizedDescription
        }
    }
}
