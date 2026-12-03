import AppKit
import Combine
import SwiftUI
import WebKit

enum DocxViewMode: String, CaseIterable, Identifiable {
    case pages
    case continuous

    var id: Self { self }
    var title: String { self == .pages ? "Страницы" : "Лента" }
}

@MainActor
final class DocxViewerController: ObservableObject {
    enum State: Equatable {
        case loading
        case ready(pageCount: Int)
        case failed(String)
    }

    let url: URL
    @Published private(set) var state: State = .loading
    @Published private(set) var documentData: Data?
    @Published var zoom: Double = 1.0 { didSet { applyZoom() } }
    @Published var viewMode: DocxViewMode = .pages { didSet { applyViewMode() } }
    @Published var isSearchVisible = false {
        didSet { if !isSearchVisible { clearSearch() } }
    }
    @Published var searchQuery = "" { didSet { scheduleSearch() } }
    @Published private(set) var searchMatchCount = 0
    @Published private(set) var currentMatchIndex = 0
    @Published private(set) var isExportingPDF = false
    @Published private(set) var statusNotice: String?

    weak var window: NSWindow?
    weak var webView: WKWebView?
    private let scopedAccess: SecurityScopedResource
    private var loadTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?

    init(url: URL) {
        self.url = url
        self.scopedAccess = SecurityScopedResource(url: url)
        load()
    }

    func load() {
        loadTask?.cancel()
        state = .loading
        documentData = nil
        let targetURL = url
        loadTask = Task { [weak self] in
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    try DocxDocumentLoader.loadValidatedData(from: targetURL)
                }.value
                guard !Task.isCancelled, let self else { return }
                self.documentData = data
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.state = .failed(error.localizedDescription)
            }
        }
    }

    func handleViewerMessage(_ body: Any) {
        guard let dict = body as? [String: Any], let type = dict["type"] as? String else { return }
        switch type {
        case "ready":
            let pages = (dict["pages"] as? NSNumber)?.intValue ?? 1
            state = .ready(pageCount: max(1, pages))
            applyViewMode()
            applyZoom()
        case "error":
            let message = (dict["message"] as? String) ?? "Не удалось отобразить документ DOCX."
            state = .failed(message)
        case "search":
            searchMatchCount = (dict["count"] as? NSNumber)?.intValue ?? 0
            currentMatchIndex = (dict["index"] as? NSNumber)?.intValue ?? 0
        default:
            break
        }
    }

    func zoomIn() { zoom = min(2.5, (zoom + 0.15).roundedToTwoDecimals) }
    func zoomOut() { zoom = max(0.5, (zoom - 0.15).roundedToTwoDecimals) }
    func resetZoom() { zoom = 1.0 }

    func findNext() {
        webView?.evaluateJavaScript("window.noolDocx && window.noolDocx.findNext();")
    }

    func findPrevious() {
        webView?.evaluateJavaScript("window.noolDocx && window.noolDocx.findPrev();")
    }

    func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func printDocument() {
        guard let webView, case .ready = state else { return }
        let printInfo = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        printInfo.isHorizontallyCentered = true
        let operation = webView.printOperation(with: printInfo)
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        if let window {
            operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            operation.run()
        }
    }

    func exportPDF() {
        guard let webView, case .ready = state, !isExportingPDF else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.directoryURL = url.deletingLastPathComponent()
        panel.nameFieldStringValue = url.deletingPathExtension().lastPathComponent + ".pdf"
        panel.prompt = "Сохранить PDF"
        let handleResponse: (NSApplication.ModalResponse) -> Void = { [weak self, weak webView] response in
            guard response == .OK, let destination = panel.url, let self, let webView else { return }
            self.writePDF(from: webView, to: destination)
        }
        if let window {
            panel.beginSheetModal(for: window, completionHandler: handleResponse)
        } else {
            panel.begin(completionHandler: handleResponse)
        }
    }

    func teardown() {
        loadTask?.cancel(); loadTask = nil
        searchTask?.cancel(); searchTask = nil
        noticeTask?.cancel(); noticeTask = nil
        if let webView {
            webView.stopLoading()
            webView.navigationDelegate = nil
            webView.configuration.userContentController.removeScriptMessageHandler(forName: "noolDocx")
        }
        webView = nil
    }

    private func writePDF(from webView: WKWebView, to destination: URL) {
        isExportingPDF = true
        Task { @MainActor [weak self] in
            defer { self?.isExportingPDF = false }
            do {
                let config = WKPDFConfiguration()
                let data = try await webView.pdf(configuration: config)
                try data.write(to: destination, options: .atomic)
                self?.showNotice("PDF сохранён: \(destination.lastPathComponent)")
            } catch {
                self?.showNotice("Не удалось сохранить PDF: \(error.localizedDescription)")
            }
        }
    }

    private func applyZoom() {
        webView?.evaluateJavaScript("window.noolDocx && window.noolDocx.setZoom(\(zoom));")
    }

    private func applyViewMode() {
        webView?.evaluateJavaScript("window.noolDocx && window.noolDocx.setViewMode('\(viewMode.rawValue)');")
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        let query = searchQuery
        searchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self, let webView = self.webView else { return }
            let encoded = Self.jsStringLiteral(query)
            _ = try? await webView.evaluateJavaScript("window.noolDocx && window.noolDocx.search(\(encoded));")
        }
    }

    private func clearSearch() {
        searchTask?.cancel()
        searchQuery = ""
        searchMatchCount = 0
        currentMatchIndex = 0
        webView?.evaluateJavaScript("window.noolDocx && window.noolDocx.clearSearch();")
    }

    private func showNotice(_ text: String) {
        noticeTask?.cancel()
        statusNotice = text
        noticeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.statusNotice = nil
        }
    }

    private static func jsStringLiteral(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let json = String(data: data, encoding: .utf8),
              json.count >= 2 else { return "\"\"" }
        return String(json.dropFirst().dropLast())
    }
}

