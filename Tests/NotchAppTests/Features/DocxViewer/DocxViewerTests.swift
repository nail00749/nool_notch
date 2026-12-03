import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import NotchApp

final class DocxViewerTests: XCTestCase {
    func testBundledOfflineViewerResourcesExist() {
        XCTAssertNotNil(DocxDocumentLoader.resourceData(named: "docx-viewer", extension: "html"))
        XCTAssertNotNil(DocxDocumentLoader.resourceData(named: "jszip.min", extension: "js"))
        XCTAssertNotNil(DocxDocumentLoader.resourceData(named: "docx-preview.min", extension: "js"))
    }

    func testLoaderValidatesRealDocxAndRejectsInvalidInputs() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DocxViewerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let validURL = dir.appendingPathComponent("report.docx")
        try makeSampleDocx(text: "Привет NooL DOCX Viewer", at: validURL)

        let data = try DocxDocumentLoader.loadValidatedData(from: validURL)
        XCTAssertGreaterThan(data.count, 100)

        let badExtension = dir.appendingPathComponent("note.txt")
        try Data("hello".utf8).write(to: badExtension)
        XCTAssertThrowsError(try DocxDocumentLoader.loadValidatedData(from: badExtension)) { error in
            XCTAssertEqual(error as? DocxViewerError, .unsupportedFile)
        }

        let corrupted = dir.appendingPathComponent("broken.docx")
        try Data("not a zip".utf8).write(to: corrupted)
        XCTAssertThrowsError(try DocxDocumentLoader.loadValidatedData(from: corrupted)) { error in
            XCTAssertEqual(error as? DocxViewerError, .invalidArchive)
        }

        let symlink = dir.appendingPathComponent("link.docx")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: validURL)
        XCTAssertThrowsError(try DocxDocumentLoader.loadValidatedData(from: symlink)) { error in
            XCTAssertEqual(error as? DocxViewerError, .unreadable)
        }
    }

    @MainActor
    func testOfflineWebViewRendersSampleDocxAndFindsText() throws {
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DocxRenderTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let sampleURL = dir.appendingPathComponent("contract.docx")
        try makeSampleDocx(text: "Договор поставки №42 для проверки форматирования.", at: sampleURL)

        let controller = DocxViewerController(url: sampleURL)
        let host = NSHostingView(rootView: DocxViewerView(controller: controller))
        let window = NSWindow(
            contentRect: NSRect(x: -2000, y: -2000, width: 720, height: 560),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        host.layoutSubtreeIfNeeded()
        defer {
            controller.teardown()
            window.contentView = nil
            window.orderOut(nil)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }

        // Wait up to 8 seconds for WKWebView + docx-preview to finish rendering offline.
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            if case .ready = controller.state { break }
            if case let .failed(msg) = controller.state {
                XCTFail("DOCX viewer failed: \(msg)")
                break
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }

        if case let .ready(pages) = controller.state {
            XCTAssertGreaterThanOrEqual(pages, 1)
        } else {
            XCTFail("Expected .ready state, got \(controller.state)")
        }

        controller.isSearchVisible = true
        controller.searchQuery = "Договор"
        let searchDeadline = Date().addingTimeInterval(3)
        while Date() < searchDeadline && controller.searchMatchCount == 0 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertEqual(controller.searchMatchCount, 1)
        XCTAssertEqual(controller.currentMatchIndex, 1)
    }

    private func makeSampleDocx(text: String, at url: URL) throws {
        let attributed = NSAttributedString(
            string: text,
            attributes: [.font: NSFont.systemFont(ofSize: 14)]
        )
        let data = try attributed.data(
            from: NSRange(location: 0, length: attributed.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]
        )
        try data.write(to: url)
    }
}
