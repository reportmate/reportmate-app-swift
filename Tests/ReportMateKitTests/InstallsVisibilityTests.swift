import Testing
import Foundation
@testable import ReportMateKit

private func json(_ text: String) -> JSONValue { try! JSONValue.parse(Data(text.utf8)) }

@Suite struct InstallsVisibilityTests {
    @Test func followsTheAPIAnswer() {
        #expect(SettingsResponse(json: json(#"{"installs":{"show":true}}"#)).showInstalls)
        #expect(!SettingsResponse(json: json(#"{"installs":{"show":false}}"#)).showInstalls)
    }

    @Test func showsWhenTheAnswerIsMissingOrNull() {
        for text in ["{}", #"{"installs":null}"#, #"{"installs":{}}"#, #"{"installs":{"show":null}}"#] {
            #expect(SettingsResponse(json: json(text)).showInstalls, "\(text)")
        }
    }

    @Test func hidesOnlyTheInstallsReportAndTab() {
        #expect(DeepLink.reportNames.filter { !InstallsVisibility.shows($0, when: false) } == ["installs"])
        #expect(DeepLink.deviceTabs.filter { !InstallsVisibility.shows($0, when: false) } == ["installs"])
        #expect(DeepLink.deviceTabs.allSatisfy { InstallsVisibility.shows($0, when: true) })
    }

    @Test func startPagePickerKeepsASavedChoice() {
        #expect(!InstallsVisibility.offers(path: "/installs", selected: "/events", when: false))
        #expect(InstallsVisibility.offers(path: "/installs", selected: "/installs", when: false))
        #expect(InstallsVisibility.offers(path: "/installs", selected: "/events", when: true))
        #expect(InstallsVisibility.offers(path: "/devices", selected: "/events", when: false))
    }

    @Test func linksToHiddenPagesGoSomewhereSensible() {
        let report = DeepLink(target: .report("installs"), query: ["filter": "errors", "platform": "mac"])
        #expect(InstallsVisibility.redirect(report, when: false) == DeepLink(target: .dashboard, query: ["platform": "mac"]))
        #expect(InstallsVisibility.redirect(report, when: true) == report)

        let tab = DeepLink(target: .device(serial: "SAMPLE1", tab: "installs"), query: ["filter": "errors"])
        #expect(InstallsVisibility.redirect(tab, when: false) == DeepLink(target: .device(serial: "SAMPLE1", tab: nil)))

        let local = DeepLink(target: .thisMac, query: ["tab": "installs"])
        #expect(InstallsVisibility.redirect(local, when: false) == DeepLink(target: .thisMac))

        let logs = DeepLink(target: .device(serial: "SAMPLE1", tab: "management"), query: ["tool": "installs"])
        #expect(InstallsVisibility.redirect(logs, when: false) == logs)
    }

    @Test func savingSettingsKeepsTheSavedChoice() throws {
        let response = SettingsResponse(json: json(#"{"value":{"general":{"showInstalls":"off"}}}"#))
        let saved = try JSONValue.parse(JSONEncoder().encode(response.value))
        #expect(saved["general"]["showInstalls"].string == "off")
    }
}
