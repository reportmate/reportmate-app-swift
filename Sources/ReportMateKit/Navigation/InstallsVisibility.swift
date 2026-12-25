/// Whether the fleet shows Installs. The API works it out and sends it as
/// `installs.show` beside the settings document; the app follows it as the web does.
public enum InstallsVisibility {
    static let name = "installs"

    /// Only an explicit false hides Installs, so an older server changes nothing.
    public static func show(_ response: JSONValue) -> Bool {
        response[field: APIKeys.Settings.installs][field: APIKeys.Installs.show].bool ?? true
    }

    /// Whether the report or device tab with this name is offered.
    public static func shows(_ page: String, when show: Bool) -> Bool {
        show || page != name
    }

    /// Whether a start-page picker lists this path. A saved choice stays listed.
    public static func offers(path: String, selected: String, when show: Bool) -> Bool {
        show || path != "/\(name)" || path == selected
    }

    /// Where a link goes: the dashboard for the hidden report, the device page
    /// for the hidden device tab. Other links are unchanged.
    public static func redirect(_ link: DeepLink, when show: Bool) -> DeepLink {
        if show { return link }
        switch link.target {
        case .report(name):
            return DeepLink(target: .dashboard, query: link.query.filter { $0.key == "platform" })
        case .device(let serial, name):
            return DeepLink(target: .device(serial: serial, tab: nil), query: link.query.filter { $0.key == "platform" })
        case .thisMac where link.query["tab"] == name:
            return DeepLink(target: .thisMac, query: link.query.filter { $0.key == "platform" })
        default:
            return link
        }
    }
}
