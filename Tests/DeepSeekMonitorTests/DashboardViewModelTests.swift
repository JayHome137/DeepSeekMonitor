import Foundation
import XCTest
@testable import DeepSeekMonitor

final class DashboardViewModelTests: XCTestCase {
    @MainActor
    func testInvalidCandidateKeyIsNotSaved() async throws {
        let environment = try makeEnvironment()
        defer { environment.cleanup() }

        let service = MockDeepSeekService(apiKey: "existing-key")
        service.validateError = APIError.unauthorized
        let viewModel = DashboardViewModel(
            service: service,
            cache: environment.cache,
            preferences: environment.preferences
        )

        do {
            _ = try await viewModel.validateAndSaveAPIKey("invalid-key")
            XCTFail("Expected candidate validation to fail")
        } catch {
            guard let apiError = error as? APIError,
                  case .unauthorized = apiError else {
                return XCTFail("Unexpected error: \(error)")
            }
        }

        XCTAssertEqual(service.validateCallCount, 1)
        XCTAssertEqual(service.saveCallCount, 0)
        XCTAssertEqual(service.fetchBalanceCallCount, 0)
        XCTAssertEqual(service.apiKey, "existing-key")
        XCTAssertTrue(viewModel.hasAPIKey)
    }

    @MainActor
    func testValidCandidateKeyIsValidatedAndSavedExactlyOnce() async throws {
        let environment = try makeEnvironment()
        defer { environment.cleanup() }

        let service = MockDeepSeekService()
        let viewModel = DashboardViewModel(
            service: service,
            cache: environment.cache,
            preferences: environment.preferences
        )

        let response = try await viewModel.validateAndSaveAPIKey("  valid-key  ")

        XCTAssertEqual(response.balanceInfos.first?.totalBalance, "42.50")
        XCTAssertEqual(service.validateCallCount, 1)
        XCTAssertEqual(service.saveCallCount, 1)
        XCTAssertEqual(service.fetchBalanceCallCount, 0)
        XCTAssertEqual(service.apiKey, "valid-key")
        XCTAssertEqual(viewModel.apiKey, "valid-key")
        XCTAssertTrue(viewModel.hasAPIKey)
        XCTAssertEqual(viewModel.totalBalance, 42.50)
    }

    @MainActor
    func testUsage404TripsSessionCircuitBreaker() async throws {
        let environment = try makeEnvironment()
        defer { environment.cleanup() }

        let service = MockDeepSeekService(apiKey: "valid-key")
        service.usageError = APIError.usageEndpointUnavailable
        let viewModel = DashboardViewModel(
            service: service,
            cache: environment.cache,
            preferences: environment.preferences
        )

        await viewModel.refresh()
        await viewModel.refresh()

        XCTAssertEqual(service.fetchBalanceCallCount, 2)
        XCTAssertEqual(service.fetchUsageCallCount, 1)
        XCTAssertEqual(
            viewModel.usageDataState,
            .unavailable(APIError.usageEndpointUnavailable.errorDescription ?? "")
        )
        XCTAssertTrue(viewModel.isUsageUnavailable)
    }

    @MainActor
    func testSupportedFlashAndProAliasesEnterDashboardAggregates() async throws {
        let environment = try makeEnvironment()
        defer { environment.cleanup() }

        let today = UsageTime.formatter("yyyy-MM-dd").string(from: Date())
        let service = MockDeepSeekService(apiKey: "valid-key")
        service.usageResponse = UsageResponse(data: [
            UsageRecord(
                id: "flash",
                modelName: "deepseek-flash",
                totalTokens: 10,
                promptTokens: 10,
                completionTokens: 0,
                costByCurrency: ["CNY": 1],
                date: today,
                requestCount: 1
            ),
            UsageRecord(
                id: "reasoner",
                modelName: "deepseek-reasoner",
                totalTokens: 900,
                promptTokens: 900,
                completionTokens: 0,
                costByCurrency: ["CNY": 9],
                date: today,
                requestCount: 1
            )
        ])

        let viewModel = DashboardViewModel(
            service: service,
            cache: environment.cache,
            preferences: environment.preferences
        )

        await viewModel.refresh()

        XCTAssertEqual(viewModel.flashUsage?.totalTokens, 10)
        XCTAssertEqual(viewModel.proUsage?.totalTokens, 900)
        XCTAssertEqual(viewModel.totalTokens, 910)
        XCTAssertEqual(viewModel.currentMonthCost, 10, accuracy: 0.0001)
    }

