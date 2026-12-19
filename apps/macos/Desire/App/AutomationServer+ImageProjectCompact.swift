import Foundation

extension AutomationServer {
    private static func imageCompactFailure(_ error: ImageProjectCompactCore.Failure) -> [String: Any] {
        ImageProjectCompactService.failurePayload(error)
    }

    static func imageProjectCompactPreview(_ body: [String: Any]) async -> [String: Any] {
        guard let path = string(body, "path"), !path.isEmpty else {
            return imageCompactFailure(.invalidInput)
        }
        switch await ImageProjectCompactService.preview(path: path) {
        case .failure(let error):
            return imageCompactFailure(error)
        case .success(let data):
            return data.bridgeJSON
        }
    }

    static func imageProjectCompactApply(_ body: [String: Any]) async -> [String: Any] {
        guard let path = string(body, "path"), !path.isEmpty,
              let output = string(body, "output"), !output.isEmpty else {
            return imageCompactFailure(.invalidInput)
        }
        let overwrite = (body["overwrite"] as? Bool) ?? false
        switch await ImageProjectCompactService.apply(
            path: path, output: output, overwrite: overwrite) {
        case .failure(let error):
            return imageCompactFailure(error)
        case .success(let receipt):
            return receipt.bridgeJSON
        }
    }
}
