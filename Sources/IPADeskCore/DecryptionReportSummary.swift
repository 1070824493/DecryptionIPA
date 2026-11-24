import Foundation

public struct DecryptionReportSummary: Decodable, Sendable {
    public let accountData: AccountData

    public var removedLicenseFiles: Int { accountData.removedLicenseFiles }
    public var removedMetadataFields: Int { accountData.removedMetadataFields }
    public var accountDataStripped: Bool { accountData.stripped }

    public struct AccountData: Decodable, Sendable {
        public let removedLicenseFiles: Int
        public let removedMetadataFields: Int
        public let stripped: Bool

        enum CodingKeys: String, CodingKey {
            case removedLicenseFiles = "removed_license_files"
            case removedMetadataFields = "removed_metadata_fields"
            case stripped
        }
    }

    enum CodingKeys: String, CodingKey {
        case accountData = "account_data"
    }
}