private extension Double {
    var roundedToTwoDecimals: Double {
        (self * 100).rounded() / 100
    }
}

struct DocxWebViewRepresentable: NSViewRepresentable {
    @ObservedObject var controller: DocxViewerController

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.isElementFullscreenEnabled = false
        let contentController = WKUserContentController()
        contentController.add(context.coordinator, name: "noolDocx")
        config.userContentController = contentController
        config.setURLSchemeHandler(context.coordinator.schemeHandler, forURLScheme: "nool-docx")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        controller.webView = webView
        if let data = controller.documentData {
            context.coordinator.load(data: data, into: webView)
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if let data = controller.documentData {
            context.coordinator.load(data: data, into: webView)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        private weak var controller: DocxViewerController?
        let schemeHandler = DocxSchemeHandler()
        private var hasLoadedOnce = false

        init(controller: DocxViewerController) {
            self.controller = controller
        }

        func load(data: Data, into webView: WKWebView) {
            guard !hasLoadedOnce else { return }
            hasLoadedOnce = true
            schemeHandler.documentData = data
            guard let entryURL = URL(string: "nool-docx://app/docx-viewer.html") else { return }
            webView.load(URLRequest(url: entryURL))
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "noolDocx" else { return }
            MainActor.assumeIsolated {
                controller?.handleViewerMessage(message.body)
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            MainActor.assumeIsolated {
                controller?.handleViewerMessage(["type": "error", "message": error.localizedDescription])
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            MainActor.assumeIsolated {
                controller?.handleViewerMessage(["type": "error", "message": error.localizedDescription])
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            if url.scheme == "nool-docx" || url.absoluteString == "about:blank" {
                decisionHandler(.allow)
                return
            }
            if navigationAction.navigationType == .linkActivated,
               let scheme = url.scheme?.lowercased(),
               ["http", "https", "mailto"].contains(scheme) {
                NSWorkspace.shared.open(url)
            }
            decisionHandler(.cancel)
        }
    }
}

final class DocxSchemeHandler: NSObject, WKURLSchemeHandler {
    var documentData: Data?

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url, url.scheme == "nool-docx" else {
            urlSchemeTask.didFailWithError(DocxViewerError.missingViewerResources)
            return
        }
        let path = url.path
        let payload: (Data, String)? = switch path {
        case "/docx-viewer.html":
            DocxDocumentLoader.resourceData(named: "docx-viewer", extension: "html").map { ($0, "text/html; charset=utf-8") }
        case "/jszip.min.js":
            DocxDocumentLoader.resourceData(named: "jszip.min", extension: "js").map { ($0, "application/javascript; charset=utf-8") }
        case "/docx-preview.min.js":
            DocxDocumentLoader.resourceData(named: "docx-preview.min", extension: "js").map { ($0, "application/javascript; charset=utf-8") }
        case "/document.docx":
            documentData.map { ($0, "application/vnd.openxmlformats-officedocument.wordprocessingml.document") }
        default:
            nil
        }

        guard let (data, mimeType) = payload,
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: 200,
                  httpVersion: "HTTP/1.1",
                  headerFields: [
                      "Content-Type": mimeType,
                      "Content-Length": String(data.count),
                      "Cache-Control": "no-store"
                  ]
              ) else {
            urlSchemeTask.didFailWithError(DocxViewerError.missingViewerResources)
            return
        }
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}
}
