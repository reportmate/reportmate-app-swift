import Testing
@testable import ReportMateKit

@Suite struct StorageMeasurementTests {
    private func directory(_ status: String?, size: Double) -> HardwareInfo.StorageDirectory {
        HardwareInfo.StorageDirectory(name: "Data", path: "/Data", size: size, category: "Other", fileCount: 0,
                                      percentageOfDrive: 0, subdirectories: [], measurementStatus: status)
    }

    @Test func unreadFolderHasNoSize() {
        #expect(directory("unknown", size: 0).sizeText == "Unknown")
        #expect(directory("unknown", size: 0).measurementNote == "Could not be read")
    }

    @Test func partlyReadFolderIsALowerBound() {
        #expect(directory("partial", size: 2048).sizeText == "At least 2 KB")
        #expect(directory("partial", size: 2048).measurementNote == "Not read in full")
    }

    @Test func measuredAndUnmarkedSizesShowAsTheyAre() {
        #expect(directory("complete", size: 2048).sizeText == "2 KB")
        #expect(directory(nil, size: 2048).sizeText == "2 KB")
        #expect(directory(nil, size: 2048).measurementNote == nil)
    }
}
