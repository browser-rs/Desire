//
//  SpeakerMenu.swift
//  Desire
//
//  出声标签中心（v0.8.91 件 6）：工具栏上**有标签在出声时才出现**的扬声器菜单——
// 列出出声标签，逐个暂停/静音或跳过去，底部「全部暂停」。不占固定槽位、不改
// 默认布局（0.8.83 的既定约束）：没有声音时这里什么都没有。
//

import AppKit
import SwiftUI
import WebKit

struct SpeakerMenu: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var center: AudioTabCenter
    let actions: Actions

    struct Actions {
        let jump: (Tab) -> Void
        let pause: (Tab) -> Void
        let toggleMute: (Tab) -> Void
        let pauseAll: () -> Void
    }

    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Image(systemName: "speaker.wave.2.fill")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(appAccent)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(String(localized: "Audio is playing"))
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            list
                .appAccent(appAccent)
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(center.audible, id: \.id) { tab in
                SpeakerMenuRow(tab: tab, actions: actions) { isPresented = false }
            }
            Divider()
            Button {
                actions.pauseAll()
                isPresented = false
            } label: {
                Label("Pause All", systemImage: "pause.fill")
            }
            .controlSize(.small)
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .padding(8)
        .frame(minWidth: 280)
    }
}

/// 一行 = 一个出声标签。自己观察 `tab`（嵌套对象的变更不会经外层转发）。
private struct SpeakerMenuRow: View {
    @ObservedObject var tab: Tab
    let actions: SpeakerMenu.Actions
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button {
                actions.jump(tab)
                dismiss()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "waveform")
                        .foregroundStyle(.secondary)
                    Text(tab.displayTitle.isEmpty ? tab.browser.webView.url?.host ?? "" : tab.displayTitle)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .contentShape(Rectangle())
            }
            .help(String(localized: "Go to this tab"))
            Spacer(minLength: 12)
            Button {
                actions.pause(tab)
            } label: {
                Image(systemName: "pause.fill").frame(width: 20, height: 20)
            }
            .help(String(localized: "Pause"))
            Button {
                actions.toggleMute(tab)
            } label: {
                Image(systemName: tab.audioMuted ? "speaker.slash.fill" : "speaker.fill")
                    .frame(width: 20, height: 20)
            }
            .help(String(localized: "Mute / Unmute"))
        }
    }
}
