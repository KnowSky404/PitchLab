import Foundation
import Testing

struct PrivacyManifestTests {
    @Test func appManifestExplicitlyDeclaresDataCollectionAndRequiredReasons() throws {
        // The hosted test reads the packaged app resource, not an invented fixture.
        let url = try #require(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let data = try Data(contentsOf: url)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        let manifest = try #require(plist as? [String: Any])
        let collected = try #require(manifest["NSPrivacyCollectedDataTypes"] as? [[String: Any]])
        let tracking = try #require(manifest["NSPrivacyTracking"] as? Bool)
        let domains = try #require(manifest["NSPrivacyTrackingDomains"] as? [String])
        let apiTypes = try #require(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        #expect(collected.isEmpty)
        #expect(!tracking)
        #expect(domains.isEmpty)
        #expect(apiTypes.count == 2)
        for item in apiTypes {
            let type = try #require(item["NSPrivacyAccessedAPIType"] as? String)
            let reasons = try #require(item["NSPrivacyAccessedAPITypeReasons"] as? [String])
            switch type {
            case "NSPrivacyAccessedAPICategoryUserDefaults":
                #expect(reasons == ["CA92.1"])
            case "NSPrivacyAccessedAPICategoryFileTimestamp":
                #expect(Set(reasons) == ["C617.1", "3B52.1"])
            default:
                Issue.record("Unexpected required-reason API category: \(type)")
            }
        }
        #expect(Set(apiTypes.compactMap { $0["NSPrivacyAccessedAPIType"] as? String }) == [
            "NSPrivacyAccessedAPICategoryUserDefaults", "NSPrivacyAccessedAPICategoryFileTimestamp",
        ])
    }
}
