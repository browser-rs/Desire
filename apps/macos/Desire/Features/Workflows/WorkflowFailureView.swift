import SwiftUI

/// 工作流失败分类的本地化说明（v0.9.31 F-02）。
nonisolated enum WorkflowFailureText {
    nonisolated static func label(_ code: WorkflowFailureCore.Code) -> String {
        switch code {
        case .invalidInput: return String(localized: "Invalid input")
        case .preconditionUnmet: return String(localized: "Precondition not met")
        case .targetNotFound: return String(localized: "Target not found")
        case .ambiguousTarget: return String(localized: "Ambiguous target")
        case .navigationFailed: return String(localized: "Navigation failed")
        case .assertionFailed: return String(localized: "Assertion failed")
        case .timedOut: return String(localized: "Timed out")
        case .outcomeUnknown: return String(localized: "Outcome unknown")
        case .cancelled: return String(localized: "Cancelled")
        }
    }

    nonisolated static func advice(_ code: WorkflowFailureCore.Code) -> String {
        switch code {
        case .invalidInput: return String(localized: "Fix the input or URL before running again.")
        case .preconditionUnmet: return String(localized: "A precondition or flow control step did not complete.")
        case .targetNotFound: return String(localized: "No matching visible element was found.")
        case .ambiguousTarget: return String(localized: "Multiple visible elements matched — make the target unique before retrying.")
        case .navigationFailed: return String(localized: "Navigation or tab switching failed.")
        case .assertionFailed: return String(localized: "The page did not satisfy the assertion.")
        case .timedOut: return String(localized: "The step timed out.")
        case .outcomeUnknown: return String(localized: "The page action may have run, but its result is not confirmed.")
        case .cancelled: return String(localized: "The run was cancelled.")
        }
    }
}

/// 运行结果与历史共用的失败分类提示。
struct WorkflowFailureNote: View {
    let code: WorkflowFailureCore.Code
    let pageActionAttempted: Bool
    let outcomeKnown: Bool
    let retryable: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: outcomeKnown ? "exclamationmark.triangle.fill" : "questionmark.circle.fill")
                    .font(.system(size: 9))
                Text(WorkflowFailureText.label(code))
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(outcomeKnown ? Color.orange : Color.red)
            Text(WorkflowFailureText.advice(code))
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
            if pageActionAttempted && !outcomeKnown {
                Text(String(localized: "A page action already ran — verify the page outcome before retrying."))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.orange)
            }
            if !retryable {
                Text(String(localized: "Do not retry automatically."))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("workflow.failure.note")
    }
}
