import Foundation

/// 工作流控制流纯逻辑（v0.9.26 ③-1，Foundation-only，进 harness）：编译
/// if/else/repeat 块为跳转表，再以显式状态机驱动回放器。校验和运行时都不碰
/// WebKit/UI：配对、嵌套、次数上限、执行上限统一在这里守。
nonisolated enum WorkflowFlowCore {
    static let maxNesting = 5
    static let maxRepeatCount = 50
    static let executionLimit = 500
    static let maxSteps = 200

    enum Failure: String, Error, Equatable, Sendable {
        case orphanMarker = "control-flow marker outside its block"
        case unmatchedIf = "if / else / endIf are not balanced"
        case unmatchedRepeat = "repeat / endRepeat are not balanced"
        case duplicateElse = "an if block can have at most one else"
        case tooDeep = "control-flow blocks nest at most 5 levels deep"
        case invalidAssertion = "if condition needs a complete assertion"
        case invalidRepeatCount = "repeat count must be between 1 and 50"
        case tooManySteps = "step cap reached"
        case executionLimit = "execution limit exceeded"
    }

    enum FlowFailure: Equatable, Sendable {
        case stepFailed(index: Int)
        case executionLimit
    }

    struct Program: Equatable, Sendable {
        let steps: [Workflow.Step]
        /// ifCondition 条件为假时跳到（then 块之后 / else 块之后 / endIf 之后）。
        let jumps: [Int: Int]
        /// elseBranch 命中时跳到 endIf 之后（条件为真从 then 落进 else 时用）。
        let elseJumps: [Int: Int]
        /// repeatBlock → 对应 endRepeat 下标。
        let repeatEnds: [Int: Int]
    }

    enum Action: Equatable, Sendable {
        case runStep(index: Int)
        case evaluateCondition(index: Int, assertion: Workflow.Assertion, selectors: [String])
        case finish
        case fail(FlowFailure)
    }

    struct Frame: Equatable, Sendable {
        let start: Int
        var remaining: Int
    }

    struct FlowState: Sendable {
        let program: Program
        var pc: Int = 0
        var frames: [Frame] = []
        var executed: Int = 0
        private var lastStep: Int?

        init(program: Program) {
            self.program = program
        }

        mutating func start() -> Action {
            pc = 0
            frames = []
            executed = 0
            return advance()
        }

        mutating func afterCondition(matched: Bool) -> Action {
            guard let index = lastCondition else { return advance() }
            pc = matched ? index + 1 : (program.jumps[index] ?? (index + 1))
            lastCondition = nil
            return advance()
        }

        mutating func afterStep(ok: Bool) -> Action {
            guard let index = lastStep else { return advance() }
            if !ok { return .fail(.stepFailed(index: index)) }
            pc = index + 1
            lastStep = nil
            return advance()
        }

        private var lastCondition: Int?

        /// 内部推进：跳过标记、压/弹循环帧；每次进入一个可执行位置都计入 executed。
        private mutating func advance() -> Action {
            while true {
                guard program.steps.indices.contains(pc) else { return .finish }
                executed += 1
                if executed > executionLimit { return .fail(.executionLimit) }
                let step = program.steps[pc]
                switch step.kind {
                case .ifCondition:
                    guard let assertion = step.assertion else {
                        return .fail(.stepFailed(index: pc))
                    }
                    lastCondition = pc
                    return .evaluateCondition(index: pc, assertion: assertion,
                                              selectors: step.selectors)
                case .elseBranch:
                    pc = program.elseJumps[pc] ?? (pc + 1)
                case .endIf:
                    pc += 1
                case .repeatBlock:
                    frames.append(Frame(start: pc, remaining: step.repeatCount ?? 1))
                    pc += 1
                case .endRepeat:
                    guard let top = frames.last else {
                        pc += 1
                        continue
                    }
                    if top.remaining > 1 {
                        frames[frames.count - 1].remaining = top.remaining - 1
                        pc = top.start + 1
                    } else {
                        frames.removeLast()
                        pc += 1
                    }
                default:
                    lastStep = pc
                    return .runStep(index: pc)
                }
            }
        }
    }

    // MARK: - 编译

    static func compile(steps: [Workflow.Step]) -> Result<Program, Failure> {
        guard steps.count <= maxSteps else { return .failure(.tooManySteps) }
        var jumps: [Int: Int] = [:]
        var elseJumps: [Int: Int] = [:]
        var repeatEnds: [Int: Int] = [:]
        var stack: [FrameKind] = []
        for (index, step) in steps.enumerated() {
            switch step.kind {
            case .ifCondition:
                guard let assertion = step.assertion,
                      WorkflowLogic.isValidAssertion(assertion, selectors: step.selectors) else {
                    return .failure(.invalidAssertion)
                }
                guard stack.count < maxNesting else { return .failure(.tooDeep) }
                stack.append(.ifBlock(ifIndex: index, elseIndex: nil))
            case .elseBranch:
                guard case .ifBlock(let ifIndex, let elseIndex)? = stack.last else {
                    return .failure(.orphanMarker)
                }
                guard elseIndex == nil else { return .failure(.duplicateElse) }
                stack[stack.count - 1] = .ifBlock(ifIndex: ifIndex, elseIndex: index)
            case .endIf:
                guard case .ifBlock(let ifIndex, let elseIndex)? = stack.popLast() else {
                    return .failure(stack.isEmpty ? .orphanMarker : .unmatchedIf)
                }
                if let elseIndex {
                    jumps[ifIndex] = elseIndex + 1
                    elseJumps[elseIndex] = index + 1
                } else {
                    jumps[ifIndex] = index + 1
                }
            case .repeatBlock:
                guard let count = step.repeatCount, (1...maxRepeatCount).contains(count) else {
                    return .failure(.invalidRepeatCount)
                }
                guard stack.count < maxNesting else { return .failure(.tooDeep) }
                stack.append(.repeatBlock(startIndex: index))
            case .endRepeat:
                guard case .repeatBlock(let startIndex)? = stack.popLast() else {
                    return .failure(stack.isEmpty ? .orphanMarker : .unmatchedRepeat)
                }
                repeatEnds[startIndex] = index
            default:
                break
            }
        }
        if let open = stack.last {
            switch open {
            case .ifBlock: return .failure(.unmatchedIf)
            case .repeatBlock: return .failure(.unmatchedRepeat)
            }
        }
        return .success(Program(steps: steps, jumps: jumps, elseJumps: elseJumps,
                                repeatEnds: repeatEnds))
    }

    private enum FrameKind {
        case ifBlock(ifIndex: Int, elseIndex: Int?)
        case repeatBlock(startIndex: Int)
    }

    /// 列表缩进深度（编辑器用）：if/else/endIf 同层；块体 +1；repeat 同层。
    static func depths(of steps: [Workflow.Step]) -> [Int] {
        var depth = 0
        var result: [Int] = []
        result.reserveCapacity(steps.count)
        for step in steps {
            switch step.kind {
            case .ifCondition, .repeatBlock:
                result.append(depth)
                depth += 1
            case .elseBranch:
                result.append(max(0, depth - 1))
            case .endIf, .endRepeat:
                depth = max(0, depth - 1)
                result.append(depth)
            default:
                result.append(depth)
            }
        }
        return result
    }
}
