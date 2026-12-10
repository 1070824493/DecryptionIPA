import Foundation
import Testing
@testable import IPADeskCore

struct AccountRegionTests {
    @Test func storefrontComesFromTheMatchingLoggedInAccount() throws {
        let data = Data("""
        {"email":"User@example.com","storeFront":"143441-1,34","passwordToken":"ignored"}
        """.utf8)

        let identifier = try IPAToolService.decodeStorefrontIdentifier(
            from: data, matchingEmail: " user@EXAMPLE.com "
        )

        #expect(identifier == "143441")
    }

    @Test func anotherAccountsStorefrontCannotBeUsed() {
        let data = Data("""
        {"email":"other@example.com","storeFront":"143465-1,29"}
        """.utf8)

        #expect(throws: AccountRegionError.accountMismatch) {
            try IPAToolService.decodeStorefrontIdentifier(from: data, matchingEmail: "user@example.com")
        }
    }

    @Test func missingOrMalformedStorefrontDoesNotDefaultToUS() {
        for storefront in ["", "unknown", "-143441", "143441evil", "0"] {
            let data = Data("{\"email\":\"user@example.com\",\"storeFront\":\"\(storefront)\"}".utf8)
            #expect(throws: AccountRegionError.invalidStorefront) {
                try IPAToolService.decodeStorefrontIdentifier(from: data, matchingEmail: "user@example.com")
            }
        }
    }

    @Test func accountWithoutAStorefrontCannotSearchAnotherRegion() {
        let data = Data("{\"email\":\"user@example.com\"}".utf8)
        #expect(throws: AccountRegionError.invalidStorefront) {
            try IPAToolService.decodeStorefrontIdentifier(from: data, matchingEmail: "user@example.com")
        }
    }

    @Test func appleStorefrontListDeterminesTheCountry() throws {
        let data = try countryList()

        #expect(try AppleSearchService.decodeCountryCode(from: data, storefrontIdentifier: "143441") == "us")
        #expect(try AppleSearchService.decodeCountryCode(from: data, storefrontIdentifier: "143462") == "jp")
    }

    @Test func chinaRemainsResolvableWhenTheLegacyListOmitsIt() throws {
        #expect(try AppleSearchService.decodeCountryCode(
            from: countryList(), storefrontIdentifier: "143465"
        ) == "cn")
    }

    @Test func unknownStorefrontDoesNotDefaultToUS() throws {
        let data = try countryList()
        #expect(throws: AccountRegionError.unknownCountry) {
            try AppleSearchService.decodeCountryCode(from: data, storefrontIdentifier: "999999")
        }
    }

    @Test func invalidCountryInTheStorefrontListIsRejected() throws {
        let data = try PropertyListSerialization.data(fromPropertyList: [
            "storefronts": [["id": 143441, "country-code": "invalid"]]
        ], format: .xml, options: 0)
        #expect(throws: AccountRegionError.unknownCountry) {
            try AppleSearchService.decodeCountryCode(from: data, storefrontIdentifier: "143441")
        }
    }

    private func countryList() throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: [
            "storefronts": [
                ["id": 143441, "country-code": "US"],
                ["id": 143462, "country-code": "JP"]
            ]
        ], format: .xml, options: 0)
    }
}
