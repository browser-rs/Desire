import SwiftUI
import Translation

/// 划词就地结果卡（v0.7.25 旗舰）：贴在划词处的流式小卡——解释/翻译/词典
/// 不再绕道 Agent 面板烧回合。状态全在 `SelectionAssistCardModel`，本视图零逻辑。
struct SelectionInPlaceCard: View {
    /// 拖动使用固定命名坐标空间（宿主容器提供），卡片移动时不会自我抵消。
    static let dragCoordinateSpace = "selectionInPlaceCardDrag"

    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var model: SelectionAssistCardModel
    let onClose: () -> Void
    let onCopy: (String) -> Void
    let onSpeak: (String) -> Void
    let onToWhiteboard: (String) -> Void
    let onFindRelated: (String) -> Void
    let onAsk: (String) -> Void
    /// 就地改写（v0.9.4 件 3-1）：应用到原选区 / 撤销这次改写。
    var onApplyRewrite: ((String) -> Void)? = nil
    var onUndoRewrite: (() -> Void)? = nil
    /// 拖动卡片（v0.9.43 反馈）：标题栏作为拖动手柄，宿主负责记录偏移与边界夹紧。
    var onDragChanged: ((CGSize) -> Void)? = nil
    var onDragEnded: ((CGSize) -> Void)? = nil

    private var modeIcon: String {
        switch model.mode {
        case .explain: "text.bubble"
        case .translate: "character.bubble"
        case .dictionary: "character.book.closed"
        case .rewrite: "pencil.and.outline"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                Image(systemName: modeIcon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(appAccent)
                Text(model.mode.title)
                    .font(.footnote.weight(.semibold))
                Text(model.sourceText.prefix(18) + (model.sourceText.count > 18 ? "…" : ""))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                Spacer()
                if model.phase == .streaming {
                    ProgressView()
                        .controlSize(.small)
                }
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 3,
                            coordinateSpace: .named(Self.dragCoordinateSpace))
                    .onChanged { value in onDragChanged?(value.translation) }
                    .onEnded { value in onDragEnded?(value.translation) }
            )
            if model.mode == .rewrite {
                rewriteControls
            }
            Group {
                switch model.phase {
                case .idle:
                    Text("准备中…")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                case .streaming:
                    ScrollView {
                        Text(model.text.isEmpty ? "…" : model.text)
                            .font(.system(size: 12))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 220)
                case .done:
                    ScrollView {
                        Text(model.text)
                            .font(.system(size: 12))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 220)
                case .failed(let message):
                    VStack(alignment: .leading, spacing: 4) {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                        Text("可点「追问」转 Agent 面板处理。")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if model.mode == .rewrite {
                rewriteFooter
            }
            // 固定宽度卡片里一行放不下 6 个动作按钮：用 FlowRow 换行并让每个
            // 标签保持完整宽度，不能靠 HStack 压缩成「本…」「相…」。
            FlowRow(spacing: 6) {
                if model.mode != .rewrite {
                    cardButton("本机翻译", "bolt") { model.runLocal(model.sourceText) }
                }
                if !model.text.isEmpty {
                    cardButton("相关内容", "text.magnifyingglass") { onFindRelated(model.sourceText) }
                    cardButton("复制", "doc.on.doc") { onCopy(model.text) }
                    cardButton("朗读", "speaker.wave.2") { onSpeak(model.text) }
                    cardButton("进白板", "rectangle.on.rectangle") { onToWhiteboard(model.text) }
                }
                cardButton("追问", "wand.and.stars") { onAsk(model.text) }
            }
        }
        .padding(10)
        .frame(width: 340)
        .translationTask(model.localConfiguration) { session in
            await model.runLocalTranslation(session: session)
        }
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(radius: 4)
        )
    }

    /// 改写预设 + 自由要求：换预设/回车都重新预览。
    private var rewriteControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Picker("Rewrite presets", selection: Binding(
                    get: { model.rewritePreset },
                    set: { model.setRewritePreset($0) })) {
                    ForEach(SelectionRewritePreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .controlSize(.small)
                TextField(String(localized: "Extra instruction (optional)"),
                          text: $model.rewriteInstruction)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                    .onSubmit { model.runRewrite(model.sourceText) }
            }
        }
    }

    /// 只在预览完成后出现应用入口；应用后同一位置换成撤销。
    @ViewBuilder
    private var rewriteFooter: some View {
        switch model.applyState {
        case .applied:
            HStack(spacing: 6) {
                Label(String(localized: "Applied to the page"), systemImage: "checkmark.circle.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.green)
                Spacer()
                if let onUndoRewrite {
                    cardButton(String(localized: "Undo"), "arrow.uturn.backward", action: onUndoRewrite)
                }
            }
        case .undone:
            HStack(spacing: 6) {
                Label(String(localized: "Undone"), systemImage: "arrow.uturn.backward.circle")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                if model.phase == .done, let onApplyRewrite {
                    applyButton(onApplyRewrite)
                }
            }
        case .rejected(let reason):
            HStack(spacing: 6) {
                Label(reason, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                Spacer()
            }
        case .idle:
            if model.phase == .done, !model.text.isEmpty, let onApplyRewrite {
                HStack(spacing: 6) {
                    Spacer()
                    applyButton(onApplyRewrite)
                }
            }
        }
    }

    private func applyButton(_ action: @escaping (String) -> Void) -> some View {
        Button {
            action(model.text)
        } label: {
            Label(String(localized: "Apply to page"), systemImage: "arrow.down.doc")
                .font(.system(size: 10.5, weight: .semibold))
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.small)
    }

    private func cardButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 10.5))
                .lineLimit(1)
                .fixedSize()
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}
