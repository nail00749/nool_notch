import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers
import WebKit

enum DataViewMode: String, CaseIterable, Identifiable, Sendable {
    case swagger
    case tree
    case table
    case code

    var id: Self { self }
    var title: String {
        switch self {
        case .swagger: "Swagger"
        case .tree: "Дерево"
        case .table: "Таблица"
        case .code: "Код"
        }
    }
}

@MainActor
final class DataViewerController: ObservableObject {
    enum State: Equatable {
        case loading
        case ready(summary: String)
        case failed(String)
    }

    @Published private(set) var title: String
    @Published private(set) var sourceURL: URL?
    @Published private(set) var remoteURL: URL?
    @Published private(set) var format: DataDocumentFormat = .json
    @Published private(set) var isOpenAPI = false
    @Published private(set) var state: State = .loading
    @Published private(set) var payload: DataDocumentPayload?
    @Published private(set) var payloadVersion = UUID()
    @Published private(set) var availableModes: [DataViewMode] = [.tree, .code]
    @Published var viewMode: DataViewMode = .tree { didSet { applyViewMode() } }
    @Published var zoom: Double = 1.0 { didSet { applyZoom() } }
    @Published var isSearchVisible = false {
        didSet { if !isSearchVisible { clearSearch() } }
    }
    @Published var searchQuery = "" { didSet { scheduleSearch() } }
    @Published private(set) var searchMatchCount = 0
    @Published private(set) var currentMatchIndex = 0
    @Published private(set) var statusNotice: String?
    @Published var isURLPromptVisible = false
    @Published var urlPromptText = ""

    weak var window: NSWindow?
    weak var webView: WKWebView?
    private var scopedAccess: SecurityScopedResource?
    private var loadTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var requestTasks: [String: Task<Void, Never>] = [:]

    init(url: URL) {
        self.title = url.lastPathComponent
        self.sourceURL = url
        self.scopedAccess = SecurityScopedResource(url: url)
        loadFile(url)
    }

    init(clipboardText: String) {
        self.title = "Буфер обмена"
        loadText(clipboardText, title: "Буфер обмена")
    }

    func loadFile(_ url: URL) {
        loadTask?.cancel()
        scopedAccess = SecurityScopedResource(url: url)
        sourceURL = url
        remoteURL = nil
        title = url.lastPathComponent
        window?.title = url.lastPathComponent
        state = .loading
        payload = nil
        loadTask = Task { [weak self] in
            do {
                let loaded = try await Task.detached(priority: .userInitiated) {
                    try DataDocumentLoader.load(from: url)
                }.value
                guard !Task.isCancelled, let self else { return }
                self.applyLoaded(loaded)
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.state = .failed(error.localizedDescription)
            }
        }
    }

    func loadText(_ text: String, title: String = "Буфер обмена") {
        loadTask?.cancel()
        scopedAccess = nil
        sourceURL = nil
        remoteURL = nil
        self.title = title
        window?.title = title
        state = .loading
        payload = nil
        do {
            let loaded = try DataDocumentLoader.loadFromText(text, title: title)
            applyLoaded(loaded)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func pasteFromClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showNotice("В буфере обмена нет текста.")
            return
        }
        loadText(text, title: "Буфер обмена")
        showNotice("Загружено из буфера обмена")
    }

    func loadRemoteURL(_ raw: String) {
        loadTask?.cancel()
        isURLPromptVisible = false
        scopedAccess = nil
        sourceURL = nil
        title = raw
        state = .loading
        payload = nil
        loadTask = Task { [weak self] in
            do {
                let loaded = try await DataDocumentLoader.loadFromRemoteURL(raw)
                guard !Task.isCancelled, let self else { return }
                self.applyLoaded(loaded)
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.state = .failed(error.localizedDescription)
            }
        }
    }

