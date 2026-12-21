import Foundation

struct SwaggerHTTPRequest: Sendable {
    let requestID: String
    let method: String
    let urlString: String
    let headers: [String: String]
    let body: String?
}

struct SwaggerHTTPResponse: Sendable {
    let requestID: String
    let ok: Bool
    let statusCode: Int?
    let statusText: String
    let elapsedMs: Int
    let byteCount: Int
    let headers: [String: String]
    let body: String
    let errorMessage: String?

    func toJSONObject() -> [String: Any] {
        var dict: [String: Any] = [
            "requestId": requestID,
            "ok": ok,
            "statusText": statusText,
            "elapsedMs": elapsedMs,
            "byteCount": byteCount,
            "headers": headers,
            "body": body
        ]
        if let statusCode { dict["statusCode"] = statusCode }
        if let errorMessage { dict["error"] = errorMessage }
        return dict
    }
}

enum DataSwaggerRequestExecutor {
    static let maxResponseBytes = 10 * 1_024 * 1_024
    static let allowedMethods: Set<String> = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"]

    nonisolated static func buildURLRequest(from request: SwaggerHTTPRequest) throws -> URLRequest {
        let method = request.method.uppercased()
        guard allowedMethods.contains(method) else {
            throw DataViewerError.networkFailure("Неподдерживаемый HTTP-метод: \(method)")
        }
        let trimmed = request.urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host, !host.isEmpty else {
            throw DataViewerError.invalidURL
        }

        var urlRequest = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        urlRequest.httpMethod = method
        for (key, value) in request.headers {
            let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedKey.isEmpty else { continue }
            urlRequest.setValue(value, forHTTPHeaderField: trimmedKey)
        }
        if let body = request.body, !body.isEmpty, method != "GET", method != "HEAD" {
            urlRequest.httpBody = Data(body.utf8)
            if urlRequest.value(forHTTPHeaderField: "Content-Type") == nil {
                urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
        }
        return urlRequest
    }

    nonisolated static func execute(_ request: SwaggerHTTPRequest) async -> SwaggerHTTPResponse {
        let started = ContinuousClock.now
        let urlRequest: URLRequest
        do {
            urlRequest = try buildURLRequest(from: request)
        } catch {
            return SwaggerHTTPResponse(
                requestID: request.requestID,
                ok: false,
                statusCode: nil,
                statusText: "Invalid Request",
                elapsedMs: 0,
                byteCount: 0,
                headers: [:],
                body: "",
                errorMessage: error.localizedDescription
            )
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: urlRequest)
            let elapsed = durationMs(since: started)
            let http = response as? HTTPURLResponse
            let statusCode = http?.statusCode ?? 0
            let statusText = HTTPURLResponse.localizedString(forStatusCode: statusCode).capitalized
            var headers: [String: String] = [:]
            if let rawHeaders = http?.allHeaderFields {
                for (k, v) in rawHeaders {
                    headers[String(describing: k)] = String(describing: v)
                }
            }
            let bodyText: String
            if data.count > maxResponseBytes {
                bodyText = "Ответ слишком большой (\(data.count) байт, лимит \(maxResponseBytes) байт)."
            } else if let utf8 = String(data: data, encoding: .utf8) {
                bodyText = utf8
            } else {
                bodyText = "<Бинарные данные: \(data.count) байт>"
            }
            return SwaggerHTTPResponse(
                requestID: request.requestID,
                ok: (200...299).contains(statusCode),
                statusCode: statusCode,
                statusText: statusText,
                elapsedMs: elapsed,
                byteCount: data.count,
                headers: headers,
                body: bodyText,
                errorMessage: nil
            )
        } catch is CancellationError {
            return SwaggerHTTPResponse(
                requestID: request.requestID,
                ok: false,
                statusCode: nil,
                statusText: "Cancelled",
                elapsedMs: durationMs(since: started),
                byteCount: 0,
                headers: [:],
                body: "",
                errorMessage: "Запрос отменён."
            )
        } catch {
            return SwaggerHTTPResponse(
                requestID: request.requestID,
                ok: false,
                statusCode: nil,
                statusText: "Network Error",
                elapsedMs: durationMs(since: started),
                byteCount: 0,
                headers: [:],
                body: "",
                errorMessage: error.localizedDescription
            )
        }
    }

    private nonisolated static func durationMs(since start: ContinuousClock.Instant) -> Int {
        let d = start.duration(to: .now)
        return max(0, Int(d.components.seconds * 1000 + d.components.attoseconds / 1_000_000_000_000_000))
    }
}
