import XCTest
import AppKit
@testable import OpenPane

final class AboutInfoTests: XCTestCase {
    func testAuthorAndContactConstants() {
        XCTAssertEqual(AboutInfo.appName, "OpenPane")
        XCTAssertEqual(AboutInfo.authorLine, "power by Cinsure")
        XCTAssertEqual(AboutInfo.contactEmail, "Cinsure@126.com")
    }

    func testCreditsContainAuthorEmailAndMailtoLink() {
        let credits = AboutInfo.creditsAttributedString()
        let fullText = credits.string

        XCTAssertTrue(fullText.contains("power by Cinsure"))
        XCTAssertTrue(fullText.contains("Cinsure@126.com"))

        let emailRange = (fullText as NSString).range(of: "Cinsure@126.com")
        XCTAssertNotEqual(emailRange.location, NSNotFound)

        let link = credits.attribute(.link, at: emailRange.location, effectiveRange: nil) as? URL
        XCTAssertEqual(link?.absoluteString, "mailto:Cinsure@126.com")
    }

    func testAboutPanelOptionsContainExpectedKeys() {
        let options = AboutInfo.aboutPanelOptions()
        XCTAssertEqual(options[.applicationName] as? String, "OpenPane")
        XCTAssertNotNil(options[.applicationVersion] as? String)
        XCTAssertNotNil(options[.version] as? String)
        XCTAssertTrue(options[.credits] is NSAttributedString)
        let copyright = options[NSApplication.AboutPanelOptionKey(rawValue: "Copyright")] as? String
        XCTAssertTrue(copyright?.contains("Cinsure") == true)
    }
}