    func openFileDialog() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = DataDocumentLoader.supportedExtensions.compactMap { UTType(filenameExtension: $0) }
        let handle: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.loadFile(url)
        }
        if let window {
            panel.beginSheetModal(for: window, completionHandler: handle)
        } else {
            panel.begin(completionHandler: handle)
        }
    }

    func handleViewerMessage(_ body: Any) {
        guard let dict = body as? [String: Any], let type = dict["type"] as? String else { return }
        switch type {
        case "ready":
            if let rawModes = dict["modes"] as? [String] {
                let mapped = rawModes.compactMap(DataViewMode.init(rawValue:))
                if !mapped.isEmpty { availableModes = mapped }
            }
            if let def = dict["defaultMode"] as? String, let mode = DataViewMode(rawValue: def) {
                viewMode = mode
            }
            if let openAPI = dict["isOpenAPI"] as? Bool {
                isOpenAPI = openAPI
            }
            let summary = (dict["summary"] as? String) ?? format.displayName
            state = .ready(summary: summary)
            applyZoom()
        case "error":
            let message = (dict["message"] as? String) ?? "Не удалось отобразить данные."
            state = .failed(message)
        case "search":
            searchMatchCount = (dict["count"] as? NSNumber)?.intValue ?? 0
            currentMatchIndex = (dict["index"] as? NSNumber)?.intValue ?? 0
        case "copy":
            if let text = dict["text"] as? String {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                let notice = (dict["notice"] as? String) ?? "Скопировано в буфер"
                showNotice(notice)
            }
        case "httpRequest":
            handleHTTPRequest(dict)
        case "cancelHttpRequest":
            if let requestID = dict["requestId"] as? String {
                requestTasks[requestID]?.cancel()
                requestTasks.removeValue(forKey: requestID)
            }
        default:
            break
        }
    }

    func zoomIn() { zoom = min(2.0, ((zoom + 0.15) * 100).rounded() / 100) }
    func zoomOut() { zoom = max(0.7, ((zoom - 0.15) * 100).rounded() / 100) }
    func resetZoom() { zoom = 1.0 }
    func expandAll() { webView?.evaluateJavaScript("window.noolData && window.noolData.expandAll();") }
    func collapseAll() { webView?.evaluateJavaScript("window.noolData && window.noolData.collapseAll();") }
    func copyFormatted() { webView?.evaluateJavaScript("window.noolData && window.noolData.copyFormatted();") }
    func findNext() { webView?.evaluateJavaScript("window.noolData && window.noolData.findNext();") }
    func findPrevious() { webView?.evaluateJavaScript("window.noolData && window.noolData.findPrev();") }

    func revealInFinder() {
        guard let sourceURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([sourceURL])
    }

    func teardown() {
        loadTask?.cancel(); loadTask = nil
        searchTask?.cancel(); searchTask = nil
        noticeTask?.cancel(); noticeTask = nil
        requestTasks.values.forEach { $0.cancel() }
        requestTasks.removeAll()
        if let webView {
            webView.stopLoading()
            webView.navigationDelegate = nil
            webView.configuration.userContentController.removeScriptMessageHandler(forName: "noolData")
        }
        webView = nil
    }

    private func handleHTTPRequest(_ dict: [String: Any]) {
        guard let requestID = dict["requestId"] as? String,
              let method = dict["method"] as? String,
              let urlString = dict["url"] as? String else { return }
        let headers = (dict["headers"] as? [String: String]) ?? [:]
        let body = dict["body"] as? String
        let request = SwaggerHTTPRequest(
            requestID: requestID,
            method: method,
            urlString: urlString,
            headers: headers,
            body: body
        )
        requestTasks[requestID]?.cancel()
        requestTasks[requestID] = Task { [weak self] in
            let response = await DataSwaggerRequestExecutor.execute(request)
            guard let self else { return }
            self.requestTasks.removeValue(forKey: requestID)
            guard let jsonData = try? JSONSerialization.data(withJSONObject: response.toJSONObject()),
                  let jsonString = String(data: jsonData, encoding: .utf8) else { return }
            _ = try? await self.webView?.evaluateJavaScript("window.noolData && window.noolData.receiveHttpResponse(\(jsonString));")
        }
    }

    private func applyLoaded(_ loaded: DataDocumentPayload) {
        title = loaded.title
        window?.title = loaded.title
        sourceURL = loaded.sourceURL
        remoteURL = loaded.remoteURL
        format = loaded.format
        isOpenAPI = loaded.isOpenAPI
        payload = loaded
        payloadVersion = UUID()
    }

    private func applyZoom() {
        webView?.evaluateJavaScript("window.noolData && window.noolData.setZoom(\(zoom));")
    }

    private func applyViewMode() {
        webView?.evaluateJavaScript("window.noolData && window.noolData.setMode('\(viewMode.rawValue)');")
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        let query = searchQuery
        searchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self, let webView = self.webView else { return }
            let encoded = Self.jsStringLiteral(query)
            _ = try? await webView.evaluateJavaScript("window.noolData && window.noolData.search(\(encoded));")
        }
    }

    private func clearSearch() {
        searchTask?.cancel()
        searchQuery = ""
        searchMatchCount = 0
        currentMatchIndex = 0
        webView?.evaluateJavaScript("window.noolData && window.noolData.clearSearch();")
    }

    private func showNotice(_ text: String) {
        noticeTask?.cancel()
        statusNotice = text
        noticeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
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

struct DataWebViewRepresentable: NSViewRepresentable {
    @ObservedObject var controller: DataViewerController

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.isElementFullscreenEnabled = false
        let contentController = WKUserContentController()
        contentController.add(context.coordinator, name: "noolData")
        config.userContentController = contentController
        config.setURLSchemeHandler(context.coordinator.schemeHandler, forURLScheme: "nool-data")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        controller.webView = webView
        if let payload = controller.payload {
            context.coordinator.load(payload: payload, version: controller.payloadVersion, into: webView)
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if let payload = controller.payload {
            context.coordinator.load(payload: payload, version: controller.payloadVersion, into: webView)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        private weak var controller: DataViewerController?
        let schemeHandler = DataSchemeHandler()
        private var loadedVersion: UUID?

        init(controller: DataViewerController) {
            self.controller = controller
        }

        func load(payload: DataDocumentPayload, version: UUID, into webView: WKWebView) {
            guard loadedVersion != version else { return }
            loadedVersion = version
            let jsonObject: [String: Any] = [
                "format": payload.format.rawValue,
                "isOpenAPI": payload.isOpenAPI,
                "text": payload.text
            ]
            schemeHandler.documentJSON = try? JSONSerialization.data(withJSONObject: jsonObject)
            guard let entryURL = URL(string: "nool-data://app/data-viewer.html?v=\(version.uuidString)") else { return }
            webView.load(URLRequest(url: entryURL))
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "noolData" else { return }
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
            if url.scheme == "nool-data" || url.absoluteString == "about:blank" {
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

final class DataSchemeHandler: NSObject, WKURLSchemeHandler {
    var documentJSON: Data?

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url, url.scheme == "nool-data" else {
            urlSchemeTask.didFailWithError(DataViewerError.missingViewerResources)
            return
        }
        let payload: (Data, String)? = switch url.path {
        case "/data-viewer.html":
            DataDocumentLoader.resourceData(named: "data-viewer", extension: "html").map { ($0, "text/html; charset=utf-8") }
        case "/yaml-parser.js":
            DataDocumentLoader.resourceData(named: "yaml-parser", extension: "js").map { ($0, "application/javascript; charset=utf-8") }
        case "/swagger-renderer.js":
            DataDocumentLoader.resourceData(named: "swagger-renderer", extension: "js").map { ($0, "application/javascript; charset=utf-8") }
        case "/data-viewer.js":
            DataDocumentLoader.resourceData(named: "data-viewer", extension: "js").map { ($0, "application/javascript; charset=utf-8") }
        case "/document.json":
            documentJSON.map { ($0, "application/json; charset=utf-8") }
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
            urlSchemeTask.didFailWithError(DataViewerError.missingViewerResources)
            return
        }
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}
}
