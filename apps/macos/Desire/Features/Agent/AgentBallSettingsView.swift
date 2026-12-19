import SwiftUI

/// 设置 →「悬浮球」独立子页（v6）：球体外观 / 触盘功能 / 触盘样式 / 交互
/// 四组，全部即时生效（AppStorage/UserDefaults 直达，覆盖层观察即跟随）。
struct AgentBallSettingsView: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject private var ball = AgentBallPanel.shared
    @AppStorage(AgentBallPanel.sizeKey, store: AppPrefs.defaults) private var ballSize: Double = 52
    @AppStorage(AgentBallPanel.opacityKey, store: AppPrefs.defaults) private var ballOpacity: Double = 1.0
    @AppStorage(AgentBallPanel.idleStyleKey, store: AppPrefs.defaults) private var idleStyle: String = "ring"
    @AppStorage(AgentBallPanel.hubScaleKey, store: AppPrefs.defaults) private var hubScale: Double = 1.0
    @AppStorage(AgentBallPanel.hubAnimationKey, store: AppPrefs.defaults) private var hubAnimation: Bool = true
    @AppStorage(AgentBallPanel.doubleClickVoiceKey, store: AppPrefs.defaults) private var doubleClickVoice: Bool = true
    /// 重置操作的轻确认（按钮文字短暂变化，不弹窗）。
    @State private var slotsResetFlash = false
    @State private var positionResetFlash = false

    var body: some View {
        // SettingsContainer：720pt 限宽居中 + 统一边距/顶对齐（与其他设置
        // 子页一致——此前自拟 ScrollView+padding，间距风格与全页脱节）。
        SettingsContainer {
            openModeSection
            appearanceSection
            hubActionsSection
            hubStyleSection
            interactionSection
        }
    }

    // MARK: - 打开形式

    private var openModeSection: some View {
        SettingsSection(
            title: String(localized: "Open Mode"),
            subtitle: String(localized: "What a single tap on the floating ball opens. Long-press always opens the full actions hub; drag, drop and double-click shortcuts stay unchanged."),
            icon: "hand.tap"
        ) {
            VStack(spacing: 0) {
                ForEach(BallOpenMode.allCases) { mode in
                    openModeRow(mode)
                    if mode != BallOpenMode.allCases.last {
                        SettingsRowDivider()
                    }
                }
            }
        }
    }

    private func openModeRow(_ mode: BallOpenMode) -> some View {
        let selected = ball.openMode == mode
        return Button {
            ball.setOpenMode(mode)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: mode.icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(selected ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(mode.displayName)
                        .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                        .foregroundStyle(.primary)
                    Text(mode.subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(selected ? AnyShapeStyle(appAccent) : AnyShapeStyle(.tertiary))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(mode.displayName))
        .accessibilityIdentifier("ball.openMode.\(mode.rawValue)")
    }

    // MARK: - 球体外观

    private var appearanceSection: some View {
        SettingsSection(
            title: String(localized: "Ball"),
            subtitle: String(localized: "How the idle ball looks on the window edge."),
            icon: "circle.circle"
        ) {
            VStack(spacing: 0) {
                SettingsRow(
                    String(localized: "Show Floating Ball"),
                    subtitle: String(localized: "Off hides the ball in all browser windows. On shows it on the active window's edge.")
                ) {
                    Toggle("", isOn: Binding(
                        get: { ball.isEnabled },
                        set: { ball.setEnabled($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
                SettingsRowDivider()
                SettingsRow(
                    String(localized: "Ball Size"),
                    subtitle: String(localized: "Applies immediately; position snaps stay the same.")
                ) {
                    Picker("", selection: $ballSize) {
                        Text(String(localized: "Small")).tag(44.0)
                        Text(String(localized: "Medium")).tag(52.0)
                        Text(String(localized: "Large")).tag(60.0)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 90)
                }
                SettingsRowDivider()
                SettingsRow(
                    String(localized: "Opacity"),
                    subtitle: String(localized: "Lower the opacity to keep the ball visible but unobtrusive. Hit area stays the same.")
                ) {
                    HStack(spacing: 8) {
                        Slider(value: $ballOpacity, in: 0.4...1.0, step: 0.05)
                            .frame(width: 150)
                        Text("\(Int(ballOpacity * 100))%")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 38, alignment: .trailing)
                    }
                }
                SettingsRowDivider()
                SettingsRow(
                    String(localized: "Idle Style"),
                    subtitle: String(localized: "Target ring is the AssistiveTouch-style idle mark; Agent icon makes the AI entry obvious at a glance.")
                ) {
                    Picker("", selection: $idleStyle) {
                        Text(String(localized: "Target Ring")).tag("ring")
                        Text(String(localized: "Agent Icon")).tag("icon")
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 110)
                }
                SettingsRowDivider()
                SettingsRow(
                    String(localized: "Position"),
                    subtitle: String(localized: "Drag the ball to move it. Reset snaps it back to the middle of the left edge.")
                ) {
                    Button {
                        ball.resetPosition()
                        positionResetFlash = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.4))
                            positionResetFlash = false
                        }
                    } label: {
                        Text(positionResetFlash
                             ? String(localized: "Reset ✓")
                             : String(localized: "Reset Position"))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: - 触盘功能

    private var hubActionsSection: some View {
        SettingsSection(
            title: String(localized: "Hub Actions"),
            subtitle: String(localized: "The top four rows form the ball's 2×2 main hub; the rest live behind \"⌄ All\". Reorder freely — the hub grid follows your order."),
            icon: "square.grid.2x2"
        ) {
            VStack(spacing: 0) {
                SettingsRow(
                    String(localized: "Main Hub (2×2)"),
                    subtitle: String(localized: "The first four in the list below.")
                ) {
                    mainHubPreview
                }
                SettingsRowDivider()
                // 全能力排序表（v7 顺序表模型）：前 4 = 主盘 2×2，其余 =
                // ⌄ 全览的展示顺序。↑↓ 整体 move，主盘成员随位置变化。
                ForEach(Array(ball.slots.enumerated()), id: \.offset) { index, _ in
                    capabilityRow(index)
                    if index < ball.slots.count - 1 {
                        SettingsRowDivider()
                    }
                }
                SettingsRowDivider()
                SettingsRow(
                    String(localized: "Custom Prompt"),
                    subtitle: String(localized: "Sent as a new agent turn when the Custom Prompt hub slot is tapped.")
                ) {
                    TextField(String(localized: "e.g. Summarize this page and give me three takeaways"), text: $ball.customPrompt)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 200)
                }
                SettingsRowDivider()
                SettingsRow(
                    String(localized: "Reset Order"),
                    subtitle: String(localized: "Restore the default order: Agent Chat, Voice, Summarize Page, Whiteboard first.")
                ) {
                    Button {
                        ball.resetSlots()
                        slotsResetFlash = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.4))
                            slotsResetFlash = false
                        }
                    } label: {
                        Text(slotsResetFlash
                             ? String(localized: "Reset ✓")
                             : String(localized: "Reset Order"))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    /// 主盘 2×2 缩略预览（随排序实时变化）。
    private var mainHubPreview: some View {
        VStack(spacing: 5) {
            ForEach(Array(0..<2), id: \.self) { row in
                HStack(spacing: 5) {
                    ForEach(Array(0..<2), id: \.self) { col in
                        mainHubTile(index: row * 2 + col)
                    }
                }
            }
        }
        .padding(4)
    }

    /// 预览单格（拆出：嵌套 ForEach + 三元整体表达式 type-check 超时）。
    private func mainHubTile(index: Int) -> some View {
        let capability = ball.slots.indices.contains(index) ? ball.slots[index] : BallCapability.conversation
        return VStack(spacing: 2) {
            Image(systemName: capability.icon)
                .font(.system(size: 11, weight: .medium))
            Text(capability.displayName)
                .font(.system(size: 7.5))
                .lineLimit(1)
        }
        .frame(width: 64, height: 34)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(appAccent.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(appAccent.opacity(0.35), lineWidth: 1)
        )
    }

    /// 排序行：主盘徽标（1-4）+ 图标 + 名称 + ↑↓ 移动。
    private func capabilityRow(_ index: Int) -> some View {
        let capability = ball.slots[index]
        let isMain = index < 4
        return HStack(spacing: 10) {
            Text(index < 4 ? String(format: String(localized: "Main %lld"), index + 1) : "\(index + 1)")
                .font(.system(size: 10, weight: isMain ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(isMain ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
                .frame(width: 52, alignment: .leading)
            Image(systemName: capability.icon)
                .font(.system(size: 12))
                .foregroundStyle(isMain ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
                .frame(width: 18)
            Text(capability.displayName)
                .font(.system(size: 12.5))
            // 「⌄ 全部」按簇分组（v0.8.91 件 11）：标出这一行落在哪个簇；簇内顺序 = 本表顺序。
            Text(capability.cluster.name)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(.quaternary))
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                Button {
                    ball.moveCapability(from: index, to: index - 1)
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                }
                .disabled(index == 0)
                .buttonStyle(.plain)
                .foregroundStyle(index == 0 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))

                Button {
                    ball.moveCapability(from: index, to: index + 2)
                } label: {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                }
                .disabled(index >= ball.slots.count - 1)
                .buttonStyle(.plain)
                .foregroundStyle(index >= ball.slots.count - 1 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }

    // MARK: - 触盘样式

    private var hubStyleSection: some View {
        SettingsSection(
            title: String(localized: "Hub Style"),
            subtitle: String(localized: "How the expanded hub looks and moves."),
            icon: "paintpalette"
        ) {
            VStack(spacing: 0) {
                SettingsRow(
                    String(localized: "Hub Size"),
                    subtitle: String(localized: "Scales the expanded hub and its buttons. Standard matches the V3 prototype.")
                ) {
                    Picker("", selection: $hubScale) {
                        Text(String(localized: "Compact")).tag(0.86)
                        Text(String(localized: "Standard")).tag(1.0)
                        Text(String(localized: "Roomy")).tag(1.14)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 110)
                }
                SettingsRowDivider()
                SettingsRow(
                    String(localized: "Expand Animation"),
                    subtitle: String(localized: "Bloom-in, staggered buttons and the opening sheen. Off = the hub appears instantly.")
                ) {
                    Toggle("", isOn: $hubAnimation)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
        }
    }

    // MARK: - 交互

    private var interactionSection: some View {
        SettingsSection(
            title: String(localized: "Interaction"),
            subtitle: String(localized: "Gestures on the ball itself."),
            icon: "hand.tap"
        ) {
            SettingsRow(
                String(localized: "Double-Click Starts Voice"),
                subtitle: String(localized: "Double-clicking the ball jumps straight into voice input. Off = double-click counts as two regular clicks.")
            ) {
                Toggle("", isOn: $doubleClickVoice)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
        }
    }
}