    @MainActor
    func testRefreshIntervalPersistsAcrossViewModelInstances() throws {
        let environment = try makeEnvironment()
        defer { environment.cleanup() }

        let service = MockDeepSeekService()
        let first = DashboardViewModel(
            service: service,
            cache: environment.cache,
            preferences: environment.preferences
        )
        first.refreshInterval = 120

        let second = DashboardViewModel(
            service: service,
            cache: environment.cache,
            preferences: environment.preferences
        )

        XCTAssertEqual(environment.preferences.double(forKey: "balance_refresh_interval_seconds"), 120)
        XCTAssertEqual(second.refreshInterval, 120)
    }

    @MainActor
    func testFiveSecondBalanceRefreshIntervalIsAccepted() throws {
        let environment = try makeEnvironment()
        defer { environment.cleanup() }

        environment.preferences.set(5, forKey: "balance_refresh_interval_seconds")
        let viewModel = DashboardViewModel(
            service: MockDeepSeekService(),
            cache: environment.cache,
            preferences: environment.preferences
        )

        XCTAssertEqual(viewModel.refreshInterval, 5)
    }

    @MainActor
    func testClearCacheRemovesWidgetSnapshotButKeepsKeyAndSettings() throws {
        let environment = try makeEnvironment(includeSharedDefaults: true)
        defer { environment.cleanup() }
        let sharedDefaults = try XCTUnwrap(environment.sharedDefaults)

        environment.preferences.set(120, forKey: "balance_refresh_interval_seconds")
        environment.cache.setNativeWidgetEnabled(false)
        environment.cache.saveDashboard(makeDashboardCache())
        XCTAssertNotNil(sharedDefaults.data(forKey: "widget_snapshot"))

        let service = MockDeepSeekService(apiKey: "valid-key")
        let viewModel = DashboardViewModel(
            service: service,
            cache: environment.cache,
            preferences: environment.preferences
        )

        viewModel.clearCachedData()

        XCTAssertEqual(service.clearCallCount, 0)
        XCTAssertEqual(service.apiKey, "valid-key")
        XCTAssertTrue(viewModel.hasAPIKey)
        XCTAssertEqual(environment.preferences.double(forKey: "balance_refresh_interval_seconds"), 120)
        XCTAssertFalse(sharedDefaults.bool(forKey: "native_widget_enabled"))
        XCTAssertNil(sharedDefaults.data(forKey: "widget_snapshot"))
        XCTAssertNil(environment.cache.loadDashboard())
        XCTAssertTrue(environment.cache.loadUsageRecords().isEmpty)
    }

    @MainActor
    func testDuplicateAutomaticDownloadIsRejectedBeforeParsing() throws {
        let environment = try makeEnvironment()
        defer { environment.cleanup() }
        let directory = try makeTemporaryDirectory()
        let fileURL = directory.appendingPathComponent("duplicate-export.zip")
        try Data("already imported".utf8).write(to: fileURL)

        let service = MockDeepSeekService()
        let viewModel = DashboardViewModel(
            service: service,
            cache: environment.cache,
            preferences: environment.preferences
        )
        let fingerprint = try UsageAutoImportService.importFingerprint(for: fileURL)
        UsageAutoImportService.markImported(
            fingerprint,
            defaults: environment.preferences
        )

        let result = viewModel.importAutomaticUsageExport(
            UsageExportDownloadEvent(
                taskID: UUID(),
                fileURL: fileURL,
                referenceDate: Date()
            )
        )

        guard case .noNewFile = result else {
            return XCTFail("Expected the duplicate event to be ignored")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testFailedImportIsMovedIntoQuarantine() throws {
        let directory = try makeTemporaryDirectory()
        let incoming = directory.appendingPathComponent("incoming", isDirectory: true)
        let failed = directory.appendingPathComponent("failed", isDirectory: true)
        try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
        let source = incoming.appendingPathComponent("usage-export.zip")
        try Data("invalid archive".utf8).write(to: source)

        let destination = try UsageAutoImportService.quarantineFailedImport(
            source,
            failedFolder: failed
        )

        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertEqual(destination.deletingLastPathComponent().standardizedFileURL, failed.standardizedFileURL)
        XCTAssertEqual(try Data(contentsOf: destination), Data("invalid archive".utf8))
    }

    func testFailedImportArchiveKeepsNewestFilesWithinLimit() throws {
        let directory = try makeTemporaryDirectory()
        let failed = directory.appendingPathComponent("failed", isDirectory: true)
        try FileManager.default.createDirectory(at: failed, withIntermediateDirectories: true)
        let files = ["oldest.zip", "middle.csv", "newest.zip", "keep.txt"]

        for (index, name) in files.enumerated() {
            let url = failed.appendingPathComponent(name)
            try Data(name.utf8).write(to: url)
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSince1970: TimeInterval(index + 1))],
                ofItemAtPath: url.path
            )
        }

