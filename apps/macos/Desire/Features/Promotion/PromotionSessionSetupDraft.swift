import Foundation

/// Form state only; never persisted as a browser identity or approval.
struct PromotionSessionSetupDraft {
    var composerURL: String
    var selector: String
    var attribute: String
    var identity: String
}
