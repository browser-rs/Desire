import Foundation

/// 诊断上传纯逻辑（v0.9.11 ⑧-2，Foundation-only）：端点校验 + multipart。
/// 只允许 HTTPS；自动化测试可显式允许 loopback 的 HTTP。
nonisolated enum DiagnosticsUploadCore {
    enum EndpointError: Error, Equatable {
        case empty
        case notHTTPS
        case invalid
    }

    static func endpoint(_ raw: String, allowLoopbackHTTP: Bool = false) -> Result<URL, EndpointError> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              let host = url.host, !host.isEmpty else { return .failure(.invalid) }
        if scheme == "https" { return .success(url) }
        if scheme == "http", allowLoopbackHTTP, isLoopback(host) {
            return .success(url)
        }
        return .failure(.notHTTPS)
    }

    static func isLoopback(_ host: String) -> Bool {
        let value = host.lowercased()
        return value == "localhost" || value == "127.0.0.1" || value == "::1"
    }

    static func multipartBody(boundary: String, archive: Data,
                              filename: String,
                              manifest: [String: String]) -> Data {
        var out = Data()
        func line(_ text: String) {
            out.append(Data(text.utf8))
            out.append(Data("\r\n".utf8))
        }
        line("--\(boundary)")
        line("Content-Disposition: form-data; name=\"manifest\"")
        line("Content-Type: application/json")
        line("")
        let manifestData = (try? JSONSerialization.data(withJSONObject: manifest,
                                                        options: [.sortedKeys])) ?? Data("{}".utf8)
        out.append(manifestData)
        out.append(Data("\r\n".utf8))
        line("--\(boundary)")
        line("Content-Disposition: form-data; name=\"archive\"; filename=\"\(filename)\"")
        line("Content-Type: application/zip")
        line("")
        out.append(archive)
        out.append(Data("\r\n".utf8))
        line("--\(boundary)--")
        return out
    }
}