        let removed = try UsageAutoImportService.trimFailedImports(
            maximumCount: 2,
            failedFolder: failed
        )

        XCTAssertEqual(removed, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: failed.appendingPathComponent("oldest.zip").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: failed.appendingPathComponent("middle.csv").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: failed.appendingPathComponent("newest.zip").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: failed.appendingPathComponent("keep.txt").path))
    }

    @MainActor
    func testMidnightAndMonthRolloverRecomputesDayMonthAndRecentUsage() throws {
        let environment = try makeEnvironment()
        defer { environment.cleanup() }

        let utc = TimeZone(secondsFromGMT: 0)!
        let nov30 = try XCTUnwrap(UsageTime.day(from: "2026-11-30", timeZone: utc))
        let dec01 = try XCTUnwrap(UsageTime.day(from: "2026-12-01", timeZone: utc))
        let dec07 = try XCTUnwrap(UsageTime.day(from: "2026-12-07", timeZone: utc))
        var currentDate = nov30

        environment.cache.mergeUsageRecords(
            [
                UsageRecord(
                    id: "2026-11-30|deepseek-flash",
                    modelName: "deepseek-flash",
                    totalTokens: 500,
                    promptTokens: 300,
                    completionTokens: 200,
                    costByCurrency: ["CNY": Decimal(string: "12.50")!],
                    date: "2026-11-30",
                    requestCount: 4
                )
            ],
            replacing: UsageAutoImportService.ExportDateRange(
                startDate: "2026-11-01",
                endDateExclusive: "2026-12-01"
            ),
            referenceDate: nov30,
            timeZone: utc
        )

        let viewModel = DashboardViewModel(
            service: MockDeepSeekService(apiKey: "valid-key"),
            cache: environment.cache,
            preferences: environment.preferences,
            now: { currentDate }
        )

        viewModel.loadImportedUsageIfAvailable()
        XCTAssertEqual(viewModel.currentDayCost, 12.50, accuracy: 0.0001)
        XCTAssertEqual(viewModel.currentMonthCost, 12.50, accuracy: 0.0001)
        XCTAssertEqual(viewModel.flashUsage?.totalTokens, 500)

        currentDate = dec01
        viewModel.recomputeUsageForCurrentDateIfNeeded()
        XCTAssertEqual(viewModel.currentDayCost, 0, accuracy: 0.0001)
        XCTAssertEqual(viewModel.currentMonthCost, 0, accuracy: 0.0001)
        XCTAssertEqual(viewModel.flashUsage?.totalTokens, 500)

        currentDate = dec07
        viewModel.recomputeUsageForCurrentDateIfNeeded()
        XCTAssertNil(viewModel.flashUsage)
        XCTAssertEqual(viewModel.totalTokens, 0)
    }

    @MainActor
    func testUsage404WithCachedImportedRecordsKeepsImportedStateWithoutContradictoryNotice() async throws {
        let environment = try makeEnvironment()
        defer { environment.cleanup() }

        let utc = TimeZone(secondsFromGMT: 0)!
        let todayDate = try XCTUnwrap(UsageTime.day(from: "2026-12-05", timeZone: utc))
        environment.cache.mergeUsageRecords(
            [
                UsageRecord(
                    id: "2026-12-05|deepseek-flash",
                    modelName: "deepseek-flash",
                    totalTokens: 120,
                    promptTokens: 80,
                    completionTokens: 40,
                    costByCurrency: ["CNY": Decimal(string: "1.20")!],
                    date: "2026-12-05",
                    requestCount: 1
                )
            ],
            replacing: UsageAutoImportService.ExportDateRange(
                startDate: "2026-12-01",
                endDateExclusive: "2026-12-06"
            ),
            referenceDate: todayDate,
            timeZone: utc
        )

        let service = MockDeepSeekService(apiKey: "valid-key")
        service.usageError = APIError.usageEndpointUnavailable
        let viewModel = DashboardViewModel(
            service: service,
            cache: environment.cache,
            preferences: environment.preferences,
            now: { todayDate }
        )

        await viewModel.refresh()

        XCTAssertEqual(viewModel.usageDataState, .imported)
        XCTAssertNil(viewModel.usageNoticeMessage)
        XCTAssertEqual(viewModel.flashUsage?.totalTokens, 120)
    }

    private func makeEnvironment(includeSharedDefaults: Bool = false) throws -> TestEnvironment {
        let preferencesName = "DashboardViewModelTests.preferences.\(UUID().uuidString)"
        let cacheName = "DashboardViewModelTests.cache.\(UUID().uuidString)"
        let sharedName = "DashboardViewModelTests.shared.\(UUID().uuidString)"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: preferencesName))
        let cacheDefaults = try XCTUnwrap(UserDefaults(suiteName: cacheName))
        let sharedDefaults = includeSharedDefaults
            ? try XCTUnwrap(UserDefaults(suiteName: sharedName))
            : nil
        preferences.removePersistentDomain(forName: preferencesName)
        cacheDefaults.removePersistentDomain(forName: cacheName)
        sharedDefaults?.removePersistentDomain(forName: sharedName)

        return TestEnvironment(
            preferencesName: preferencesName,
            cacheName: cacheName,
            sharedName: includeSharedDefaults ? sharedName : nil,
            preferences: preferences,
            cacheDefaults: cacheDefaults,
            sharedDefaults: sharedDefaults
        )
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DashboardViewModelTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }
        return directory
    }

    private func makeDashboardCache() -> DashboardCache {
        DashboardCache(
            isAccountAvailable: true,
            totalBalance: 42.50,
            grantedBalance: 2.50,
            toppedUpBalance: 40,
            balanceCurrencyCode: "CNY",
            usageCurrencyCode: "CNY",
            currentDayCost: 1,
            currentMonthCost: 10,
            flashTotalTokens: 100,
            flashCostInCents: 10,
            proTotalTokens: 200,
            proCostInCents: 20,
            dailyUsage: ["2026-08-14": 300],
            balanceLastUpdated: Date(),
            usageLastUpdated: Date(),
            lastUpdated: Date()
        )
    }
}

