import Foundation

/// 工作流配置版本历史纯逻辑单测（v0.9.44 W-16）。
/// 由 `tests/main.swift` 的聚合入口调用（本文件不直接改 main.swift）。
func testV0944WorkflowConfigHistory() {
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    let workflowID = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!
    let otherWorkflowID = UUID(uuidString: "22222222-3333-4444-8555-666666666666")!
    let profileID = UUID(uuidString: "33333333-4444-4555-8666-777777777777")!
    let containerID = UUID(uuidString: "44444444-5555-4666-8777-888888888888")!
    let profileID2 = UUID(uuidString: "55555555-6666-4777-8888-999999999999")!
    let containerID2 = UUID(uuidString: "66666666-7777-4888-8999-AAAAAAAAAAAA")!
    let createdAt = base.addingTimeInterval(-86_400)
    let updatedAt = base.addingTimeInterval(-3_600)

    let tokenSentinel = "W16_TOKEN_SENTINEL_9f31"
    let secretSentinel = "W16_SECRET_SENTINEL_7a42"
    let previousExpires = base.addingTimeInterval(3_600)
    let stepValueSentinel = "W16_STEP_VALUE_SENTINEL_5b1c"
    let sensitiveSentinel = "W16_SENSITIVE_SENTINEL_1d9e"
    let sensitiveInputSentinel = "W16_SENSITIVE_INPUT_SENTINEL_3e8f"

    func navigateStep(id: UUID, url: String) -> Workflow.Step {
        Workflow.Step(id: id, kind: .navigate, url: url, note: "open")
    }

    func clickStep(id: UUID, selectors: [String] = ["#more"]) -> Workflow.Step {
        Workflow.Step(id: id, kind: .click, selectors: selectors, note: "click")
    }

    func inputStep(id: UUID, selectors: [String] = ["#email"],
                   value: String? = nil, sensitive: Bool = false) -> Workflow.Step {
        Workflow.Step(id: id, kind: .input, selectors: selectors, value: value,
                      sensitive: sensitive, note: "type")
    }

    func basicWorkflow(id: UUID = UUID(), name: String = "Load more",
                       host: String = "example.com",
                       startURL: String = "https://example.com/orders",
                       steps: [Workflow.Step]? = nil,
                       offerOnVisit: Bool? = false,
                       profileID: UUID? = nil, containerID: UUID? = nil,
                       inputs: [Workflow.Input]? = nil,
                       webhook: Workflow.Webhook? = nil) -> Workflow {
        let step = Workflow.Step(id: UUID(uuidString: "77777777-8888-4999-8AAA-BBBBBBBBBBBB")!,
                                 kind: .click, selectors: ["#more"], note: "click")
        return Workflow(
            id: id, name: name, host: host, startURL: startURL,
            createdAt: createdAt, updatedAt: updatedAt,
            steps: steps ?? [step], offerOnVisit: offerOnVisit,
            profileID: profileID, containerID: containerID,
            inputs: inputs, webhook: webhook)
    }

    func configFailure(_ config: WorkflowConfigHistoryCore.Config,
                       existingNames: [String] = []) -> WorkflowConfigHistoryCore.Failure? {
        WorkflowConfigHistoryCore.validate(
            config: config, workflowID: workflowID,
            existingNames: existingNames, existingWorkflowID: workflowID)
    }

    // MARK: - 常量 / 原因 / 错误码

    check("W-16 限额常量：5 版/工作流、200 全局、256KB 快照",
          WorkflowConfigHistoryCore.maxPerWorkflow == 5
            && WorkflowConfigHistoryCore.maxTotal == 200
            && WorkflowConfigHistoryCore.maxSnapshotBytes == 256 * 1024
            && WorkflowConfigHistoryCore.historyVersion == 1
            && WorkflowConfigHistoryCore.maxSteps == 200)
    eq("W-16 Reason raw 值",
       [WorkflowConfigHistoryCore.Reason.create.rawValue,
        WorkflowConfigHistoryCore.Reason.change.rawValue,
        WorkflowConfigHistoryCore.Reason.beforeRestore.rawValue,
        WorkflowConfigHistoryCore.Reason.restore.rawValue],
       ["create", "change", "before-restore", "restore"])
    eq("W-16 固定 diff 字段顺序",
       WorkflowConfigHistoryCore.changedFieldOrder,
       ["name", "host", "startURL", "steps", "inputs",
        "offerOnVisit", "profileID", "containerID", "webhook"])

    // MARK: - 白名单 Config（不含密钥/敏感值）

    let sensitiveStep = inputStep(id: UUID(uuidString: "88888888-9999-4AAA-8BBB-CCCCCCCCCCCC")!,
                                  selectors: ["#password"],
                                  value: sensitiveSentinel, sensitive: true)
    let valueStep = inputStep(id: UUID(uuidString: "99999999-AAAA-4BBB-8CCC-DDDDDDDDDDDD")!,
                              selectors: ["#email"], value: stepValueSentinel)
    let webhookWorkflow = basicWorkflow(
        id: workflowID, name: "Secure flow", host: "example.com",
        startURL: "https://example.com/orders",
        steps: [navigateStep(id: UUID(uuidString: "AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE")!,
                             url: "https://example.com/orders"),
                valueStep, sensitiveStep],
        offerOnVisit: true, profileID: profileID, containerID: containerID,
        inputs: [
            Workflow.Input(name: "order", defaultValue: stepValueSentinel, required: true),
            Workflow.Input(name: "password", defaultValue: sensitiveInputSentinel,
                           sensitive: true),
        ],
        webhook: Workflow.Webhook(token: tokenSentinel, enabled: true,
                                  signingEnabled: true, requireTimestamp: true,
                                  secretRef: secretSentinel,
                                  previousSecretExpiresAt: previousExpires))
    let whitelistConfig = WorkflowConfigHistoryCore.config(from: webhookWorkflow)
    let whitelistJSON = (try? JSONEncoder().encode(whitelistConfig))
        .flatMap { String(data: $0, encoding: .utf8) } ?? ""
    check("W-16 Config 白名单：不含 webhook token/secretRef/previousSecretExpiresAt",
          whitelistConfig.webhookEnabled == true
            && whitelistConfig.signingEnabled == true
            && whitelistConfig.requireTimestamp == true
            && !whitelistJSON.contains(tokenSentinel)
            && !whitelistJSON.contains(secretSentinel)
            && !whitelistJSON.contains("secretRef")
            && !whitelistJSON.contains("previousSecretExpiresAt")
            && !whitelistJSON.contains("\"token\""),
          whitelistJSON)
    check("W-16 Config 白名单：不含敏感步骤值/敏感输入默认值，保留非敏感配置值",
          !whitelistJSON.contains(sensitiveSentinel)
            && !whitelistJSON.contains(sensitiveInputSentinel)
            && whitelistJSON.contains(stepValueSentinel)
            && whitelistConfig.steps[2].value == nil
            && whitelistConfig.inputs?.first(where: { $0.name == "password" })?.defaultValue == nil
            && whitelistConfig.inputs?.first(where: { $0.name == "order" })?.defaultValue
                == stepValueSentinel)
    check("W-16 Config 白名单：不含运行/录制/时间字段",
          !whitelistJSON.contains("updatedAt")
            && !whitelistJSON.contains("createdAt")
            && !whitelistJSON.contains("runs")
            && !whitelistJSON.contains("isRecording")
            && !whitelistJSON.contains("pendingSteps")
            && !whitelistJSON.contains("secretState")
            && whitelistConfig.offerOnVisit == true
            && whitelistConfig.profileID == profileID
            && whitelistConfig.containerID == containerID)

    // MARK: - Hash

    let configA = WorkflowConfigHistoryCore.config(from: webhookWorkflow)
    let configB = WorkflowConfigHistoryCore.config(from: webhookWorkflow)
    let hashA = WorkflowConfigHistoryCore.contentHash(configA)
    check("W-16 contentHash：稳定 64 位十六进制且同配置同 hash",
          hashA.count == 64 && hashA == WorkflowConfigHistoryCore.contentHash(configB),
          hashA)
    var renamed = configA
    renamed.name = "Renamed flow"
    check("W-16 contentHash：名称变化改变 hash",
          WorkflowConfigHistoryCore.contentHash(renamed) != hashA)
    var webhookFlagChanged = configA
    webhookFlagChanged.signingEnabled = false
    check("W-16 contentHash：webhook 开关变化改变 hash",
          WorkflowConfigHistoryCore.contentHash(webhookFlagChanged) != hashA)
    var tokenOnlyChanged = webhookWorkflow
    tokenOnlyChanged.webhook?.token = "W16_OTHER_TOKEN_SENTINEL"
    check("W-16 contentHash：仅 token 轮换不改变配置 hash",
          WorkflowConfigHistoryCore.contentHash(
            WorkflowConfigHistoryCore.config(from: tokenOnlyChanged)) == hashA)

    // MARK: - Snapshot 构造 / 校验 / 大小

    let snapshotResult = WorkflowConfigHistoryCore.snapshot(
        of: webhookWorkflow, reason: .create, now: base)
    let createdSnapshot: WorkflowConfigHistoryCore.Snapshot?
    switch snapshotResult {
    case .success(let snapshot): createdSnapshot = snapshot
    case .failure: createdSnapshot = nil
    }
    check("W-16 snapshot：字段/摘要/stepCount/hash 与配置一致",
          createdSnapshot?.workflowID == workflowID
            && createdSnapshot?.reason == .create
            && createdSnapshot?.stepCount == 3
            && createdSnapshot?.summary.name == "Secure flow"
            && createdSnapshot?.summary.host == "example.com"
            && createdSnapshot?.summary.stepCount == 3
            && createdSnapshot?.configHash == hashA
            && WorkflowConfigHistoryCore.validateSnapshot(
                createdSnapshot!, workflowID: workflowID) == nil)
    let snapshotJSON = createdSnapshot.flatMap { try? JSONEncoder().encode($0) }
        .flatMap { String(data: $0, encoding: .utf8) } ?? ""
    check("W-16 snapshot 序列化不含密钥与敏感值",
          !snapshotJSON.isEmpty
            && !snapshotJSON.contains(tokenSentinel)
            && !snapshotJSON.contains(secretSentinel)
            && !snapshotJSON.contains(sensitiveSentinel)
            && !snapshotJSON.contains(sensitiveInputSentinel)
            && !snapshotJSON.contains("secretRef"))

    let exactSteps = (0..<200).map { index in
        navigateStep(id: UUID(), url: "https://example.com/\(index)")
    }
    let exactWorkflow = basicWorkflow(id: workflowID, steps: exactSteps)
    let exactSnapshot: WorkflowConfigHistoryCore.Snapshot? = {
        if case .success(let snapshot) = WorkflowConfigHistoryCore.snapshot(
            of: exactWorkflow, reason: .create, now: base) { return snapshot }
        return nil
    }()
    check("W-16 snapshot：200 步通过且 ≤256KB",
          exactSnapshot != nil
            && exactSnapshot?.stepCount == 200
            && WorkflowConfigHistoryCore.validateSnapshot(exactSnapshot!) == nil)
    let tooManyWorkflow = basicWorkflow(
        id: workflowID,
        steps: (0..<201).map { index in
            navigateStep(id: UUID(), url: "https://example.com/\(index)")
        })
    let tooManyFailure: WorkflowConfigHistoryCore.Failure? = {
        if case .failure(let failure) = WorkflowConfigHistoryCore.snapshot(
            of: tooManyWorkflow, reason: .create, now: base) { return failure }
        return nil
    }()
    check("W-16 snapshot：201 步拒绝（invalid-steps）",
          tooManyFailure == .invalidSteps)
    let hugeValueStep = inputStep(id: UUID(), selectors: ["#big"],
                                  value: String(repeating: "x", count: 300_000))
    let tooLargeWorkflow = basicWorkflow(id: workflowID, steps: [hugeValueStep])
    let tooLargeFailure: WorkflowConfigHistoryCore.Failure? = {
        if case .failure(let failure) = WorkflowConfigHistoryCore.snapshot(
            of: tooLargeWorkflow, reason: .create, now: base) { return failure }
        return nil
    }()
    check("W-16 snapshot：超过 256KB 拒绝（snapshot-too-large）",
          tooLargeFailure == .snapshotTooLarge)

    // MARK: - validateSnapshot

    let validSnapshot = createdSnapshot!
    check("W-16 validateSnapshot：workflowID 不匹配拒绝",
          WorkflowConfigHistoryCore.validateSnapshot(
            validSnapshot, workflowID: otherWorkflowID) == .invalidSnapshot)
    var tampered = validSnapshot
    tampered.config.name = "Tampered"
    check("W-16 validateSnapshot：hash 不匹配拒绝",
          WorkflowConfigHistoryCore.validateSnapshot(tampered) == .invalidSnapshot)
    var wrongCount = validSnapshot
    wrongCount.stepCount = 9
    check("W-16 validateSnapshot：stepCount 不匹配拒绝",
          WorkflowConfigHistoryCore.validateSnapshot(wrongCount) == .invalidSnapshot)
    var wrongSummary = validSnapshot
    wrongSummary.summary.host = "other.example.com"
    check("W-16 validateSnapshot：summary 不匹配拒绝",
          WorkflowConfigHistoryCore.validateSnapshot(wrongSummary) == .invalidSnapshot)
    let hugeConfig = WorkflowConfigHistoryCore.Config(
        name: "Huge", host: "example.com", startURL: "https://example.com/",
        steps: [hugeValueStep])
    let hugeSnapshot = WorkflowConfigHistoryCore.Snapshot(
        workflowID: workflowID, capturedAt: base, reason: .change, config: hugeConfig)
    check("W-16 validateSnapshot：超 256KB 返回 snapshot-too-large",
          WorkflowConfigHistoryCore.validateSnapshot(hugeSnapshot) == .snapshotTooLarge)

    // MARK: - record / dedupe / prune / entries

    func snapshot(_ id: UUID = UUID(), workflow: UUID = workflowID,
                  at time: Date = base, reason: WorkflowConfigHistoryCore.Reason = .change,
                  config: WorkflowConfigHistoryCore.Config? = nil)
        -> WorkflowConfigHistoryCore.Snapshot {
        WorkflowConfigHistoryCore.Snapshot(
            id: id, workflowID: workflow, capturedAt: time, reason: reason,
            config: config ?? configA)
    }

    let s0 = snapshot(at: base)
    let s1 = snapshot(at: base.addingTimeInterval(10), config: renamed)
    var entries: [WorkflowConfigHistoryCore.Snapshot] = []
    entries = WorkflowConfigHistoryCore.record(s0, into: entries)
    entries = WorkflowConfigHistoryCore.record(s1, into: entries)
    eq("W-16 record：新条目按 capturedAt 倒序",
       entries.map(\.id), [s1.id, s0.id])
    let duplicateChange = snapshot(at: base.addingTimeInterval(20), config: renamed)
    let afterDuplicate = WorkflowConfigHistoryCore.record(duplicateChange, into: entries)
    eq("W-16 record：同 hash 的 change 跳过", afterDuplicate.count, entries.count)
    let beforeRestoreSame = snapshot(at: base.addingTimeInterval(30),
                                     reason: .beforeRestore, config: configA)
    let afterBeforeRestore = WorkflowConfigHistoryCore.record(beforeRestoreSame, into: entries)
    check("W-16 record：before-restore 不因 hash 去重丢弃",
          afterBeforeRestore.count == entries.count + 1
            && afterBeforeRestore.first?.id == beforeRestoreSame.id)
    let restoreSame = snapshot(at: base.addingTimeInterval(40),
                               reason: .restore, config: configA)
    let afterRestoreSame = WorkflowConfigHistoryCore.record(
        restoreSame, into: afterBeforeRestore)
    check("W-16 record：restore 不因 hash 去重丢弃",
          afterRestoreSame.count == afterBeforeRestore.count + 1
            && afterRestoreSame.first?.id == restoreSame.id)
    check("W-16 record：不同 hash 的 change 追加到最前",
          WorkflowConfigHistoryCore.record(
            snapshot(at: base.addingTimeInterval(50), config: renamed),
            into: entries).first?.configHash
            == WorkflowConfigHistoryCore.contentHash(renamed))

    let perWorkflowMany = (0..<7).map { index in
        snapshot(workflow: workflowID, at: base.addingTimeInterval(Double(index) * 10))
    }
    let perWorkflowPruned = WorkflowConfigHistoryCore.prune(perWorkflowMany)
    eq("W-16 prune：每工作流仅保留最新 5 版",
       perWorkflowPruned.count, 5)
    eq("W-16 prune：保留的是最新 5 版",
       Set(perWorkflowPruned.map(\.id)),
       Set(perWorkflowMany.suffix(5).map(\.id)))
    let globalMany = (0..<205).map { index in
        snapshot(workflow: UUID(), at: base.addingTimeInterval(Double(index) * 10))
    }
    let globalPruned = WorkflowConfigHistoryCore.prune(globalMany)
    eq("W-16 prune：全局仅保留最新 200 条",
       globalPruned.count, 200)
    check("W-16 prune：全局保留最新而非最旧",
          globalPruned.first?.id == globalMany.last?.id
            && !globalPruned.contains { $0.id == globalMany.first!.id })
    let limited = WorkflowConfigHistoryCore.entries(
        for: workflowID, in: perWorkflowMany, limit: 2)
    check("W-16 entries：按工作流过滤 + 最新优先 + limit 截断",
          limited.count == 2
            && limited.map(\.id) == [perWorkflowMany.last!.id,
                                     perWorkflowMany[perWorkflowMany.count - 2].id]
            && WorkflowConfigHistoryCore.entries(
                for: otherWorkflowID, in: perWorkflowMany).isEmpty
            && WorkflowConfigHistoryCore.entries(
                for: workflowID, in: perWorkflowMany, limit: 0).isEmpty)

    // MARK: - Diff

    let sharedInputBefore = Workflow.Input(name: "shared", defaultValue: "a", required: true)
    let sharedInputAfter = Workflow.Input(name: "shared", defaultValue: "b", required: false)
    let removedInput = Workflow.Input(name: "removed")
    let addedInput = Workflow.Input(name: "added", type: "number", minimum: 1, maximum: 9)
    let oldStep0 = navigateStep(id: UUID(uuidString: "BBBBBBBB-CCCC-4DDD-8EEE-FFFFFFFFFFFF")!,
                                url: "https://old.example.com/a")
    let oldStep1 = clickStep(id: UUID(uuidString: "CCCCCCCC-DDDD-4EEE-8FFF-AAAAAAAAAAAA")!,
                             selectors: ["#old"])
    let newStep0 = oldStep0
    let newStep1 = clickStep(id: UUID(uuidString: "DDDDDDDD-EEEE-4FFF-8AAA-BBBBBBBBBBBB")!,
                             selectors: ["#new"])
    let newStep2 = inputStep(id: UUID(uuidString: "EEEEEEEE-FFFF-4AAA-8BBB-CCCCCCCCCCCC")!,
                             selectors: ["#extra"], value: "v")
    let diffSnapshotConfig = WorkflowConfigHistoryCore.Config(
        name: "Old name", host: "old.example.com",
        startURL: "https://old.example.com/a",
        steps: [oldStep0, oldStep1], offerOnVisit: false,
        profileID: profileID, containerID: containerID,
        inputs: [sharedInputBefore, removedInput],
        webhookEnabled: false, signingEnabled: nil, requireTimestamp: nil)
    let diffCurrentConfig = WorkflowConfigHistoryCore.Config(
        name: "New name", host: "new.example.com",
        startURL: "https://new.example.com/b",
        steps: [newStep0, newStep1, newStep2], offerOnVisit: true,
        profileID: profileID2, containerID: containerID2,
        inputs: [sharedInputAfter, addedInput],
        webhookEnabled: true, signingEnabled: true, requireTimestamp: true)
    let fullDiff = WorkflowConfigHistoryCore.diff(
        current: diffCurrentConfig, snapshot: diffSnapshotConfig)
    eq("W-16 diff：changedFields 固定顺序",
       fullDiff.changedFields,
       ["name", "host", "startURL", "steps", "inputs",
        "offerOnVisit", "profileID", "containerID", "webhook"])
    check("W-16 diff：步数前后与首个变化步位置/类型（不含值）",
          fullDiff.stepCountBefore == 2
            && fullDiff.stepCountAfter == 3
            && fullDiff.changedStepCount == 2
            && fullDiff.changedStepIndices == [1, 2]
            && fullDiff.firstChangedSteps.count == 2
            && fullDiff.firstChangedSteps[0].index == 1
            && fullDiff.firstChangedSteps[0].beforeKind == "click"
            && fullDiff.firstChangedSteps[0].afterKind == "click"
            && fullDiff.firstChangedSteps[1].beforeKind == nil
            && fullDiff.firstChangedSteps[1].afterKind == "input",
          "\(fullDiff.changedStepIndices) \(fullDiff.firstChangedSteps)")
    check("W-16 diff：输入 added/removed/edited 仅名称",
          fullDiff.inputsAdded == ["added"]
            && fullDiff.inputsRemoved == ["removed"]
            && fullDiff.inputsEdited == ["shared"])
    check("W-16 diff：webhook 标志逐项 before→after",
          fullDiff.webhookChanged
            && fullDiff.webhookFlagChanges.map(\.field)
                == ["enabled", "signingEnabled", "requireTimestamp"]
            && fullDiff.webhookFlagChanges[0].before == false
            && fullDiff.webhookFlagChanges[0].after == true
            && fullDiff.webhookFlagChanges[1].before == nil
            && fullDiff.webhookFlagChanges[1].after == true
            && fullDiff.webhookFlagChanges[2].before == nil
            && fullDiff.webhookFlagChanges[2].after == true)
    let sameDiff = WorkflowConfigHistoryCore.diff(
        current: diffCurrentConfig, snapshot: diffCurrentConfig)
    check("W-16 diff：相同配置无变化",
          sameDiff.changedFields.isEmpty && sameDiff.changedStepCount == 0
            && !sameDiff.webhookChanged && sameDiff.inputsAdded.isEmpty
            && sameDiff.inputsRemoved.isEmpty && sameDiff.inputsEdited.isEmpty)
    var nameOnly = diffCurrentConfig
    nameOnly.name = "Another name"
    let nameOnlyDiff = WorkflowConfigHistoryCore.diff(
        current: nameOnly, snapshot: diffCurrentConfig)
    check("W-16 diff：单字段变化过滤",
          nameOnlyDiff.changedFields == ["name"]
            && nameOnlyDiff.changedStepCount == 0
            && !nameOnlyDiff.webhookChanged)
    let overloadDiff = WorkflowConfigHistoryCore.diff(
        current: webhookWorkflow, snapshot: validSnapshot)
    check("W-16 diff：Workflow/Snapshot 便捷入口",
          overloadDiff.changedFields.isEmpty)

    // MARK: - validate(config:)

    let validConfig = WorkflowConfigHistoryCore.Config(
        name: "Valid flow", host: "example.com", startURL: "https://example.com/",
        steps: [navigateStep(id: UUID(), url: "https://example.com/")])
    check("W-16 validate：合法配置通过", configFailure(validConfig) == nil)
    var emptyName = validConfig
    emptyName.name = "  "
    check("W-16 validate：空名称拒绝", configFailure(emptyName) == .invalidInput)
    var emptyHost = validConfig
    emptyHost.host = ""
    check("W-16 validate：空 host 拒绝", configFailure(emptyHost) == .invalidInput)
    var emptyURL = validConfig
    emptyURL.startURL = "  "
    check("W-16 validate：空 startURL 拒绝", configFailure(emptyURL) == .invalidInput)
    var conflict = validConfig
    conflict.name = "Taken name"
    check("W-16 validate：名称冲突（大小写/空白归一）拒绝",
          configFailure(conflict, existingNames: ["  taken NAME "]) == .nameConflict)
    var noSteps = validConfig
    noSteps.steps = []
    check("W-16 validate：0 步拒绝", configFailure(noSteps) == .invalidSteps)
    var invalidStep = validConfig
    invalidStep.steps = [Workflow.Step(kind: .click, selectors: [])]
    check("W-16 validate：非法步骤拒绝", configFailure(invalidStep) == .invalidSteps)
    var badFlow = validConfig
    badFlow.steps = [Workflow.Step(kind: .endIf)]
    check("W-16 validate：控制流不平衡拒绝（invalid-steps）",
          configFailure(badFlow) == .invalidSteps)
    var badTiming = validConfig
    badTiming.steps = [Workflow.Step(kind: .click, selectors: ["#a"], timeoutSeconds: 5)]
    check("W-16 validate：非法时序拒绝（invalid-steps）",
          configFailure(badTiming) == .invalidSteps)
    var duplicateInputs = validConfig
    duplicateInputs.inputs = [Workflow.Input(name: "a"), Workflow.Input(name: "a")]
    check("W-16 validate：重复输入名拒绝（invalid-inputs）",
          configFailure(duplicateInputs) == .invalidInputs)
    var sensitiveDefault = validConfig
    sensitiveDefault.inputs = [Workflow.Input(name: "pw", defaultValue: "x", sensitive: true)]
    check("W-16 validate：敏感输入带默认值拒绝（invalid-inputs）",
          configFailure(sensitiveDefault) == .invalidInputs)
    var badWebhook = validConfig
    badWebhook.requireTimestamp = true
    badWebhook.signingEnabled = false
    check("W-16 validate：非法 webhook 结构拒绝",
          configFailure(badWebhook) == .invalidWebhook)
    var signedWebhook = validConfig
    signedWebhook.webhookEnabled = true
    signedWebhook.signingEnabled = true
    signedWebhook.requireTimestamp = true
    check("W-16 validate：开启签名 + 时间戳的 webhook 通过",
          configFailure(signedWebhook) == nil)
    var sensitiveWebhook = validConfig
    sensitiveWebhook.steps = [inputStep(id: UUID(), selectors: ["#pw"],
                                        value: nil, sensitive: true)]
    sensitiveWebhook.webhookEnabled = true
    check("W-16 validate：含敏感步骤的启用 webhook 仍通过结构校验（恢复时禁用+警告）",
          configFailure(sensitiveWebhook) == nil)
    var sensitiveValueStep = validConfig
    sensitiveValueStep.steps = [inputStep(id: UUID(), selectors: ["#pw"],
                                          value: "leak", sensitive: true)]
    check("W-16 validate：敏感步骤携带 value 直接拒绝",
          configFailure(sensitiveValueStep) == .invalidSteps)

    // MARK: - applyOutcome（保留 id/createdAt/密钥/运行态）

    let currentWorkflow = basicWorkflow(
        id: workflowID, name: "Current flow", host: "current.example.com",
        startURL: "https://current.example.com/",
        steps: [navigateStep(id: UUID(uuidString: "FFFF0000-1111-4222-8333-444444444444")!,
                             url: "https://current.example.com/")],
        offerOnVisit: false, profileID: profileID2, containerID: containerID2,
        inputs: [Workflow.Input(name: "currentInput")],
        webhook: Workflow.Webhook(token: tokenSentinel, enabled: true,
                                  signingEnabled: true, requireTimestamp: true,
                                  secretRef: secretSentinel,
                                  previousSecretExpiresAt: previousExpires))
    let restoreSensitiveStep = inputStep(
        id: UUID(uuidString: "FFFF1111-1111-4222-8333-444444444444")!,
        selectors: ["#password"], value: "should-be-cleared", sensitive: true)
    let restoreConfig = WorkflowConfigHistoryCore.Config(
        name: "Restored flow", host: "restored.example.com",
        startURL: "https://restored.example.com/",
        steps: [navigateStep(id: UUID(uuidString: "FFFF2222-1111-4222-8333-444444444444")!,
                             url: "https://restored.example.com/"),
                inputStep(id: UUID(uuidString: "FFFF3333-1111-4222-8333-444444444444")!,
                          selectors: ["#email"], value: "alice@example.com")],
        offerOnVisit: true, profileID: profileID, containerID: containerID,
        inputs: [Workflow.Input(name: "order", defaultValue: "42", required: true)],
        webhookEnabled: true, signingEnabled: true, requireTimestamp: false)
    let restoreAt = base.addingTimeInterval(120)
    let outcome = WorkflowConfigHistoryCore.applyOutcome(
        config: restoreConfig, to: currentWorkflow, now: restoreAt)
    let restored = outcome.workflow
    check("W-16 apply：恢复所有配置字段并保留 id/createdAt、更新 updatedAt",
          restored.id == currentWorkflow.id
            && restored.createdAt == currentWorkflow.createdAt
            && restored.updatedAt == restoreAt
            && restored.name == "Restored flow"
            && restored.host == "restored.example.com"
            && restored.startURL == "https://restored.example.com/"
            && restored.steps.count == 2
            && restored.offerOnVisit == true
            && restored.profileID == profileID
            && restored.containerID == containerID
            && restored.inputs?.first?.name == "order"
            && restored.inputs?.first?.defaultValue == "42")
    check("W-16 apply：非敏感步骤值保留",
          restored.steps[1].value == "alice@example.com")
    var sensitiveRestoreConfig = restoreConfig
    sensitiveRestoreConfig.steps = [restoreSensitiveStep]
    sensitiveRestoreConfig.webhookEnabled = false
    sensitiveRestoreConfig.signingEnabled = nil
    sensitiveRestoreConfig.requireTimestamp = nil
    let sensitiveOutcome = WorkflowConfigHistoryCore.applyOutcome(
        config: sensitiveRestoreConfig, to: currentWorkflow, now: restoreAt)
    check("W-16 apply：敏感步骤值被清空",
          sensitiveOutcome.workflow.steps.count == 1
            && sensitiveOutcome.workflow.steps[0].sensitive == true
            && sensitiveOutcome.workflow.steps[0].value == nil
            && sensitiveOutcome.warnings.isEmpty)
    check("W-16 apply：保留当前 webhook token/secretRef/previousSecretExpiresAt 与开关",
          restored.webhook?.token == tokenSentinel
            && restored.webhook?.secretRef == secretSentinel
            && restored.webhook?.previousSecretExpiresAt == previousExpires
            && restored.webhook?.enabled == true
            && restored.webhook?.signingEnabled == true
            && restored.webhook?.requireTimestamp == false
            && outcome.warnings.isEmpty
            && outcome.webhookSecretPreserved == true
            && outcome.webhookDisabled == false,
          "warnings=\(outcome.warnings)")
    let appliedViaSnapshot = WorkflowConfigHistoryCore.apply(
        validSnapshot, to: currentWorkflow, now: restoreAt)
    check("W-16 apply(snapshot)：与配置入口一致",
          appliedViaSnapshot.name == validSnapshot.config.name
            && appliedViaSnapshot.id == currentWorkflow.id
            && appliedViaSnapshot.createdAt == currentWorkflow.createdAt
            && appliedViaSnapshot.updatedAt == restoreAt)

    let unsignedCurrent = basicWorkflow(
        id: workflowID, name: "Unsigned", host: "example.com",
        steps: [navigateStep(id: UUID(), url: "https://example.com/")],
        webhook: Workflow.Webhook(token: tokenSentinel, enabled: true))
    var signedSnapshotConfig = restoreConfig
    signedSnapshotConfig.webhookEnabled = true
    signedSnapshotConfig.signingEnabled = true
    signedSnapshotConfig.requireTimestamp = true
    let missingSecret = WorkflowConfigHistoryCore.applyOutcome(
        config: signedSnapshotConfig, to: unsignedCurrent, now: restoreAt)
    check("W-16 apply：缺当前签名密钥 → webhook-secret-missing + 禁用 webhook",
          missingSecret.warnings.contains("webhook-secret-missing")
            && missingSecret.webhookDisabled == true
            && missingSecret.webhookSecretPreserved == false
            && missingSecret.workflow.webhook?.enabled == false
            && missingSecret.workflow.webhook?.token == tokenSentinel,
          "warnings=\(missingSecret.warnings)")
    let noWebhookCurrent = basicWorkflow(
        id: workflowID, name: "No webhook", host: "example.com",
        steps: [navigateStep(id: UUID(), url: "https://example.com/")])
    let missingAllSecret = WorkflowConfigHistoryCore.applyOutcome(
        config: signedSnapshotConfig, to: noWebhookCurrent, now: restoreAt)
    check("W-16 apply：当前无 webhook 时启用快照 → 警告并禁用",
          missingAllSecret.warnings.contains("webhook-secret-missing")
            && missingAllSecret.webhookDisabled
            && missingAllSecret.workflow.webhook?.enabled == false
            && missingAllSecret.workflow.webhook?.signingEnabled == true)
    var unsignedSnapshotConfig = restoreConfig
    unsignedSnapshotConfig.webhookEnabled = true
    unsignedSnapshotConfig.signingEnabled = nil
    unsignedSnapshotConfig.requireTimestamp = nil
    let unsignedOutcome = WorkflowConfigHistoryCore.applyOutcome(
        config: unsignedSnapshotConfig, to: unsignedCurrent, now: restoreAt)
    check("W-16 apply：无签名 webhook 保留当前 token 并启用",
          unsignedOutcome.warnings.isEmpty
            && unsignedOutcome.webhookSecretPreserved
            && unsignedOutcome.workflow.webhook?.enabled == true
            && unsignedOutcome.workflow.webhook?.token == tokenSentinel)
    var preflightConfig = restoreConfig
    preflightConfig.webhookEnabled = true
    preflightConfig.signingEnabled = nil
    preflightConfig.requireTimestamp = nil
    preflightConfig.steps = [
        inputStep(id: UUID(), selectors: ["#pw"], value: nil, sensitive: true),
    ]
    if let staleToken = currentWorkflow.webhook?.token {
        preflightConfig.steps[0].selectors = ["#pw"]
        let preflightOutcome = WorkflowConfigHistoryCore.applyOutcome(
            config: preflightConfig, to: currentWorkflow, now: restoreAt)
        check("W-16 apply：webhook 预检失败 → webhook-preflight-failed + 禁用",
              preflightOutcome.warnings.contains("webhook-preflight-failed")
                && preflightOutcome.webhookDisabled
                && preflightOutcome.workflow.webhook?.enabled == false
                && preflightOutcome.workflow.webhook?.token == staleToken,
              "warnings=\(preflightOutcome.warnings)")
    }
    var disabledSignedConfig = restoreConfig
    disabledSignedConfig.webhookEnabled = false
    disabledSignedConfig.signingEnabled = true
    disabledSignedConfig.requireTimestamp = nil
    let disabledSigned = WorkflowConfigHistoryCore.applyOutcome(
        config: disabledSignedConfig, to: currentWorkflow, now: restoreAt)
    check("W-16 apply：恢复关闭的已签名 webhook 保留 secretRef 但不启用",
          disabledSigned.warnings.isEmpty
            && disabledSigned.webhookSecretPreserved
            && disabledSigned.workflow.webhook?.enabled == false
            && disabledSigned.workflow.webhook?.signingEnabled == true
            && disabledSigned.workflow.webhook?.secretRef == secretSentinel)
    var noWebhookIntent = restoreConfig
    noWebhookIntent.webhookEnabled = false
    noWebhookIntent.signingEnabled = nil
    noWebhookIntent.requireTimestamp = nil
    let keptDormant = WorkflowConfigHistoryCore.applyOutcome(
        config: noWebhookIntent, to: currentWorkflow, now: restoreAt)
    check("W-16 apply：恢复后不再需要 webhook 时移除 webhook 凭据",
          keptDormant.warnings.isEmpty
            && keptDormant.webhookSecretPreserved == false
            && keptDormant.workflow.webhook == nil)

    // MARK: - Codable 兼容

    let minimalConfigJSON = """
    {"name":"Minimal","host":"example.com","startURL":"https://example.com/","steps":[]}
    """
    let minimalConfig = try? JSONDecoder().decode(
        WorkflowConfigHistoryCore.Config.self,
        from: Data(minimalConfigJSON.utf8))
    check("W-16 Config 解码：缺可选键安全默认 nil/false",
          minimalConfig != nil
            && minimalConfig?.offerOnVisit == nil
            && minimalConfig?.profileID == nil
            && minimalConfig?.containerID == nil
            && minimalConfig?.inputs == nil
            && minimalConfig?.webhookEnabled == false
            && minimalConfig?.signingEnabled == nil
            && minimalConfig?.requireTimestamp == nil)
    let encodedSnapshot = try? JSONEncoder().encode(validSnapshot)
    var snapshotObject = encodedSnapshot.flatMap {
        try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
    } ?? [:]
    snapshotObject.removeValue(forKey: "summary")
    snapshotObject.removeValue(forKey: "stepCount")
    let strippedSnapshot = (try? JSONSerialization.data(withJSONObject: snapshotObject))
        .flatMap { try? JSONDecoder().decode(
            WorkflowConfigHistoryCore.Snapshot.self, from: $0) }
    check("W-16 Snapshot 解码：缺 summary/stepCount 用配置派生",
          strippedSnapshot != nil
            && strippedSnapshot?.stepCount == validSnapshot.config.steps.count
            && strippedSnapshot?.summary.name == validSnapshot.config.name
            && strippedSnapshot?.summary.host == validSnapshot.config.host
            && strippedSnapshot?.summary.stepCount == validSnapshot.config.steps.count)
    let file = WorkflowConfigHistoryCore.HistoryFile(entries: [validSnapshot])
    let fileData = try? JSONEncoder().encode(file)
    let decodedFile = fileData.flatMap {
        try? JSONDecoder().decode(WorkflowConfigHistoryCore.HistoryFile.self, from: $0)
    }
    check("W-16 HistoryFile 往返保留版本与条目",
          decodedFile?.version == WorkflowConfigHistoryCore.historyVersion
            && decodedFile?.entries == [validSnapshot])
    let oldFile = try? JSONDecoder().decode(
        WorkflowConfigHistoryCore.HistoryFile.self,
        from: Data("{\"entries\":[]}".utf8))
    eq("W-16 HistoryFile 缺 version 默认 0（Store 判损坏）", oldFile?.version ?? -1, 0)
}
