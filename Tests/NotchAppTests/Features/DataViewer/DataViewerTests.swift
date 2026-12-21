import AppKit
import SwiftUI
import XCTest
@testable import NotchApp

final class DataViewerTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataViewerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testSupportsStructuredDataExtensions() {
        for ext in ["json", "yaml", "yml", "xml", "toml", "csv", "tsv", "ndjson", "jsonl", "swagger", "openapi"] {
            XCTAssertTrue(DataDocumentLoader.supports(url: tempDir.appendingPathComponent("sample.\(ext)")), "Expected support for .\(ext)")
        }
        XCTAssertFalse(DataDocumentLoader.supports(url: tempDir.appendingPathComponent("document.docx")))
        XCTAssertFalse(DataDocumentLoader.supports(url: URL(string: "https://example.com/spec.json")!))
    }

    func testOpenAPIAndSwaggerDetection() throws {
        let oas3JSON = """
        {
          "openapi": "3.0.3",
          "info": { "title": "Petstore", "version": "1.0.0" },
          "paths": {}
        }
        """
        let oas3File = tempDir.appendingPathComponent("petstore.json")
        try Data(oas3JSON.utf8).write(to: oas3File)
        let loadedJSON = try DataDocumentLoader.load(from: oas3File)
        XCTAssertEqual(loadedJSON.format, .json)
        XCTAssertTrue(loadedJSON.isOpenAPI)

        let swaggerYAML = """
        swagger: "2.0"
        info:
          title: Legacy API
          version: "1.0"
        paths: {}
        """
        let yamlFile = tempDir.appendingPathComponent("api.yaml")
        try Data(swaggerYAML.utf8).write(to: yamlFile)
        let loadedYAML = try DataDocumentLoader.load(from: yamlFile)
        XCTAssertEqual(loadedYAML.format, .yaml)
        XCTAssertTrue(loadedYAML.isOpenAPI)

        let plainJSON = tempDir.appendingPathComponent("config.json")
        try Data(#"{"name": "nool", "enabled": true}"#.utf8).write(to: plainJSON)
        let loadedPlain = try DataDocumentLoader.load(from: plainJSON)
        XCTAssertEqual(loadedPlain.format, .json)
        XCTAssertFalse(loadedPlain.isOpenAPI)
    }

    func testValidationRejectsEmptyUnsupportedAndSymlink() throws {
        let empty = tempDir.appendingPathComponent("empty.json")
        try Data().write(to: empty)
        XCTAssertThrowsError(try DataDocumentLoader.load(from: empty)) { error in
            XCTAssertEqual(error as? DataViewerError, .emptyContent)
        }

        let unsupported = tempDir.appendingPathComponent("note.txt")
        try Data("hello".utf8).write(to: unsupported)
        XCTAssertThrowsError(try DataDocumentLoader.load(from: unsupported)) { error in
            XCTAssertEqual(error as? DataViewerError, .unsupportedFile)
        }

        let realFile = tempDir.appendingPathComponent("real.json")
        try Data(#"{"ok":true}"#.utf8).write(to: realFile)
        let link = tempDir.appendingPathComponent("link.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: realFile)
        XCTAssertThrowsError(try DataDocumentLoader.load(from: link)) { error in
            XCTAssertEqual(error as? DataViewerError, .unreadable)
        }
    }

    func testInferFormatFromClipboardText() throws {
        XCTAssertEqual(try DataDocumentLoader.loadFromText(#"{"a":1}"#).format, .json)
        XCTAssertEqual(try DataDocumentLoader.loadFromText("<root><item/></root>").format, .xml)
        XCTAssertEqual(try DataDocumentLoader.loadFromText("[package]\nname = \"demo\"").format, .toml)
        XCTAssertEqual(try DataDocumentLoader.loadFromText("a,b,c\n1,2,3").format, .csv)
        XCTAssertEqual(try DataDocumentLoader.loadFromText("a\tb\n1\t2").format, .tsv)
        XCTAssertEqual(try DataDocumentLoader.loadFromText("openapi: 3.1.0\ninfo:\n  title: Test").isOpenAPI, true)
    }

    func testBundledViewerResourcesExist() {
        XCTAssertNotNil(DataDocumentLoader.resourceData(named: "data-viewer", extension: "html"))
        XCTAssertNotNil(DataDocumentLoader.resourceData(named: "data-viewer", extension: "js"))
        XCTAssertNotNil(DataDocumentLoader.resourceData(named: "yaml-parser", extension: "js"))
        XCTAssertNotNil(DataDocumentLoader.resourceData(named: "swagger-renderer", extension: "js"))
    }

    @MainActor
    func testControllerAndViewSmokeTest() throws {
        let sample = tempDir.appendingPathComponent("sample.json")
        try Data(#"{"hello":"world"}"#.utf8).write(to: sample)
        let controller = DataViewerController(url: sample)
        let host = NSHostingView(rootView: DataViewerView(controller: controller))
        host.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        host.layoutSubtreeIfNeeded()
        controller.teardown()
    }

    func testSwaggerRequestExecutorBuildsAndValidatesRequests() throws {
        let valid = SwaggerHTTPRequest(
            requestID: "req-1",
            method: "post",
            urlString: "https://api.example.com/v1/items?limit=10",
            headers: ["Authorization": "Bearer secret", "X-Test": "1"],
            body: #"{"name":"widget"}"#
        )
        let built = try DataSwaggerRequestExecutor.buildURLRequest(from: valid)
        XCTAssertEqual(built.httpMethod, "POST")
        XCTAssertEqual(built.url?.absoluteString, "https://api.example.com/v1/items?limit=10")
        XCTAssertEqual(built.value(forHTTPHeaderField: "Authorization"), "Bearer secret")
        XCTAssertEqual(built.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(built.httpBody, Data(#"{"name":"widget"}"#.utf8))

        let badScheme = SwaggerHTTPRequest(
            requestID: "req-2",
            method: "GET",
            urlString: "file:///etc/passwd",
            headers: [:],
            body: nil
        )
        XCTAssertThrowsError(try DataSwaggerRequestExecutor.buildURLRequest(from: badScheme))

        let badMethod = SwaggerHTTPRequest(
            requestID: "req-3",
            method: "TRACE",
            urlString: "https://api.example.com",
            headers: [:],
            body: nil
        )
        XCTAssertThrowsError(try DataSwaggerRequestExecutor.buildURLRequest(from: badMethod))
    }
}
