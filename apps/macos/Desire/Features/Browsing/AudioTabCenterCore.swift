//
//  AudioTabCenterCore.swift
//  Desire
//
//  出声标签中心 + 媒体键的判定（v0.8.91 件 6）：哪些标签在出声、媒体键该发给谁、
//  页面里的暂停/恢复脚本。纯逻辑，进 tests/run.sh。
//

import Foundation

nonisolated enum AudioTabCenterCore {

    struct Row: Equatable {
        var id: String
        var title: String
        var lastAccessed: Date
        var isPlaying: Bool
        var isMuted: Bool
    }

    /// 在出声的标签，最近访问的在前（同一时刻按 id 排序，保证稳定）。
    static func audible(_ rows: [Row]) -> [Row] {
        rows.filter(\.isPlaying).sorted {
            if $0.lastAccessed != $1.lastAccessed { return $0.lastAccessed > $1.lastAccessed }
            return $0.id < $1.id
        }
    }

    /// 媒体键的目标：最近一个出声标签；没有出声的 → nil（交给系统，比如控制音乐 App）。
    static func mediaTarget(_ rows: [Row]) -> Row? {
        audible(rows).first
    }

    enum MediaKey: Equatable {
        case playPause, next, previous
    }

    /// 系统定义事件（媒体键）的 data1：高 16 位是键码，低 16 位的高字节 0x0A = 按下。
    /// 只认"按下"——抬起也认的话一次按键会翻转两次。
    static func mediaKey(data1: Int, subtype: Int) -> MediaKey? {
        guard subtype == 8, (data1 & 0xFFFF) >> 8 == 0x0A else { return nil }
        switch (data1 >> 16) & 0xFFFF {
        case 16: return .playPause
        case 17: return .next
        case 18: return .previous
        default: return nil
        }
    }

    /// 暂停页面上所有在播的媒体，返回暂停个数；最后一个被暂停的记在
    /// `window.__desirePausedMedia`，供恢复脚本找回。
    static let pauseScript = """
    (function(){var last=null,n=0;Array.prototype.forEach.call(document.querySelectorAll('video,audio'),\
    function(e){if(!e.paused){e.pause();last=e;n++}});window.__desirePausedMedia=last;return n})()
    """

    /// 播放/暂停切换：有在播的 → 全部暂停；没有 → 恢复上次由这里暂停的那个。
    static let toggleScript = """
    (function(){var playing=Array.prototype.filter.call(document.querySelectorAll('video,audio'),\
    function(e){return !e.paused});\
    if(playing.length){playing.forEach(function(e){e.pause()});\
    window.__desirePausedMedia=playing[playing.length-1];return 'paused'}\
    var t=window.__desirePausedMedia;if(t&&t.paused){t.play().catch(function(){});return 'played'}return 'none'})()
    """
}
