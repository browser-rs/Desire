import AppKit
import Combine
import Foundation
import NaturalLanguage
import WebKit

/// 页面语言检测（v0.8.87 起只做这件事）：旧 Google 挂件路径已移除，
/// 整页翻译走 `SystemPageTranslationService`（端上）或 BilingualReadingService（AI）。
@MainActor
class TranslationService: ObservableObject {
    @Published var sourceLanguage: Locale.Language?
    @Published var error: String?

    func detectLanguage(webView: WKWebView) async {
        do {
            let text: String = try await withCheckedThrowingContinuation { continuation in
                webView.evaluateJavaScript("document.body.innerText.substring(0, 500)") { result, error in
                    if let error { continuation.resume(throwing: error) }
                    else { continuation.resume(returning: result as? String ?? "") }
                }
            }
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(text)
            if let dominant = recognizer.dominantLanguage {
                sourceLanguage = Locale.Language(identifier: dominant.rawValue)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

}
