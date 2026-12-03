import Testing
import Foundation
@testable import ReportMateKit

@Suite struct JSONValueTests {
    @Test func decodesMixedTree() throws {
        let text = #"{"a": 1, "b": "two", "c": [true, null, 3.5], "d": {"e_f": "g"}}"#
        let v = try JSONValue.parse(Data(text.utf8))
        #expect(v["a"].int == 1)
        #expect(v["b"].string == "two")
        #expect(v["c"][0].bool == true)
        #expect(v["c"][1].isNull)
        #expect(v["c"][2].double == 3.5)
        #expect(v["d"]["e_f"].string == "g")
        #expect(v["d"].normalizedKeys()["eF"].string == "g")
        #expect(v[path: "d.e_f"].string == "g")
    }

    @Test func boolish() {
        #expect(JSONValue.string("true").boolish)
        #expect(JSONValue.string("1").boolish)
        #expect(JSONValue.number(1).boolish)
        #expect(!JSONValue.string("false").boolish)
        #expect(JSONValue.null.boolishIfPresent == nil)
        #expect(JSONValue.string("no").boolishIfPresent == false)
    }

    @Test func numberCoercesToString() {
        #expect(JSONValue.number(26200).string == "26200")
        #expect(JSONValue.number(2.5).string == "2.5")
    }
}

@Suite struct DateTests {
    @Test func parsesPythonIsoFormat() {
        #expect(FlexibleDate.parse("2026-09-09T12:34:56.123456+00:00") != nil)
        #expect(FlexibleDate.parse("2026-09-09T12:34:56.123456") != nil)
        #expect(FlexibleDate.parse("2026-09-09T12:34:56Z") != nil)
        #expect(FlexibleDate.parse("2026-09-09 12:34:56") != nil)
        #expect(FlexibleDate.parse("1765940509.72615") != nil)
        #expect(FlexibleDate.parse("null") == nil)
        #expect(FlexibleDate.parse("") == nil)
    }

    @Test func relativeTime() {
        let now = Date()
        #expect(TimeFormatting.relative(now.addingTimeInterval(-5), now: now) == "just now")
        #expect(TimeFormatting.relative(now.addingTimeInterval(-90), now: now) == "1 minute ago")
        #expect(TimeFormatting.relative(now.addingTimeInterval(-7200), now: now) == "2 hours ago")
        #expect(TimeFormatting.relative(now.addingTimeInterval(-3 * 86400), now: now) == "3 days ago")
        #expect(TimeFormatting.relative(nil as Date?) == "never")
    }
}

@Suite struct DeviceStatusTests {
    @Test func thresholds() {
        let now = Date()
        #expect(DeviceStatus.calculate(lastSeen: now.addingTimeInterval(-3600), now: now) == .active)
        #expect(DeviceStatus.calculate(lastSeen: now.addingTimeInterval(-2 * 86400), now: now) == .stale)
        #expect(DeviceStatus.calculate(lastSeen: now.addingTimeInterval(-10 * 86400), now: now) == .missing)
        #expect(DeviceStatus.calculate(lastSeen: nil as Date?, now: now) == .missing)
        #expect(DeviceStatus.calculate(lastSeen: now, archived: true, now: now) == .archived)
    }
}

@Suite struct PlatformTests {
    @Test func normalize() {
        #expect(Platform.normalize("macOS") == .macOS)
        #expect(Platform.normalize("Darwin") == .macOS)
        #expect(Platform.normalize("Windows 11 Pro") == .windows)
        #expect(Platform.normalize("win") == .windows)
        #expect(Platform.normalize(nil) == .unknown)
    }

    @Test func detectPrefersKernelName() {
        let device: JSONValue = ["platform": "Windows", "modules": ["system": ["operatingSystem": ["name": "macOS"]]]]
        #expect(Platform.detect(device: device) == .macOS)
    }
}

@Suite struct DeviceSummaryTests {
    @Test func buildsFromDevicesRow() throws {
        let row: JSONValue = [
            "serialNumber": "SAMPLE1", "deviceId": "uuid-1", "name": "Studio 12", "lastSeen": "2026-09-09T10:00:00+00:00",
            "createdAt": "2026-09-01T10:00:00+00:00", "platform": "macOS",
            "modules": ["inventory": ["deviceName": "Studio 12", "asset_tag": "AT-1234", "usage": "Shared", "catalog": "Curriculum"],
                        "system": ["operatingSystem": ["name": "macOS", "version": "26.1.0"]]],
        ]
        let now = try #require(FlexibleDate.parse("2026-09-09T12:00:00+00:00"))
        let d = DeviceSummary(json: row, now: now)
        #expect(d.name == "Studio 12")
        #expect(d.inventory.assetTag == "AT-1234")
        #expect(d.platform == .macOS)
        #expect(d.status == .active)
        #expect(d.identifierLine == "AT-1234 | SAMPLE1")
        #expect(d.osVersion == "26.1.0")
    }
}

@Suite struct SearchTests {
    @Test func fuzzyRanking() {
        let a = DeviceSummary(json: ["serialNumber": "AAA111", "name": "Library Kiosk 3", "modules": ["inventory": ["assetTag": "LIB-3"]]])
        let b = DeviceSummary(json: ["serialNumber": "BBB222", "name": "Studio Mac 7", "modules": ["inventory": ["assetTag": "STU-7"]]])
        #expect(DeviceSearch.search([a, b], query: "kiosk").first?.serialNumber == "AAA111")
        #expect(DeviceSearch.search([a, b], query: "zzz").isEmpty)
        #expect(DeviceSearch.resolve("STU-7", in: [a, b])?.serialNumber == "BBB222")
    }
}

@Suite struct EventBundlingTests {
    @Test func bundlesRoutineInfoEvents() {
        let t = Date()
        let events = [
            FleetEvent(id: "1", device: "S1", kind: .info, message: "Hardware data reported", ts: t),
            FleetEvent(id: "2", device: "S1", kind: .info, message: "Network data reported", ts: t.addingTimeInterval(-30)),
            FleetEvent(id: "3", device: "S1", kind: .error, message: "Firefox has an error!", ts: t.addingTimeInterval(-40)),
        ]
        let bundled = EventBundling.bundle(events)
        #expect(bundled.count == 2)
        #expect(bundled.contains { $0.isBundle && $0.count == 2 })
        #expect(bundled.contains { $0.kind == .error && !$0.isBundle })
    }

    @Test func inlineDetails() {
        let payload: JSONValue = ["errors": "Could not process item Foo; Download failed for Bar", "warning_items": ["Baz"], "Managed Safari": "15.6.1"]
        let d = EventInlineDetails.extract(payload)
        #expect(d.errors.count == 2)
        #expect(d.warnings.first?.text == "Baz")
        #expect(d.successes == ["Managed Safari 15.6.1"])
    }

    @Test func inlineDetailsRemovals() {
        let removal: JSONValue = ["action": "remove", "removed_items": [["name": "Zoom", "version": "6.1"]]]
        let r = EventInlineDetails.extract(removal)
        #expect(r.isRemoval)
        #expect(r.successes == ["Zoom 6.1"])
        // Old Munki clients report a removal as blank flat pairs.
        let blank: JSONValue = ["Zoom": "", "Slack": ""]
        let b = EventInlineDetails.extract(blank)
        #expect(b.isRemoval)
        #expect(b.successes == ["Slack", "Zoom"])
        // One blank value among versions is a context field, not a package.
        let mixed: JSONValue = ["Zoom": "6.1", "note": ""]
        let m = EventInlineDetails.extract(mixed)
        #expect(!m.isRemoval)
        #expect(m.successes == ["Zoom 6.1"])
        let installed: JSONValue = ["installed_items": ["Firefox"]]
        #expect(EventInlineDetails.extract(installed).successes == ["Firefox"])
    }

