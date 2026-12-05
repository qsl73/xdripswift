//
//  NightscoutBgHistoryUploadTests.swift
//  xdripTests
//

import XCTest
@testable import xdrip

final class NightscoutBgHistoryUploadTests: XCTestCase {
    private var coreDataManager: CoreDataManager!
    private var previousStoreFrequentReadings: Any?

    override func setUp() {
        super.setUp()
        coreDataManager = CoreDataManager(inMemoryModelName: ConstantsCoreData.modelName)
        previousStoreFrequentReadings = UserDefaults.standard.object(forKey: UserDefaults.Key.storeFrequentReadingsInNightscout.rawValue)
        UserDefaults.standard.storeFrequentReadingsInNightscout = false
    }

    override func tearDown() {
        if let previousStoreFrequentReadings {
            UserDefaults.standard.set(previousStoreFrequentReadings, forKey: UserDefaults.Key.storeFrequentReadingsInNightscout.rawValue)
        } else {
            UserDefaults.standard.removeObject(forKey: UserDefaults.Key.storeFrequentReadingsInNightscout.rawValue)
        }
        coreDataManager = nil
        super.tearDown()
    }

    @MainActor
    func testHistoryUploadSkipsImportedWatchOwnedAndOlderReadingsOldestFirst() {
        let now = Date()
        let tooOld = reading(at: now.addingTimeInterval(-.minutes(70)))
        let backfilled = reading(at: now.addingTimeInterval(-.minutes(50)))
        let imported = reading(at: now.addingTimeInterval(-.minutes(40)))
        imported.id = NightscoutImportService.importedBgReadingIDPrefix + "1"
        let watchOwned = reading(at: now.addingTimeInterval(-.minutes(30)))
        watchOwned.watchNightscoutOwned = true
        let noValue = reading(at: now.addingTimeInterval(-.minutes(20)), value: 0)
        let latest = reading(at: now.addingTimeInterval(-.minutes(10)))
        XCTAssertTrue(coreDataManager.saveChangesSynchronously())

        let uploaded = makeManager().bgReadingsForHistoryUpload(fromDate: now.addingTimeInterval(-.hours(1)))

        XCTAssertEqual(uploaded.map(\.id), [backfilled.id, latest.id])
        XCTAssertFalse(uploaded.contains { [tooOld.id, imported.id, watchOwned.id, noValue.id].contains($0.id) })
    }

    @MainActor
    func testHistoryUploadUsesTheDirectUploadReadingFrequency() {
        let now = Date()
        for minute in 1...10 {
            _ = reading(at: now.addingTimeInterval(-.minutes(Double(minute))))
        }
        XCTAssertTrue(coreDataManager.saveChangesSynchronously())
        let manager = makeManager()
        let fromDate = now.addingTimeInterval(-.hours(1))

        let normal = manager.bgReadingsForHistoryUpload(fromDate: fromDate)
        XCTAssertEqual(normal.count, 2)
        for (earlier, later) in zip(normal, normal.dropFirst()) {
            XCTAssertLessThan(earlier.timeStamp, later.timeStamp)
            XCTAssertGreaterThanOrEqual(later.timeStamp.timeIntervalSince(earlier.timeStamp), ConstantsNightscout.minimiumTimeBetweenTwoReadingsInMinutes * 60)
        }

        UserDefaults.standard.storeFrequentReadingsInNightscout = true
        XCTAssertEqual(manager.bgReadingsForHistoryUpload(fromDate: fromDate).count, 10)
    }

    func testPeriodLabelsUseHoursBelowOneDayAndDaysOtherwise() {
        XCTAssertEqual(Texts_SettingsView.uploadBgHistoryPeriod(hours: 6), "Last 6 hours")
        XCTAssertEqual(Texts_SettingsView.uploadBgHistoryPeriod(hours: 24), "Last 1 day")
        XCTAssertEqual(Texts_SettingsView.uploadBgHistoryPeriod(hours: 72), "Last 3 days")
    }

    func testLongestPeriodMatchesTheMaximumUploadPeriod() {
        let periods = ConstantsNightscout.bgHistoryUploadPeriodsInHours
        XCTAssertEqual(periods, periods.sorted())
        XCTAssertEqual(TimeInterval(hours: Double(periods.last ?? 0)), ConstantsNightscout.maxBgReadingsDaysToUpload)
    }

    // MARK: - helpers

    private func reading(at timeStamp: Date, value: Double = 120) -> BgReading {
        let reading = BgReading(timeStamp: timeStamp, sensor: nil, calibration: nil, rawData: value, deviceName: nil,
                                nsManagedObjectContext: coreDataManager.mainManagedObjectContext)
        reading.calculatedValue = value
        return reading
    }

    @MainActor
    private func makeManager() -> NightscoutSyncManager {
        NightscoutSyncManager(coreDataManager: coreDataManager, messageHandler: nil)
    }
}
