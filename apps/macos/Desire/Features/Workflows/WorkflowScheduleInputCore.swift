import CryptoKit
import Foundation

/// 定时工作流非敏感输入配置与预检（v0.9.48 W-20，Foundation-only 进 harness）。
nonisolated enum WorkflowScheduleInputCore {
    enum Failure: Error, Equatable, Sendable {
        case sensitiveSteps
        case sensitiveInputForbidden(String)
        case unknownInput(String)
        case missingRequired(String)
        case invalidInput(String)
        case tooManyInputs
        case needsReview

        var code: String {
            switch self {
            case .sensitiveSteps: return "sensitive-steps"
            case .sensitiveInputForbidden: return "sensitive-input-forbidden"
            case .unknownInput: return "unknown-input"
            case .missingRequired: return "missing-required-input"
            case .invalidInput: return "invalid-input"
            case .tooManyInputs: return "too-many-inputs"
            case .needsReview: return "needs-review"
            }
        }

        var message: String {
            switch self {
            case .sensitiveSteps: return String(localized: "This workflow has sensitive steps — scheduled runs can't fill values.")
            case .sensitiveInputForbidden(let name): return String(localized: "Sensitive input cannot be used in a scheduled run: \(name)")
            case .unknownInput(let name): return String(localized: "Unknown workflow input: \(name)")
            case .missingRequired(let name): return String(localized: "Missing required workflow input: \(name)")
            case .invalidInput(let name): return String(localized: "Invalid value for workflow input: \(name)")
            case .tooManyInputs: return String(localized: "Too many workflow inputs.")
            case .needsReview: return String(localized: "Workflow inputs changed since this schedule was saved — review and save the schedule again.")
            }
        }
    }

    struct Preflight {
        var ready: Bool
        var inputs: [String: String]
        var failure: Failure?
    }

    static func signature(for workflow: Workflow) -> String {
        let inputs = (workflow.inputs ?? []).map { input in
            let type = WorkflowInputsCore.effectiveType(of: input)
            return [input.name, type, input.required ? "required" : "", input.sensitive ? "sensitive" : "",
                    input.defaultValue ?? "", input.choices?.joined(separator: ",") ?? "",
                    input.minimum.map { String($0) } ?? "", input.maximum.map { String($0) } ?? ""]
                .joined(separator: "|")
        }.sorted().joined(separator: "\n")
        let hasSensitive = workflow.steps.contains(where: { $0.sensitive })
        let raw = "v1\n\(hasSensitive ? "sensitive-step" : "no-sensitive-step")\n\(inputs)"
        return SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func normalizedOverrides(_ workflow: Workflow, overrides: [String: String]?) -> Result<[String: String], Failure> {
        let provided = overrides ?? [:]
        let declared = Dictionary(uniqueKeysWithValues: (workflow.inputs ?? []).map { ($0.name, $0) })
        guard declared.count <= WorkflowInputsCore.maxInputs else { return .failure(.tooManyInputs) }
        for key in provided.keys.sorted() {
            guard let input = declared[key] else { return .failure(.unknownInput(key)) }
            if input.sensitive { return .failure(.sensitiveInputForbidden(key)) }
        }
        let cleaned = provided.filter { !$0.value.isEmpty }
        // Preserve explicitly empty optional values by letting resolveInputs apply defaults.
        return resolve(workflow: workflow, overrides: cleaned)
    }

    static func resolve(workflow: Workflow, overrides: [String: String]) -> Result<[String: String], Failure> {
        if workflow.steps.contains(where: { $0.sensitive }) { return .failure(.sensitiveSteps) }
        let declared = Dictionary(uniqueKeysWithValues: (workflow.inputs ?? []).map { ($0.name, $0) })
        for key in overrides.keys.sorted() {
            guard let input = declared[key] else { return .failure(.unknownInput(key)) }
            if input.sensitive { return .failure(.sensitiveInputForbidden(key)) }
        }
        switch WorkflowInputsCore.resolveInputs(inputs: workflow.inputs, provided: overrides) {
        case .failure(let failure):
            let name = failure.inputName ?? ""
            switch failure {
            case .tooManyInputs: return .failure(.tooManyInputs)
            case .missingRequiredInput: return .failure(.missingRequired(name))
            case .unknownInput: return .failure(.unknownInput(name))
            default: return .failure(.invalidInput(name))
            }
        case .success(let values): return .success(values)
        }
    }

    static func preflight(workflow: Workflow, savedSignature: String?,
                          savedInputs: [String: String]?) -> Preflight {
        if workflow.steps.contains(where: { $0.sensitive }) {
            return Preflight(ready: false, inputs: [:], failure: .sensitiveSteps)
        }
        if let savedSignature, savedSignature != signature(for: workflow) {
            return Preflight(ready: false, inputs: [:], failure: .needsReview)
        }
        switch normalizedOverrides(workflow, overrides: savedInputs) {
        case .failure(let failure):
            return Preflight(ready: false, inputs: [:], failure: failure)
        case .success(let values):
            return Preflight(ready: true, inputs: values, failure: nil)
        }
    }
}