    @Test func eventLinks() {
        #expect(EventLinks.moduleId(kind: .warning, message: "2 Munki warnings", payload: nil) == "installs")
        #expect(EventLinks.moduleId(kind: .info, message: "Hardware data reported", payload: nil) == "hardware")
        #expect(EventLinks.moduleId(kind: .info, message: "hello", payload: nil) == nil)
    }
}

@Suite struct SecurityEvaluatorTests {
    @Test func starterRuleDowngradesSharedDevices() {
        var config = SettingsDocument.defaultSecurityConfig
        config.rules = SettingsDocument.starterSecurityRules
        #expect(SecurityEvaluator.evaluate(check: "encryption", enabled: false, context: ["usage": "Shared"], config: config) == .neutral)
        #expect(SecurityEvaluator.evaluate(check: "encryption", enabled: false, context: ["usage": "Assigned"], config: config) == .danger)
        #expect(SecurityEvaluator.evaluate(check: "encryption", enabled: true, context: [:], config: config) == .ok)
        #expect(SecurityEvaluator.evaluate(check: "ssh", enabled: nil, context: [:], config: config) == .unknown)
    }
}

@Suite struct FleetStatsTests {
    @Test func osVersionGrouping() {
        let devices = ["26.1.0", "26.1.1", "15.6.0"].enumerated().map { i, v in
            DeviceSummary(json: ["serialNumber": .string("S\(i)"), "platform": "macOS", "modules": ["system": ["operatingSystem": ["name": "macOS", "version": .string(v)]]]])
        }
        let nodes = FleetStats.osVersions(devices, platform: .macOS)
        #expect(nodes.map { $0.name } == ["26.1", "15.6"])
        #expect(nodes[0].count == 2)
        #expect(nodes[0].children.map { $0.name } == ["26.1.1", "26.1.0"])
    }
}

@Suite struct InstallsTests {
    @Test func standardizesStatuses() {
        #expect(InstallStatus.standardize("install_succeeded") == .installed)
        #expect(InstallStatus.standardize("Pending Update") == .pending)
        #expect(InstallStatus.standardize("needs attention") == .warning)
        #expect(InstallStatus.standardize("FAILED") == .error)
        #expect(InstallStatus.standardize("uninstalled") == .removed)
        #expect(InstallStatus.standardize(nil) == .pending)
    }

    @Test func cimianVersionComparison() {
        #expect(InstallsInfo.compareVersions("2.0.1", "2.0") == 1)
        #expect(InstallsInfo.compareVersions("1.9", "2.0") == -1)
        #expect(InstallsInfo.compareVersions("3.1", "3.1.0") == 0)
        #expect(InstallsInfo.isCimianSessionId("2026-08-28-1158"))
        #expect(!InstallsInfo.isCimianSessionId("2026-08-28T11:58:00Z"))
    }

    @Test func munkiItemsWithErrors() {
        let modules: JSONValue = ["installs": ["munki": [
            "version": "6.6.0", "manifestName": "site_default", "endTime": "2026-09-09T08:00:00Z",
            "items": [
                ["name": "Firefox", "displayName": "Firefox", "status": "installed", "version": "130.0", "installedVersion": "130.0"],
                ["name": "Zoom", "displayName": "Zoom", "status": "install_failed", "version": "6.1", "lastError": "Install of Zoom-6.1 failed with return code 1"],
            ],
        ]]]
        let info = InstallsInfo(modules: modules)
        #expect(info.isMunki)
        #expect(info.totalPackages == 2)
        #expect(info.installed == 1)
        #expect(info.packages.first { $0.name == "Zoom" }?.status == .error)
        #expect(info.packages.first { $0.name == "Zoom" }?.errors.count == 1)
        #expect(info.config?.manifest == "site_default")
    }

    @Test func devicePageUsesTheIngestLadder() {
        let modules: JSONValue = ["installs": ["munki": ["endTime": "2026-09-09T08:00:00Z", "items": [
            ["name": "Slack", "displayName": "Slack", "status": "Not Installed", "version": "4.40"],
            ["name": "Zoom", "displayName": "Zoom", "status": "installed", "version": "6.1", "installedVersion": "6.1", "hasInstallLoop": true],
            ["name": "Chrome", "displayName": "Chrome", "status": "installed", "version": "130", "installedVersion": "130", "reportmateStatus": "error"],
            ["name": "Firefox", "displayName": "Firefox", "currentStatus": "Installed", "version": "130", "installedVersion": "130", "lastAttemptStatus": "failed"],
        ]]]]
        let info = InstallsInfo(modules: modules)
        func status(_ name: String) -> InstallStatus? { info.packages.first { $0.name == name }?.status }
        #expect(status("Slack") == .warning)
        #expect(status("Zoom") == .warning)
        #expect(status("Chrome") == .error)
        // A bare attempt status never contradicts a verdict of Installed.
        #expect(status("Firefox") == .installed)
    }

    @Test func itemPredicates() {
        #expect(InstallItems.isError(["currentStatus": "Failed"]))
        #expect(InstallItems.isWarning(["status": "Installed", "lastAttemptStatus": "warning"]))
        #expect(InstallItems.isPending(["currentStatus": "will-be-installed"]))
        #expect(InstallItems.isSuccess(["status": "install_succeeded"]))
        #expect(InstallItems.itemName(fromMessage: "Download of Excel failed: error -1005") == "Excel")
    }

    @Test func categoryLadder() {
        // The API's stored verdict wins outright.
        #expect(InstallItems.category(of: ["reportmateStatus": "installed", "currentStatus": "Failed"]) == .success)
        // A good verdict with an install loop is a warning, not a success.
        #expect(InstallItems.category(of: ["currentStatus": "Installed", "hasInstallLoop": true]) == .warning)
        // "not installed" is a warning even though it contains "installed".
        #expect(InstallItems.category(of: ["currentStatus": "Not Installed"]) == .warning)
        // Spelling variants normalise to one state.
        #expect(InstallItems.category(of: ["currentStatus": "Update Available"]) == .pending)
        #expect(InstallItems.category(of: ["currentStatus": "update_available"]) == .pending)
        // Installed with a stale lastError: the run did not report it, so it stays good.
        #expect(InstallItems.category(of: ["currentStatus": "Installed", "lastError": "old"], hasSessions: true) == nil)
        #expect(InstallItems.category(of: ["status": "pending", "lastError": "boom"], hasSessions: true) == .pending)
        #expect(InstallItems.category(of: ["status": "pending", "lastError": "boom", "lastSeenInSession": "s1"], hasSessions: true) == .error)
        #expect(InstallItems.category(of: ["status": "pending", "lastError": "boom"]) == .error)
    }
}

@Suite struct ApplicationsTests {
    @Test func mergesUsageByNameAndPath() {
        let modules: JSONValue = ["applications": [
            "installedApplications": [["name": "Safari.app", "version": "18.0", "path": "/Applications/Safari.app", "publisher": "Apple"]],
            "dailyUsageHistory": [["date": "2026-09-08", "appName": "Safari", "launches": 3, "totalSeconds": 600, "users": ["rod"]]],
            "applicationUsage": ["activeSessions": [["name": "Safari", "path": "/Applications/Safari.app", "user": "rod", "isActive": 1, "startTime": "2026-09-09T08:00:00Z", "durationSeconds": 120]]],
        ]]
        let info = ApplicationsInfo(modules: modules)
        #expect(info.hasData)
        let safari = info.applications.first
        #expect(safari?.cleanName == "Safari")
        #expect(safari?.usage?.launchCount == 3)
        #expect(safari?.usage?.totalSeconds == 600)
        #expect(safari?.isRunning == true)
        #expect(info.runningApps.count == 1)
        #expect(ApplicationsInfo.formatDuration(3720) == "1h 2m")
    }
}

