import Foundation
import Testing
@testable import IPADeskCore

struct IPADeskCoreTests {
    @Test func enrollmentExportCommandQuotesPathsAndWritesToAppSupportSnapshot() {
        let command = EnrollmentExportCommand.make(
            tool: URL(fileURLWithPath: "/Volumes/Example Project/.tools/bin/unfairplay")
        )

        #expect(command == "sudo '/Volumes/Example Project/.tools/bin/unfairplay' export-enrollment --output \"$HOME/Library/Application Support/IPA Desk/enrollment.snapshot\" && sudo chown \"$(id -u):$(id -g)\" \"$HOME/Library/Application Support/IPA Desk/enrollment.snapshot\" && chmod 600 \"$HOME/Library/Application Support/IPA Desk/enrollment.snapshot\"")
    }

    @Test func searchResponseMapsAppleFieldNames() throws {
        let data = Data("""
        {"resultCount":1,"results":[{"trackId":6759510126,"trackName":"Cortisol+ Stress Monitor & HRV","artistName":"Elevated Systems LLC","bundleId":"com.elevatedsystems.cortisolplus","version":"5.9","price":0,"formattedPrice":"Free","artworkUrl512":"https://example.com/icon.png","trackViewUrl":"https://apps.apple.com/us/app/example/id6759510126","description":"Stress and HRV","minimumOsVersion":"17.0","fileSizeBytes":"1048576"}]}
        """.utf8)

        let response = try JSONDecoder().decode(AppleSearchResponse.self, from: data)

        #expect(response.results.count == 1)
        #expect(response.results[0].id == 6759510126)
        #expect(response.results[0].developer == "Elevated Systems LLC")
        #expect(response.results[0].artworkURL?.absoluteString == "https://example.com/icon.png")
        #expect(response.results[0].fileSizeBytes == "1048576")
        #expect(response.results[0].formattedFileSize != nil)
    }

    @Test func onlyKnownFreeAppsAutomaticallyAcquireAStoreLicense() {
        #expect(AppStoreDownloadPolicy.shouldAutomaticallyAcquireLicense(price: 0))
        #expect(!AppStoreDownloadPolicy.shouldAutomaticallyAcquireLicense(price: 1.99))
        #expect(!AppStoreDownloadPolicy.shouldAutomaticallyAcquireLicense(price: nil))
    }

    @Test func downloadArgumentsAddPurchaseFlagOnlyWhenRequested() {
        let output = URL(fileURLWithPath: "/tmp/example.ipa")

        let freeAppArguments = IPAToolService.downloadArguments(
            appID: 42,
            output: output,
            acquireLicenseIfNeeded: true
        )
        let paidAppArguments = IPAToolService.downloadArguments(
            appID: 42,
            output: output,
            acquireLicenseIfNeeded: false
        )

        #expect(freeAppArguments.contains("--purchase"))
        #expect(!paidAppArguments.contains("--purchase"))
        #expect(freeAppArguments.contains("42"))
        #expect(freeAppArguments.contains(output.path))
    }

    @Test func purchaseListDecodesOwnedAppIDsAndPagination() throws {
        let data = Data("""
        {"count":1,"totalCount":21,"page":2,"apps":[{"id":42,"bundleID":"com.example.app"}]}
        """.utf8)

        let page = try IPAToolService.decodePurchasePage(data)

        #expect(page.appIDs == [42])
        #expect(page.count == 1)
        #expect(page.totalCount == 21)
        #expect(page.page == 2)
    }

    @Test func purchaseListRequestsIOSAppsInBatches() {
        let arguments = IPAToolService.purchaseListArguments(page: 3)

        #expect(arguments.contains("list-purchases"))
        #expect(arguments.contains("--platform"))
        #expect(arguments.contains("iphone"))
        #expect(arguments.contains("--max-results"))
        #expect(arguments.contains("100"))
        #expect(arguments.contains("3"))
        #expect(arguments.contains("--format"))
        #expect(arguments.contains("json"))
    }

    @Test func jobPipelineAllowsOnlyForwardTransitionsAndTerminalStates() {
        var job = CrackJobState()

        let started = job.advance(to: .downloading)
        let modelPrepared = job.advance(to: .preparingModel)
        let verified = job.advance(to: .verifying)
        let decrypting = job.advance(to: .decrypting)
        let completed = job.advance(to: .completed)
        let regressed = job.advance(to: .downloading)

        #expect(started)
        #expect(modelPrepared)
        #expect(verified)
        #expect(decrypting)
        #expect(completed)
        #expect(!regressed)
    }

