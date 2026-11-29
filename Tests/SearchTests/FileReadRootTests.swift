import WebKit
import XCTest
@testable import Search

/// How far up a page opened from disk may read (#1342): two folders, never
/// the home folder or a folder directly in it, however the path is spelled.
/// A folder of the temporary directory stands in for the home folder.
final class FileReadRootTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("readroot-\(UUID().uuidString)")
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: home.appendingPathComponent("Docs/site/a/b"),
                                                withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: home.appendingPathComponent("Docs/link"), withDestinationURL: home)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
    }

    func testTwoFoldersUpWithinAFolderOfHome() {
        let folder = home.appendingPathComponent("Docs/site/a/b")
        XCTAssertEqual(WKWebView.readRoot(folder, home: home).path, home.appendingPathComponent("Docs/site").path)
    }

    func testNeverAFolderDirectlyInHome() {
        let folder = home.appendingPathComponent("Docs/site/a")
        XCTAssertEqual(WKWebView.readRoot(folder, home: home).path, home.appendingPathComponent("Docs/site").path)
    }

    /// A link to the home folder is the home folder: Docs/link/Docs/site
    /// is Docs/site, and Docs/link/Docs is Docs, a folder directly in home.
    func testALinkToHomeIsHome() {
        let folder = home.appendingPathComponent("Docs/link/Docs/site/a")
        XCTAssertEqual(WKWebView.readRoot(folder, home: home).path,
                       home.appendingPathComponent("Docs/link/Docs/site").path)
    }

    /// The home folder in another case is the home folder (APFS ignores case).
    func testAnotherCaseIsHome() throws {
        let upper = URL(fileURLWithPath: home.path.uppercased())
        try XCTSkipUnless(FileManager.default.fileExists(atPath: upper.path), "case-sensitive volume")
        let folder = upper.appendingPathComponent("DOCS/SITE/A")
        XCTAssertEqual(WKWebView.readRoot(folder, home: home).path, upper.appendingPathComponent("DOCS/SITE").path)
    }

    func testSameItemFollowsLinks() {
        XCTAssertTrue(WKWebView.sameItem(home.appendingPathComponent("Docs/link"), home))
        XCTAssertFalse(WKWebView.sameItem(home.appendingPathComponent("Docs"), home))
        XCTAssertFalse(WKWebView.sameItem(home.appendingPathComponent("missing"), home))
    }

    func testTheDataVolumeIsAVolume() {
        XCTAssertTrue(WKWebView.isVolume(URL(fileURLWithPath: "/")))
        XCTAssertFalse(WKWebView.isVolume(home))
    }

    /// Launch Services resolves /tmp to /private/tmp and /var to /private/var
    /// before handing a file to Search; the read-access folder must keep that
    /// spelling so WebKit doesn't reject the file as outside the sandbox.
    func testPrivatePathsKeepTheirSpelling() throws {
        let scratch = URL(fileURLWithPath: "/private/tmp/search-readaccess-\(UUID().uuidString)")
        let nested = scratch.appendingPathComponent("site/lessons")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let privateNested = nested.appendingPathComponent("page.html")
        try "<p>ok</p>".write(to: privateNested, atomically: true, encoding: .utf8)

        let access = WKWebView.readAccess(for: privateNested, home: home)
        XCTAssertEqual(access.path, scratch.appendingPathComponent("site").path)
        XCTAssertTrue(privateNested.path.hasPrefix(access.path + "/"))

        for path in ["/private/tmp/page.html", "/private/etc/hosts", "/tmp/page.html",
                     "/private/var/folders/aa/bb/T/page.html"] {
            let file = URL(fileURLWithPath: path)
            let allowed = WKWebView.readAccess(for: file, home: home)
            XCTAssertTrue(file.path.hasPrefix(allowed.path + "/"), "\(file.path) not under \(allowed.path)")
        }
    }

    func testWideFoldersReadOnlyTheFile() throws {
        let inHome = home.appendingPathComponent("page.html")
        XCTAssertEqual(WKWebView.readAccess(for: inHome, home: home).path, inHome.path)

        let withQuery = try XCTUnwrap(URL(string: inHome.absoluteString + "?a=1#sec"))
        XCTAssertEqual(WKWebView.readAccess(for: withQuery, home: home).path, inHome.path)
        XCTAssertNil(WKWebView.readAccess(for: withQuery, home: home).query)

        for path in ["/page.html", "/Volumes/Disk/page.html"] {
            let file = URL(fileURLWithPath: path)
            XCTAssertEqual(WKWebView.readAccess(for: file, home: home).path, file.path)
        }
    }
}