@Suite struct ApplicationsReportTests {
    @Test func versionRangeComparesNumericSegmentsAndExcludesBothCutoffs() {
        let range = ApplicationsReport.VersionRange(olderThan: "11.0.40.59", newerThan: "10.2.30.89")
        #expect(range.contains("10.2.30.108"))
        #expect(!range.contains("v10.2.30.89.0"))
        #expect(!range.contains("11.0.40.59"))
        #expect(!range.contains("Unknown"))
    }

    @Test func normalizesNames() {
        #expect(AppNameNormalizer.normalize("Microsoft Visual C++ 2015 Redistributable (x64)") == "Microsoft Visual C++ Redistributable")
        #expect(AppNameNormalizer.normalize("Google Chrome 120.0.6099") == "Google Chrome")
        #expect(AppNameNormalizer.normalize("Adobe Photoshop 2024") == "Adobe Photoshop")
        #expect(AppNameNormalizer.normalize("Blender 4.1.0") == "Blender")
        #expect(AppNameNormalizer.normalize("Slack (x64)") == "Slack")
        #expect(AppNameNormalizer.normalize("Zoom Desktop") == "Zoom")
        #expect(AppNameNormalizer.normalize("Microsoft.NET.Runtime.Mono.6.0") == "Microsoft .NET Runtime")
        #expect(AppNameNormalizer.normalize("Unknown") == "")
        #expect(AppNameNormalizer.normalize("${{ app }}") == "")
    }

    @Test func excludesJunk() {
        #expect(!AppNameNormalizer.shouldInclude("KB5031356"))
        #expect(!AppNameNormalizer.shouldInclude("Microsoft.NET.Sdk.Android"))
        #expect(!AppNameNormalizer.shouldInclude("Security Update for Microsoft Office"))
        #expect(!AppNameNormalizer.shouldInclude("  "))
        #expect(AppNameNormalizer.shouldInclude("Microsoft Visual Studio"))
        #expect(AppNameNormalizer.shouldInclude("Blender"))
    }

    @Test func sortsVersionsNewestFirst() {
        #expect(ApplicationsReport.sortVersionsDescending(["1.2", "1.10", "1.9"]) == ["1.10", "1.9", "1.2"])
    }