    @Test func outputNameAddsSuffixInsteadOfReplacingExistingIPA() {
        let name = OutputName.availableName(
            appName: "Cortisol+ Stress Monitor & HRV",
            version: "5.9",
            existingNames: ["Cortisol Stress Monitor HRV 5.9 Decrypted.ipa"]
        )

        #expect(name == "Cortisol Stress Monitor HRV 5.9 Decrypted (2).ipa")
    }

    @Test func publishingIPAUsesNextNameAndPreservesExistingFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let existing = folder.appendingPathComponent("Example 1.0 Decrypted.ipa")
        let staged = folder.appendingPathComponent("staged.ipa")
        try Data("existing".utf8).write(to: existing)
        try Data("new".utf8).write(to: staged)

        let published = try OutputName.publish(
            stagedIPA: staged,
            to: folder,
            appName: "Example",
            version: "1.0"
        )

        #expect(published.lastPathComponent == "Example 1.0 Decrypted (2).ipa")
        #expect(try Data(contentsOf: existing) == Data("existing".utf8))
        #expect(try Data(contentsOf: published) == Data("new".utf8))
        #expect(!FileManager.default.fileExists(atPath: staged.path))
    }

    @Test func decryptionReportReadsAccountDataRemovalCounts() throws {
        let data = Data("""
        {"schema":"unfairplay-decryption-v2","account_data":{"removed_license_files":2,"removed_metadata_fields":3,"stripped":true}}
        """.utf8)

        let report = try JSONDecoder().decode(DecryptionReportSummary.self, from: data)

        #expect(report.removedLicenseFiles == 2)
        #expect(report.removedMetadataFields == 3)
        #expect(report.accountDataStripped)
    }

    @Test func unfairPlayFailureIdentifiesSelectorMismatch() {
        #expect(UnfairPlayError.isSelectorMismatch("model selector does not match IPA selector"))
        #expect(!UnfairPlayError.isSelectorMismatch("permission denied while reading report"))
    }

    @Test func migratesExistingModelsAndNewestEnrollmentIntoPrivateStore() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let source = root.appendingPathComponent("legacy", isDirectory: true)
        let models = root.appendingPathComponent("support/Models", isDirectory: true)
        let snapshot = root.appendingPathComponent("support/enrollment.snapshot")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("support"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let model = source.appendingPathComponent("model.bin")
        let oldSnapshot = source.appendingPathComponent("enrollment.snapshot")
        let newSnapshot = source.appendingPathComponent("enrollment-after-app.snapshot")
        try Data("model".utf8).write(to: model)
        try Data("old".utf8).write(to: oldSnapshot)
        try Data("new".utf8).write(to: newSnapshot)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: oldSnapshot.path)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 2)], ofItemAtPath: newSnapshot.path)

        let result = try LegacyModelMigrator.migrate(
            from: source,
            to: models,
            enrollmentSnapshot: snapshot
        )

        #expect(result.modelFilesImported == 1)
        #expect(result.enrollmentSnapshotImported)
        #expect(try Data(contentsOf: models.appendingPathComponent("model.bin")) == Data("model".utf8))
        #expect(try Data(contentsOf: snapshot) == Data("new".utf8))
        let permissions = try FileManager.default.attributesOfItem(atPath: snapshot.path)[.posixPermissions] as? NSNumber
        #expect(permissions?.intValue == 0o600)
    }

    @Test func machOInspectorReadsEncryptionIdentifier() throws {
        var bytes: [UInt8] = []
        func append(_ value: UInt32) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { bytes.append(contentsOf: $0) }
        }

        append(0xfeedfacf)
        append(0x0100000c)
        append(0)
        append(2)
        append(1)
        append(24)
        append(0)
        append(0)
        append(0x2c)
        append(24)
        append(0x1000)
        append(0x2000)
        append(0)
        append(0)

        let identifiers = try MachOEncryptionInspector.encryptionIdentifiers(in: Data(bytes))
        #expect(identifiers == [0])
    }
}
