import XCTest
@testable import KraigLogging

final class LogRedactorTests: XCTestCase {
    func testLeavesOrdinaryTextAlone() {
        let text = "level 12 finished in 3.5s code=404 token missing password missing"
        XCTAssertEqual(LogRedactor.redact(text), text)
    }

    func testLeavesHyphenatedUUIDAlone() {
        let uuid = "550e8400-e29b-41d4-a716-446655440000"
        XCTAssertEqual(LogRedactor.redact("id \(uuid)"), "id \(uuid)")
    }

    func testRedactsEmails() {
        let redacted = LogRedactor.redact("contact Ada.Lovelace+tag@Example.co.uk today")
        XCTAssertEqual(redacted, "contact \(LogRedactor.emailPlaceholder) today")
        XCTAssertFalse(redacted.localizedCaseInsensitiveContains("example"))
    }

    func testRedactsAssignmentSecretsWithoutDroppingTheLabel() {
        let redacted = LogRedactor.redact("sign-in failed token=abcdef password: hunter")
        XCTAssertFalse(redacted.contains("abcdef"))
        XCTAssertFalse(redacted.contains("hunter"))
        XCTAssertTrue(redacted.contains("token=\(LogRedactor.secretPlaceholder)"))
        XCTAssertTrue(redacted.contains("password: \(LogRedactor.secretPlaceholder)"))
    }

    func testRedactsQuerySecretsButNotAPlainStatusCode() {
        let redacted = LogRedactor.redact("https://example.com/cb?code=abc123&ok=1")
        XCTAssertFalse(redacted.contains("abc123"))
        XCTAssertTrue(redacted.contains("code=\(LogRedactor.secretPlaceholder)"))
        XCTAssertTrue(redacted.contains("ok=1"))
        XCTAssertEqual(LogRedactor.redact("failed code=404"), "failed code=404")
    }

    func testRedactsTokenShapes() {
        let jwt = "ey" + "J" + String(repeating: "a", count: 12)
            + "." + String(repeating: "b", count: 12)
            + "." + String(repeating: "c", count: 12)
        let google = "AI" + "za" + String(repeating: "a", count: 35)
        let aws = "AK" + "IA" + String(repeating: "A", count: 16)
        let github = "gh" + "p_" + String(repeating: "a", count: 20)
        let stripe = "sk_live_" + String(repeating: "b", count: 8)
        let bearer = "Bearer " + String(repeating: "c", count: 16)
        let pem = "-----BEGIN " + "PRIVATE KEY-----\nabc\n-----END " + "PRIVATE KEY-----"
        let combined = [jwt, google, aws, github, stripe, bearer, pem].joined(separator: " ")

        let redacted = LogRedactor.redact(combined)
        for secret in [jwt, google, aws, github, stripe, pem, String(repeating: "c", count: 16)] {
            XCTAssertFalse(redacted.contains(secret), secret)
        }
        XCTAssertFalse(redacted.contains("\n"))
        XCTAssertFalse(redacted.contains("BEGIN"))
    }

    func testRedactsLongHexAndBase64ButNotShortHex() {
        let shortHex = String(repeating: "a", count: 31)
        let longHex = String(repeating: "ab", count: 16)
        let base64 = String(repeating: "a1", count: 20)
        let redacted = LogRedactor.redact("short \(shortHex) hex \(longHex) blob \(base64)")
        XCTAssertTrue(redacted.contains(shortHex))
        XCTAssertFalse(redacted.contains(longHex))
        XCTAssertFalse(redacted.contains(base64))
    }

    func testPrivateRenderDropsTheWholeValue() {
        XCTAssertEqual(LogRedactor.render("Ada Lovelace", privacy: .private), LogRedactor.privatePlaceholder)
        XCTAssertEqual(LogRedactor.render("Ada Lovelace", privacy: .redacted), LogRedactor.privatePlaceholder)
        XCTAssertFalse(LogRedactor.render("Ada Lovelace", privacy: .private).contains("Ada"))
    }

    func testPublicRenderStillStripsAnEmail() {
        let rendered = LogRedactor.render("ping ada@example.com", privacy: .public)
        XCTAssertEqual(rendered, "ping \(LogRedactor.emailPlaceholder)")
    }
}