    @Test func versionAnalysisPrefersServerBuckets() throws {
        let rows = try JSONValue.parse(Data(#"[{"serialNumber":"SAMPLE1","deviceName":"A","name":"Blender 4.1","version":"4.1"},{"serialNumber":"SAMPLE2","deviceName":"B","name":"Blender 4.1","version":"4.0"}]"#.utf8))
            .elements.map(FleetApplicationRow.init(json:))
        let folded = ApplicationsReport.versionAnalysis(server: nil, apps: rows)
        #expect(folded["Blender"]?["4.1"] == 1)
        #expect(folded["Blender"]?["4.0"] == 1)
        let server = ApplicationsReport.parseServerDistribution(try JSONValue.parse(Data(#"{"Blender 4.1":{"totalDevices":5,"versions":{"4.1":3,"4.0":2}}}"#.utf8)))
        let fromServer = ApplicationsReport.versionAnalysis(server: server, apps: rows)
        #expect(fromServer["Blender"]?["4.1"] == 3)
        #expect(ApplicationsReport.parseServerDistribution(.object(["error": .string("nope")])) == nil)
    }

    @Test func aggregatesUsageByDimension() throws {
        let devices = try JSONValue.parse(Data(#"[{"serialNumber":"SAMPLE1","usage":"Shared","catalog":"Curriculum","location":"Room 1","fleet":"Lab","totalHours":12,"launchCount":40},{"serialNumber":"SAMPLE2","usage":"Assigned","catalog":"Curriculum","location":"Unknown","totalHours":60,"launchCount":5}]"#.utf8))
            .elements.map(DeviceAggregate.init(json:))
        let hours = UsageAggregates(devices: devices, metric: .hours)
        #expect(hours.grandTotal == 72)
        #expect(hours.byCatalog.first?.value == 72)
        #expect(hours.byLocation.map(\.label) == ["Room 1"])
        #expect(hours.bins.first { $0.label == "10–50h" }?.count == 1)
        #expect(hours.bins.first { $0.label == "50–100h" }?.count == 1)
        let launches = UsageAggregates(devices: devices, metric: .launches)
        #expect(launches.byUsage.first?.label == "Shared")
        #expect(launches.deviceCount == 2)
    }

    @Test func missingDevicesRespectSelections() throws {
        let all = try JSONValue.parse(Data(#"[{"serialNumber":"SAMPLE1","name":"A","usage":"Shared","room":"Lab 101"},{"serialNumber":"SAMPLE2","name":"B","usage":"Assigned","room":"Lab 102"},{"serialNumber":"SAMPLE3","name":"C","usage":"Shared","room":"Office"}]"#.utf8))
            .elements.map(ApplicationFilterDevice.init(json:))
        let missing = ApplicationsReport.missingDevices(all: all, devicesWithApp: ["SAMPLE1"], usages: ["shared"], catalogs: [], locations: [], rooms: [])
        #expect(missing.map(\.serialNumber) == ["SAMPLE3"])
        let byRoom = ApplicationsReport.missingDevices(all: all, devicesWithApp: [], usages: [], catalogs: [], locations: [], rooms: ["lab"])
        #expect(byRoom.map(\.serialNumber) == ["SAMPLE1", "SAMPLE2"])
    }

    @Test func formatsDurations() {
        #expect(ApplicationsReport.duration(seconds: 0) == "0m")
        #expect(ApplicationsReport.duration(seconds: 2700) == "45m")
        #expect(ApplicationsReport.duration(seconds: 7200) == "2h")
        #expect(ApplicationsReport.duration(seconds: 7500) == "2h 5m")
    }
}

@Suite struct LastRunSummaryTests {
    @Test func readsCountsAndFailedItems() throws {
        let payload = try JSONValue.parse(Data(#"{"run_type":"auto","success_count":2,"error_count":1,"failed_items":["Blender"],"full_installs_data":{"cimian":{"items":[{"itemName":"Blender","installedVersion":"4.1","currentStatus":"Error"},{"itemName":"Zoom","installedVersion":"6.0","currentStatus":"Installed"}]}}}"#.utf8))
        let s = try #require(LastRunSummary.parse(payload))
        #expect(s.runType == "auto")
        #expect(s.successCount == 2)
        #expect(s.items.map(\.name) == ["Blender"])
        #expect(s.items.first?.status == "Error")
        #expect(s.hasIssues)
        #expect(s.title == "Packages with Issues")
    }

    @Test func fallsBackToNonStableItemsAndText() throws {
        let unstable = try JSONValue.parse(Data(#"{"module_status":"ok","full_installs_data":{"munki":{"items":[{"name":"Slack","version":"4.3","status":"pending"},{"name":"Zoom","status":"installed"}]}}}"#.utf8))
        #expect(LastRunSummary.parse(unstable)?.items.map(\.name) == ["Slack"])
        let text = try JSONValue.parse(Data(#"{"module_status":"ok","full_installs_data":{"items":[{"name":"Zoom","status":"installed"}]},"warnings":"WARNING: Download of Excel failed for Excel; WARNING: Package com.foo.BarBaz references are: [\"BarBaz\", \"Bar Baz Long\"]"}"#.utf8))
        let items = try #require(LastRunSummary.parse(text)?.items)
        #expect(items.map(\.name).contains("Excel"))
        #expect(items.map(\.name).contains("BarBaz"))
        #expect(LastRunSummary.parse(.object(["kind": .string("info")])) == nil)
    }
}

@Suite struct InstallsReportTests {
    @Test func classifiesRecordStatuses() {
        #expect(InstallStatusClass.classify("Install Failed") == .error)
        #expect(InstallStatusClass.classify("will-be-installed") == .pending)
        #expect(InstallStatusClass.classify("Installed") == .installed)
        #expect(InstallStatusClass.bucket(recordStatus: "warning") == .warning)
        #expect(InstallStatusClass.removed.matches(recordStatus: "removal-requested"))
        #expect(!InstallStatusClass.installed.matches(recordStatus: "pending"))
    }

    @Test func buildsRecordsFromBulkRows() throws {
        let rows = try JSONValue.parse(Data(#"[{"id":"1","deviceId":"d1","deviceName":"Lab-01","serialNumber":"SAMPLE1","itemName":"Blender","currentStatus":"Installed","installedVersion":"4.1","usage":"Shared","catalog":"Curriculum","location":"Lab 101","platform":"Windows NT","source":"cimian"},{"id":"2","deviceId":"d1","deviceName":"Lab-01","serialNumber":"SAMPLE1","itemName":"managed_apps","currentStatus":"Installed","source":"cimian"},{"id":"3","deviceId":"d2","deviceName":"Studio","serialNumber":"SAMPLE2","itemName":"Blender","currentStatus":"pending","latestVersion":"4.2","usage":"Assigned","platform":"Darwin","source":"munki"}]"#.utf8))
            .elements.map(InstallRecord.init(json:))
        let all = InstallsReport.records(from: rows, selectedInstalls: ["blender"], usages: [], catalogs: [], rooms: [], fleets: [], areas: [], manifests: ["SAMPLE1": "lab-manifest"])
        #expect(all.count == 2)
        #expect(all.first?.manifest == "lab-manifest")
        #expect(all.first?.platform == "Windows")
        #expect(all.last?.platform == "Macintosh")
        #expect(all.last?.version == "4.2")
        let shared = InstallsReport.records(from: rows, selectedInstalls: [], usages: ["shared"], catalogs: [], rooms: [], fleets: [], areas: [], manifests: [:])
        #expect(shared.map(\.serialNumber) == ["SAMPLE1"])
    }

    @Test func configRowCountsFromItems() throws {
        let device = InstallsDevice(json: try JSONValue.parse(Data(#"{"serialNumber":"SAMPLE1","lastSeen":"2026-09-09T10:00:00Z","modules":{"inventory":{"deviceName":"Lab-01","usage":"Shared"},"installs":{"cimian":{"version":"25.9.1","config":{"ClientIdentifier":"lab","SoftwareRepoURL":"https://repo.example"},"items":[{"itemName":"A","currentStatus":"Installed"},{"itemName":"B","currentStatus":"Install Failed","lastError":"boom"},{"itemName":"C","currentStatus":"will-be-installed"}]}}}}"#.utf8)))
        let row = try #require(ConfigReportRow(device: device))
        #expect(row.configType == "Cimian")
        #expect(row.installedCount == 1 && row.errorCount == 1 && row.pendingCount == 1)
        #expect(row.clientIdentifier == "lab")
        #expect(device.platform == .windows)
        let cats = InstallsReport.categorize([device])
        #expect(cats.errors.count == 1 && cats.pending.count == 1)
        #expect(InstallsReport.itemCounts([device], .error).first?.name == "B")
        #expect(InstallsReport.aggregateMessages([device], errors: true).first?.message == "boom")
    }
}

@Suite struct LocalReportStoreTests {
    @Test func mergesNewestModulesAcrossRuns() throws {
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent("rm-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: cache) }
        func write(_ run: String, _ json: String) throws {
            let dir = cache.appendingPathComponent(run)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(json.utf8).write(to: dir.appendingPathComponent("event.json"))
        }
        try write("2026-09-01-010000", #"{"metadata":{"serialNumber":"SAMPLE1","deviceId":"D1","platform":"macOS","clientVersion":"1.0","collectedAt":"2026-09-01T01:00:00Z"},"hardware":{"model":"Old"},"system":{"operatingSystem":{"name":"macOS","version":"15.0"}},"events":[{"eventType":"success","message":"first run","timestamp":"2026-09-01T01:00:00Z"}]}"#)
        try write("2026-09-02-020000", #"{"metadata":{"serialNumber":"SAMPLE1","deviceId":"D1","platform":"macOS","clientVersion":"1.1","collectedAt":"2026-09-02T02:00:00Z"},"hardware":{"model":"New"},"events":[{"eventType":"warning","message":"second run","timestamp":"2026-09-02T02:00:00Z","details":{"x":1}}]}"#)
        #expect(LocalReportStore.isAvailable(at: cache))
        let report = try #require(try LocalReportStore.load(from: cache))
        #expect(report.runCount == 2)
        #expect(report.device.serialNumber == "SAMPLE1")
        #expect(report.device[.hardware]["model"].string == "New")
        #expect(report.device[.system]["operatingSystem"]["version"].string == "15.0")
        #expect(report.device.clientVersion == "1.1")
        #expect(report.events.count == 2)
        #expect(report.events.first?.kind == .warning)
        #expect(report.events.first?.payload?["x"].int == 1)
        #expect(!LocalReportStore.isAvailable(at: cache.appendingPathComponent("missing")))
    }
}

@Suite struct DeepLinkTests {
    @Test func parsesAppLinks() throws {
        let device = try #require(DeepLink(url: URL(string: "reportmate://device/SAMPLE1?filter=errors#installs")!))
        #expect(device.target == .device(serial: "SAMPLE1", tab: "installs"))
        #expect(device.query["filter"] == "errors")
        #expect(device.url.absoluteString == "reportmate://device/SAMPLE1?tab=installs&filter=errors")
        let usage = try #require(DeepLink(url: URL(string: "reportmate://applications/usage/Adobe%20Photoshop?days=90")!))
        #expect(usage.target == .applicationUsage(app: "Adobe Photoshop"))
        #expect(usage.query["days"] == "90")
        #expect(DeepLink(url: URL(string: "reportmate://events/failures")!)?.target == .eventsFailures)
        #expect(DeepLink(url: URL(string: "reportmate://system?osVersion=15.4")!)?.target == .report("system"))
        #expect(DeepLink(url: URL(string: "reportmate://this-mac")!)?.target == .thisMac)
        #expect(DeepLink(url: URL(string: "reportmate://")!)?.target == .dashboard)
        #expect(DeepLink(url: URL(string: "reportmate://nonsense")!) == nil)
        #expect(DeepLink(url: URL(string: "reportmate://profiles")!)?.target == .report("management"))
        #expect(DeepLink(url: URL(string: "reportmate://inventory")!)?.target == .devices)
        #expect(DeepLink(url: URL(string: "https://host.example.org/open/device/SAMPLE1?filter=errors#installs")!)?.target == .device(serial: "SAMPLE1", tab: "installs"))
        #expect(DeepLink(url: URL(string: "reportmate://devices?status=active&usage=&catalog=")!)?.query == ["status": "active"])
        #expect(DeepLink(url: URL(string: "mailto:someone@example.org")!) == nil)
        #expect(DeepLink(target: .device(serial: "SAMPLE1", tab: "installs")).webURL(base: URL(string: "https://host.example.org/")!)?.absoluteString == "https://host.example.org/device/SAMPLE1#installs")
        #expect(DeepLink(target: .device(serial: "SAMPLE1", tab: "installs")).handoffURL(webBase: URL(string: "https://host.example.org")!)?.absoluteString == "https://host.example.org/open/device/SAMPLE1#installs")
        #expect(DeepLink(url: URL(string: "reportmate://this-device")!)?.target == .thisMac)
        #expect(DeepLink(url: URL(string: "reportmate://device/SAMPLE1?tab=security#installs")!)?.target == .device(serial: "SAMPLE1", tab: "security"))
    }

    @Test func acceptsWebURLsAndRoundTrips() throws {
        let fromWeb = try #require(DeepLink(url: URL(string: "https://reportmate.example.com/device/SAMPLE1?filter=last_run#installs")!))
        #expect(fromWeb.target == .device(serial: "SAMPLE1", tab: "installs"))
        let swapped = try #require(DeepLink(url: URL(string: "reportmate://reportmate.example.com/installs?filter=warnings&view=messages")!))
        #expect(swapped.target == .report("installs"))
        #expect(swapped.query["view"] == "messages")
        let web = try #require(fromWeb.webURL(base: URL(string: "https://reportmate.example.com")!))
        #expect(web.absoluteString == "https://reportmate.example.com/device/SAMPLE1?filter=last_run#installs")
        let apps = DeepLink(target: .report("applications"), query: ["type": "usage", "apps": "Blender,Zoom", "period": "30"])
        #expect(DeepLink(url: apps.url)?.query["apps"] == "Blender,Zoom")
    }
}

@Suite struct ManagementLogsTests {
    @Test func ordersRootsAndNamesProducts() {
        let modules: JSONValue = ["management": ["logs": ["platform": "macOS", "roots": [
            ["tool": "installs", "name": "Managed Installs", "path": "/Library/Managed Installs/logs"],
            ["tool": "installer", "name": "Installer", "path": "/var/log"],
            ["tool": "mdm", "name": "Intune", "path": "/Library/Logs/Microsoft"],
            ["tool": "notifications", "name": "Managed Notifications", "path": "/Library/Managed Notifications/logs", "version": "2.5.0"],
        ]]]]
        let info = LogsInfo(modules: modules)!
        #expect(info.roots.map(\.tool) == ["mdm", "installs", "notifications", "installer"])
        #expect(info.roots[0].productName(platform: "macOS") == "Intune")
        #expect(info.roots[1].productName(platform: "Windows") == "Cimian")
        #expect(info.roots[2].productName(platform: "macOS") == "swiftDialog")
        #expect(info.roots[2].productName(platform: "Windows") == "csharpDialog")
        #expect(info.roots[2].version == "2.5.0")
        let encryption = LogsInfo.Root(json: ["tool": "encryption", "name": "Managed Encryption"])!
        #expect(encryption.productName(platform: "Windows") == "Crypt")
    }

    @Test func parsesStructuredLines() {
        let convention = LogsInfo.parseStructured(index: 0, line: "[2026-09-02 14:27:03] ERROR  Download failed: CRITICAL path")
        #expect(convention.level == "ERROR")
        #expect(convention.timestamp == "2026-09-02T14:27:03")
        #expect(convention.message == "Download failed: CRITICAL path")
        // An INFO line that mentions CRITICAL stays INFO.
        #expect(LogsInfo.lineTone("[2026-09-02 14:27:03] INFO   CRITICAL word") == .plain)

        let bracket = LogsInfo.parseStructured(index: 1, line: "[2026-09-01 03:02:27.255] [Debug] Checking enrolment")
        #expect(bracket.level == "DEBUG")
        #expect(bracket.message == "Checking enrolment")

        let cm = LogsInfo.parseStructured(index: 2, line: #"<![LOG[Policy applied]LOG]!><time="14:52:59.1234567" date="8-25-2026" component="IntuneManagementExtension" context="" type="2" thread="12" file="">"#)
        #expect(cm.level == "WARN")
        #expect(cm.eventType == "IntuneManagementExtension")
        #expect(cm.timestamp == "2026-08-25T14:52:59.1234567")

        let daemon = LogsInfo.parseStructured(index: 3, line: "2026-09-02 14:27:03:123 | IntuneMDM-Daemon | E | 0x1 | Flighting | [Flighting] Fetch failed")
        #expect(daemon.level == "ERROR")
        #expect(daemon.eventType == "Flighting")
        let lifted = daemon.liftingTag()
        #expect(lifted.tag == "Flighting")
        #expect(lifted.message == "Fetch failed")

        let munki = LogsInfo.parseStructured(index: 4, line: "Sep 02 2026 14:27:03 -0700 WARNING: Could not process item")
        #expect(munki.timestamp == "2026-09-02T14:27:03")
        #expect(munki.level == "WARN")

        let syslog = LogsInfo.parseStructured(index: 5, line: "2026-09-02 14:27:03-07 host installd[123]: Installed package")
        #expect(syslog.eventType == "installd")
        #expect(syslog.message == "Installed package")

        #expect(LogsInfo.parseStructured(index: 6, line: "plain text").parsed == nil)
    }

    @Test func stitchesCmTraceAndFiltersLevels() {
        let lines = ["<![LOG[first line", "second line]LOG]!><time=\"1\" date=\"2\" component=\"c\" context=\"\" type=\"1\" thread=\"1\" file=\"\">", "other"]
        let stitched = LogsInfo.stitchCmTrace(lines)
        #expect(stitched.count == 2)
        #expect(stitched[0].contains("\n"))

        var filter = LogsInfo.LevelFilter()
        #expect(filter.passes(.plain))
        #expect(!filter.passes(.debug))
        filter.errors = true
        #expect(filter.passes(.error))
        #expect(!filter.passes(.plain))
        filter.errors = false
        filter.debug = true
        #expect(filter.passes(.debug) && filter.passes(.plain))

        #expect(LogsInfo.tagTone("SUCCESS") == .success)
        #expect(LogsInfo.tagTone("Retrying") == .retry)
        #expect(LogsInfo.tagTone("FAILED") == .failure)
        #expect(LogsInfo.tagTone("PROGRESS") == .neutral)

        let classified = LogsInfo.classify(lines: ["[2026-09-02 14:27:03] WARN  one", "{\"level\":\"error\",\"message\":\"boom\"}", "noise"], file: "run.log")
        #expect(LogsInfo.levelCounts(classified).warning == 1)
    }

    @Test func fallsBackToInstalledVersion() {
        let installs: JSONValue = ["munki": ["items": [["name": "munkitools", "installedVersion": "6.6.5"]]], "cimian": ["items": [["itemName": "CimianTools", "currentStatus": "Installed", "latestVersion": "2026.9.1"]]]]
        #expect(LogsInfo.installedVersion(for: "installs", platform: "macOS", installs: installs) == "6.6.5")
        #expect(LogsInfo.installedVersion(for: "installs", platform: "Windows", installs: installs) == "2026.9.1")
        #expect(LogsInfo.installedVersion(for: "mdm", platform: "macOS", installs: installs) == nil)
    }
}

@Suite struct ReportRowShapeTests {
    @Test func identityReadsTheRawApiShape() {
        let raw: JSONValue = [
            "platform": "macOS",
            "summary": ["totalUsers": 4, "adminUsers": 2, "currentlyLoggedIn": 1],
            "directoryServices": ["activeDirectory": ["bound": false], "azureAd": ["joined": false]],
            "platformSSOUsers": ["deviceRegistered": true, "registeredUserCount": 1],
            "secureTokenUsers": ["tokenGrantedCount": 3, "tokenMissingCount": 1],
            "users": [["username": "one"], ["username": "two"]],
            "adminUsernames": ["one"],
            "loggedInUsernames": ["two"],
        ]
        let row = IdentityReportRow(json: raw)
        #expect(row.totalUsers == 4)
        #expect(row.currentlyLoggedIn == 1)
        #expect(row.secureTokenUsers == 3 && row.secureTokenMissing == 1)
        #expect(row.enrollmentType == "Cloud Joined")
        #expect(row.authMethod == "Platform SSO")
        #expect(row.authLabel == "Modern")
        #expect(row.usernames == ["one", "two"])

        let domain: JSONValue = ["directoryServices": ["activeDirectory": ["bound": true, "domain": "corp.example"]], "domainTrust": ["trustStatus": "Healthy"], "windowsHello": ["statusDisplay": "Disabled (policy)"]]
        let d = IdentityReportRow(json: domain)
        #expect(d.enrollmentType == "Domain Joined")
        #expect(d.trustLabel == "Trusted")
        #expect(d.authLabel == "Legacy")

        // The web route's flat shape still wins when present.
        let flat: JSONValue = ["totalUsers": 9, "enrollmentType": "Unjoined", "authMethod": "Hello for Business"]
        let f = IdentityReportRow(json: flat)
        #expect(f.totalUsers == 9 && f.enrollmentType == "Unjoined" && f.authMethod == "Hello for Business")
    }

    @Test func platformFromTopLevelOperatingSystem() {
        #expect(Platform.detect(device: ["operatingSystem": "macOS 26 Tahoe", "osVersion": "26.4"]) == .macOS)
        #expect(Platform.detect(device: ["operatingSystem": "Windows 11 25H2"]) == .windows)
        #expect(Platform.detect(device: ["serialNumber": "SAMPLE1"]) == .unknown)
    }
}

@Suite struct SecurityScopeTests {
    @Test func macWithoutAntivirusIsNotDisabled() {
        let mac = SecurityReportRow(json: ["antivirusEnabled": false, "sipEnabled": true], platform: .macOS)
        #expect(mac.protectionLabel == "Not Reported")
        #expect(!mac.reportsProtection)
        let win = SecurityReportRow(json: ["antivirusEnabled": false, "antivirusName": "Defender"], platform: .windows)
        #expect(win.protectionLabel == "Disabled")
        #expect(win.reportsProtection)
        let macDefender = SecurityReportRow(json: ["antivirusEnabled": true, "antivirusUpToDate": true, "antivirusName": "Defender"], platform: .macOS)
        #expect(macDefender.protectionLabel == "Current")
    }
}

@Suite struct HardwareStorageTests {
    @Test func readsFreeSpaceAsTheRunnersWriteIt() throws {
        let json = try JSONValue.parse(Data("""
        {"serialNumber":"SAMPLE1","storage":[{"name":"Macintosh HD","capacity":1000000000000,"freeSpace":50000000000,"isInternal":true}]}
        """.utf8))
        let row = HardwareReportRow(json: json)
        #expect(row.storageTotalBytes == 1_000_000_000_000)
        #expect(row.storageFreeBytes == 50_000_000_000)
        #expect(row.storageText.free == "47 GB")
    }

    @Test func stillReadsOlderFreeKeys() throws {
        let json = try JSONValue.parse(Data("""
        {"serialNumber":"SAMPLE2","storage":[{"size":500000000000,"free":100000000000}]}
        """.utf8))
        let row = HardwareReportRow(json: json)
        #expect(row.storageFreeBytes == 100_000_000_000)
    }
}

@Suite struct SystemUptimeTests {
    @Test func readsUptimeStringWhenUptimeIsNull() throws {
        let json = try JSONValue.parse(Data(#"{"serialNumber":"SAMPLE1","uptime":null,"uptimeString":"3d 4h, 12m"}"#.utf8))
        let row = SystemReportRow(json: json)
        #expect(row.uptime == 274320, "got \(String(describing: row.uptime)) from \(String(describing: json["uptimeString"].string))")
        #expect(SystemReportRow.seconds(fromUptimeString: "45m") == 2700)
        #expect(SystemReportRow.seconds(fromUptimeString: "2h") == 7200)
        #expect(SystemReportRow.seconds(fromUptimeString: "Unknown") == nil)
    }

    @Test func prefersNumericUptime() throws {
        let json = try JSONValue.parse(Data(#"{"serialNumber":"SAMPLE2","uptime":600,"uptimeString":"3d"}"#.utf8))
        #expect(SystemReportRow(json: json).uptime == 600)
    }
}

@Suite struct InternalDriveTests {
    @Test func externalDrivesDoNotCountAsHeadroom() throws {
        let json = try JSONValue.parse(Data(#"{"serialNumber":"SAMPLE3","storage":[{"capacity":500,"freeSpace":50,"isInternal":true},{"capacity":4000,"freeSpace":3900,"isInternal":false}]}"#.utf8))
        let row = HardwareReportRow(json: json)
        #expect(row.storageTotalBytes == 500)
        #expect(row.storageFreeBytes == 50)
    }

    @Test func nullIsInternalCountsAsInternal() throws {
        let json = try JSONValue.parse(Data(#"{"serialNumber":"SAMPLE4","storage":[{"capacity":1000,"freeSpace":100,"isInternal":null}]}"#.utf8))
        let row = HardwareReportRow(json: json)
        #expect(row.storageTotalBytes == 1000)
        #expect(row.storageFreeBytes == 100)
    }
}

/// Serves scripted responses so the request layer can be exercised without a network.
final class ScriptedURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var statuses: [Int] = []
    nonisolated(unsafe) static var requests: [String] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let status = Self.statuses.isEmpty ? 200 : Self.statuses.removeFirst()
        Self.requests.append("\(request.httpMethod ?? "") \(status)")
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("{\"ok\":true}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite(.serialized) struct GetRetryTests {
    private func api() -> ReportMateAPI {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [ScriptedURLProtocol.self]
        return ReportMateAPI(configuration: AppConfiguration(baseURL: "https://example.invalid", authMethod: .passphrase, passphrase: "SAMPLE"), session: URLSession(configuration: cfg))
    }

    @Test func retriesAGetOnceAfter503() async throws {
        ScriptedURLProtocol.statuses = [503, 200]
        ScriptedURLProtocol.requests = []
        let json = try await api().getJSON("/health")
        #expect(json["ok"].bool == true)
        #expect(ScriptedURLProtocol.requests == ["GET 503", "GET 200"])
    }

    @Test func givesUpAfterTheSecond503() async throws {
        ScriptedURLProtocol.statuses = [503, 503]
        ScriptedURLProtocol.requests = []
        await #expect(throws: APIError.self) { _ = try await api().getJSON("/health") }
        #expect(ScriptedURLProtocol.requests.count == 2)
    }

    @Test func neverRetriesAWrite() async throws {
        ScriptedURLProtocol.statuses = [503]
        ScriptedURLProtocol.requests = []
        await #expect(throws: APIError.self) { try await api().deleteDevice("SAMPLE1") }
        #expect(ScriptedURLProtocol.requests.count == 1, "requests: \(ScriptedURLProtocol.requests)")
    }
}

@Suite struct IdentityClassificationTests {
    @Test func noDirectoryDataIsStandardLikeTheWeb() throws {
        let json = try JSONValue.parse(Data(#"{"serialNumber":"SAMPLE1","platform":"macOS","summary":{"totalUsers":2}}"#.utf8))
        #expect(IdentityReportRow(json: json).enrollmentType == "Standard")
    }

    @Test func entraJoinIsCloudJoined() throws {
        let json = try JSONValue.parse(Data(#"{"serialNumber":"SAMPLE2","directoryServices":{"azureAd":{"joined":true}}}"#.utf8))
        #expect(IdentityReportRow(json: json).enrollmentType == "Cloud Joined")
    }
}

@Suite struct SharedConnectionTests {
    @Test func documentCarriesNoSecrets() {
        let config = AppConfiguration(baseURL: "https://api.example.org/", authMethod: .apiKey, apiKey: "rm_SAMPLE_secret", passphrase: "", oidcAudience: "api://00000000-0000-0000-0000-000000000000", webBaseURL: "https://fleet.example.org")
        let doc = config.sharedConnectionDocument
        #expect(doc["apiUrl"] == config.normalizedBaseURL)
        #expect(doc["authMethod"] == "apiKey")
        #expect(doc["oidcAudience"] == "api://00000000-0000-0000-0000-000000000000")
        #expect(doc.values.allSatisfy { !$0.contains("rm_SAMPLE_secret") })
    }

    @Test func exportWritesJSONWhereTheCLIReadsIt() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("reportmate-test-\(UUID().uuidString)")
        let url = dir.appendingPathComponent("ReportMate/connection.json")
        let config = AppConfiguration(baseURL: "https://api.example.org", authMethod: .entraBearer, oidcAudience: "api://sample")
        config.exportConnection(to: url)
        let data = try Data(contentsOf: url)
        let parsed = try JSONSerialization.jsonObject(with: data) as? [String: String]
        #expect(parsed?["authMethod"] == "entraBearer")
        #expect(parsed?["apiUrl"] == "https://api.example.org")
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite struct AuthDiscoveryTests {
    @Test func readsTheAudienceOnlyWhenOIDCIsOn() throws {
        let on = AuthConfig(json: try JSONValue.parse(Data(#"{"oidc":{"enabled":true,"audience":"api://sample","issuers":["https://login.example.test/t/v2.0"]}}"#.utf8)))
        #expect(on.oidcEnabled && on.audience == "api://sample" && on.issuers.count == 1)
        let off = AuthConfig(json: try JSONValue.parse(Data(#"{"oidc":{"enabled":false}}"#.utf8)))
        #expect(!off.oidcEnabled && off.audience == nil)
    }

    @Test func onlyInheritedPassphraseConfigsAreUpgraded() async {
        let offline: @Sendable (String) async throws -> AuthConfig = { _ in
            Issue.record("discovery should not run")
            return AuthConfig(oidcEnabled: false, audience: nil, issuers: [])
        }
        var typed = AppConfiguration(baseURL: "https://api.example.invalid", authMethod: .passphrase, passphrase: "SAMPLE")
        typed.credentialSource = .environment
        #expect(await typed.resolvingEntra(discover: offline) == typed)
        let keyed = AppConfiguration(baseURL: "https://api.example.invalid", authMethod: .apiKey, apiKey: "rm_SAMPLE")
        #expect(await keyed.resolvingEntra(discover: offline) == keyed)
    }

    @Test func entraWithoutAudienceTakesTheAdvertisedOne() async {
        var config = AppConfiguration(baseURL: "https://api.example.invalid", authMethod: .entraBearer)
        config.inheritedFromRunner = true
        #expect(config.needsEntraResolution && !config.isConfigured)
        let resolved = await config.resolvingEntra { _ in AuthConfig(oidcEnabled: true, audience: "api://sample", issuers: []) }
        #expect(resolved.oidcAudience == "api://sample" && resolved.isConfigured && !resolved.needsEntraResolution)
    }

    @Test func typedURLDoesNotAdoptAnAudienceSilently() async {
        let config = AppConfiguration(baseURL: "https://api.example.invalid", authMethod: .entraBearer)
        let resolved = await config.resolvingEntra { _ in
            Issue.record("discovery should not run for a typed URL")
            return AuthConfig(oidcEnabled: true, audience: "api://sample", issuers: [])
        }
        #expect(resolved == config)
    }

    @Test func advertisedFirstPartyAudiencesAreRefused() async {
        var config = AppConfiguration(baseURL: "https://api.example.invalid", authMethod: .entraBearer)
        config.inheritedFromRunner = true
        for audience in ["https://graph.microsoft.com", "https://management.azure.com/", "https://vault.azure.net", "00000003-0000-0000-c000-000000000000", "26c197e0-3c53-4c52-b104-2f84b1669105"] {
            let resolved = await config.resolvingEntra { _ in AuthConfig(oidcEnabled: true, audience: audience, issuers: []) }
            #expect(resolved == config)
        }
        #expect(AppConfiguration.isAcceptableAudience("api://SAMPLE"))
    }

    @Test func discoveryNeedsHTTPS() async {
        var config = AppConfiguration(baseURL: "http://api.example.invalid", authMethod: .entraBearer)
        config.inheritedFromRunner = true
        let resolved = await config.resolvingEntra { _ in
            Issue.record("discovery should not run over http")
            return AuthConfig(oidcEnabled: true, audience: "api://sample", issuers: [])
        }
        #expect(resolved == config)
        #expect(AppConfiguration.isTrustedDiscoveryURL("http://localhost:8000"))
    }
}

@Suite struct ConfigurationSourceTests {
    private func defaults() -> UserDefaults {
        let name = "reportmate-test-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    private var runnerWithPassphrase: AppConfiguration {
        var runner = AppConfiguration(baseURL: "https://api.example.org", authMethod: .passphrase, passphrase: "SAMPLE")
        runner.credentialSource = .runner
        return runner
    }

    @Test func defaultsToEntraWithNothingStored() {
        let config = AppConfiguration.load(defaults: defaults(), managed: [:], runner: AppConfiguration(baseURL: "https://api.example.org"), environment: [:])
        #expect(config.authMethod == .entraBearer && config.inheritedFromRunner && config.needsEntraResolution)
    }

    @Test func runnerPassphraseWaitsForEntraResolution() {
        let config = AppConfiguration.load(defaults: defaults(), managed: [:], runner: runnerWithPassphrase, environment: [:])
        #expect(config.authMethod == .passphrase && config.credentialSource == .runner && config.needsEntraResolution)
    }

    @Test func savedEntraChoiceIgnoresTheRunnerPassphrase() {
        let d = defaults()
        var saved = AppConfiguration(baseURL: "https://api.example.org", authMethod: .entraBearer, oidcAudience: "api://sample")
        saved.inheritedFromRunner = true
        saved.save(defaults: d)
        let config = AppConfiguration.load(defaults: d, managed: [:], runner: runnerWithPassphrase, environment: [:])
        #expect(config.authMethod == .entraBearer && config.passphrase.isEmpty && config.isConfigured && !config.needsEntraResolution)
        #expect(d.string(forKey: AppConfiguration.baseURLDefaultsKey) == nil, "an inherited URL is not saved")
    }

    @Test func secretsComeOnlyFromEnvironmentOrProfile() {
        let d = defaults()
        let typed = AppConfiguration(baseURL: "https://api.example.org", authMethod: .apiKey, apiKey: "rm_SAMPLE_secret", passphrase: "SAMPLE_pass")
        typed.save(defaults: d)
        let stored = d.dictionaryRepresentation().values.compactMap { $0 as? String }
        #expect(!stored.contains("rm_SAMPLE_secret") && !stored.contains("SAMPLE_pass"))
        let fromProfile = AppConfiguration.load(defaults: d, managed: ["ApiKey": "rm_SAMPLE_profile"], runner: nil, environment: [:])
        #expect(fromProfile.apiKey == "rm_SAMPLE_profile" && fromProfile.credentialSource == .managedProfile && fromProfile.isConfigured)
        let fromEnv = AppConfiguration.load(defaults: d, managed: [:], runner: nil, environment: ["REPORTMATE_API_KEY": "rm_SAMPLE_env"])
        #expect(fromEnv.apiKey == "rm_SAMPLE_env" && fromEnv.credentialSource == .environment)
        let none = AppConfiguration.load(defaults: d, managed: [:], runner: nil, environment: [:])
        #expect(none.apiKey.isEmpty && !none.isConfigured)
    }
}

@Suite struct ActionableCertificateTests {
    /// A fixed clock: 2026-06-01T00:00:00Z.
    static let now = Date(timeIntervalSince1970: 1_780_272_000)
    static let day: Double = 86_400

    static func cert(_ fields: [String: JSONValue]) -> SecurityInfo.Certificate {
        var base: [String: JSONValue] = ["commonName": "SAMPLE-CERT", "issuer": "CN=SAMPLE-CA", "status": "Valid", "isExpired": false]
        for (k, v) in fields { base[k] = v }
        return SecurityInfo.Certificate(json: .object(base))
    }

    @Test func classDefaultsToActionable() {
        #expect(CertificateClass(.null) == .actionable)
        #expect(CertificateClass("system-managed") == .systemManaged)
        #expect(CertificateClass("Trust-Store") == .trustStore)
        #expect(CertificateClass("something-new") == .actionable)
        #expect(Self.cert([:]).certClass == .actionable)
        #expect(Self.cert(["class": "system-managed"]).certClass == .systemManaged)
    }

    @Test func statusIsLiveFromNotAfter() {
        // Stored as Valid at collection time, but notAfter has since passed.
        let lapsed = Self.cert(["notAfterEpoch": .number(Self.now.timeIntervalSince1970 - 2 * Self.day), "status": "Valid", "daysUntilExpiry": 40])
        #expect(lapsed.storedStatus == .valid)
        #expect(lapsed.status(at: Self.now) == .expired)
        #expect(lapsed.daysUntilExpiry(at: Self.now) == -2)

        let soon = Self.cert(["notAfter": "2026-06-11T00:00:00Z", "status": "Valid"])
        #expect(soon.status(at: Self.now) == .expiringSoon)
        #expect(soon.daysUntilExpiry(at: Self.now) == 10)

        let later = Self.cert(["notAfterEpoch": .number(Self.now.timeIntervalSince1970 + 90 * Self.day), "status": "ExpiringSoon"])
        #expect(later.status(at: Self.now) == .valid)

        // No date at all: the stored status is all there is.
        let undated = Self.cert(["status": "Expired", "daysUntilExpiry": -5])
        #expect(undated.status(at: Self.now) == .expired)
        #expect(undated.daysUntilExpiry(at: Self.now) == -5)
    }

    @Test func readableNamesWinOverRawOnes() {
        let stamped = Self.cert(["commonName": "00000000-0000-0000-0000-000000000000", "displayName": "SAMPLE Device Identity", "issuerName": "SAMPLE Issuing CA"])
        #expect(stamped.displayName == "SAMPLE Device Identity")
        #expect(stamped.displayIssuer == "SAMPLE Issuing CA")
        #expect(stamped.matches("issuing"))
        let plain = Self.cert([:])
        #expect(plain.displayName == "SAMPLE-CERT")
        #expect(plain.displayIssuer == "CN=SAMPLE-CA")
    }

    @Test func visibleCertificatesHideSystemManagedByDefault() {
        let certs = [Self.cert(["thumbprint": "AA"]), Self.cert(["thumbprint": "BB", "class": "system-managed"]),
                     Self.cert(["thumbprint": "CC", "class": "trust-store"]), Self.cert(["thumbprint": "DD", "class": "actionable"])]
        #expect(SecurityInfo.visibleCertificates(certs, showSystemManaged: false).map(\.thumbprint) == ["AA", "DD"])
        #expect(SecurityInfo.visibleCertificates(certs, showSystemManaged: true).count == 4)
    }

    @Test func searchQueryAsksForEveryClassOnlyWhenShown() {
        let actionable = CertificateSearchGroup.query(search: " SAMPLE ", status: "expiring", showSystemManaged: false)
        #expect(actionable["class"] == "actionable")
        #expect(actionable["search"] == "SAMPLE")
        #expect(actionable["status"] == "expiring")
        let all = CertificateSearchGroup.query(search: "", status: "all", showSystemManaged: true)
        #expect(all["class"] == "all")
        #expect(all["search"] == .some(nil))
        #expect(all["status"] == .some(nil))
    }

    @Test func searchGroupsUseDisplayNameIssuerNameAndClass() throws {
        let rows = try JSONValue.parse(Data("""
        [{"serialNumber":"SAMPLE1","deviceName":"SAMPLE-MAC-1","commonName":"0f0f","displayName":"SAMPLE Peer Access","issuer":"CN=raw","issuerName":"SAMPLE Access CA","class":"system-managed","isExpired":true,"isExpiringSoon":false},
         {"serialNumber":"SAMPLE2","deviceName":"SAMPLE-PC-2","commonName":"0f0f","displayName":"SAMPLE Peer Access","class":"system-managed","isExpired":false,"isExpiringSoon":true},
         {"serialNumber":"SAMPLE3","deviceName":"SAMPLE-PC-3","commonName":"SAMPLE Wi-Fi","issuer":"CN=SAMPLE-CA","isExpired":false,"isExpiringSoon":false}]
        """.utf8))
        let groups = CertificateSearchGroup.group(rows.elements)
        #expect(groups.count == 2)
        let peer = try #require(groups.first { $0.commonName == "SAMPLE Peer Access" })
        #expect(peer.issuer == "SAMPLE Access CA")
        #expect(peer.certClass == .systemManaged)
        #expect(peer.devices.count == 2)
        #expect(peer.expiredCount == 1 && peer.expiringCount == 1)
        let wifi = try #require(groups.first { $0.commonName == "SAMPLE Wi-Fi" })
        #expect(wifi.certClass == .actionable)
        #expect(wifi.issuer == "CN=SAMPLE-CA")
    }

    @Test func bulkRowReadsNewCountsAndOldResponses() {
        let new = SecurityReportRow(json: ["expiredCertCount": 0, "expiringSoonCertCount": 1, "actionableCertCount": 4, "systemManagedCertCount": 9,
                                           "trustStoreCertCount": 120, "systemManagedExpiredCertCount": 2, "certificateCount": 133], platform: .windows)
        #expect(new.actionableCertCount == 4)
        #expect(new.systemManagedCertCount == 9)
        #expect(new.trustStoreCertCount == 120)
        #expect(new.certificateCount == 133)
        #expect(new.certLabel == "Expiring Soon")
        #expect(new.certLabel(includingSystemManaged: true) == "Has Expired")

        let old = SecurityReportRow(json: ["expiredCertCount": 3, "expiringSoonCertCount": 0], platform: .macOS)
        #expect(old.actionableCertCount == nil)
        #expect(old.systemManagedExpiredCertCount == nil)
        #expect(old.certLabel == "Has Expired")
        #expect(old.certLabel(includingSystemManaged: true) == "Has Expired")
    }

    @Test func deviceTabReadsClassesFromTheSecurityModule() throws {
        let modules = try JSONValue.parse(Data("""
        {"security":{"certificates":[
          {"commonName":"SAMPLE User","class":"actionable","displayName":"SAMPLE User","notAfterEpoch":1780272000},
          {"commonName":"SAMPLE Push","class":"system-managed"},
          {"commonName":"SAMPLE Root","class":"trust-store"}]}}
        """.utf8))
        let info = SecurityInfo(modules: modules, platform: .macOS)
        #expect(info.certificatesAreClassified)
        #expect(SecurityInfo.visibleCertificates(info.certificates, showSystemManaged: false).map(\.displayName) == ["SAMPLE User"])
    }
}