private struct TestEnvironment {
    let preferencesName: String
    let cacheName: String
    let sharedName: String?
    let preferences: UserDefaults
    let cacheDefaults: UserDefaults
    let sharedDefaults: UserDefaults?

    var cache: LocalCache {
        LocalCache(defaults: cacheDefaults, sharedDefaults: sharedDefaults)
    }

    func cleanup() {
        preferences.removePersistentDomain(forName: preferencesName)
        cacheDefaults.removePersistentDomain(forName: cacheName)
        if let sharedName {
            sharedDefaults?.removePersistentDomain(forName: sharedName)
        }
    }
}

private final class MockDeepSeekService: DeepSeekServicing {
    var apiKey: String?
    var apiKeyStorageWarning: String?
    var validateError: Error?
    var saveError: Error?
    var balanceError: Error?
    var usageError: Error?
    var balanceResponse = BalanceResponse(
        isAvailable: true,
        balanceInfos: [
            BalanceInfo(
                currency: "CNY",
                totalBalance: "42.50",
                grantedBalance: "2.50",
                toppedUpBalance: "40.00"
            )
        ]
    )
    var usageResponse = UsageResponse(data: [])
    private(set) var validateCallCount = 0
    private(set) var saveCallCount = 0
    private(set) var clearCallCount = 0
    private(set) var fetchBalanceCallCount = 0
    private(set) var fetchUsageCallCount = 0

    init(apiKey: String? = nil) {
        self.apiKey = apiKey
    }

    var hasAPIKey: Bool {
        (apiKey ?? "").isEmpty == false
    }

    func saveAPIKey(_ apiKey: String) throws {
        saveCallCount += 1
        if let saveError { throw saveError }
        self.apiKey = apiKey
    }

    func clearAPIKey() throws {
        clearCallCount += 1
        apiKey = nil
    }

    func fetchBalance() async throws -> BalanceResponse {
        fetchBalanceCallCount += 1
        if let balanceError { throw balanceError }
        return balanceResponse
    }

    func validateAPIKey(_ apiKey: String) async throws -> BalanceResponse {
        validateCallCount += 1
        if let validateError { throw validateError }
        return balanceResponse
    }

    func fetchRecentUsage(days: Int) async throws -> UsageResponse {
        fetchUsageCallCount += 1
        if let usageError { throw usageError }
        return usageResponse
    }
}
