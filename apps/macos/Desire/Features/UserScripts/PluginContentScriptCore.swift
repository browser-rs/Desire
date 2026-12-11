import Foundation

/// content script 的注入计划与 dispatcher 生成（v0.9.16 ①-2，Foundation-only）。
///
/// 旧实现把所有 `content_scripts` 合并成一份、页面 finish 后只注主框架；
/// 这里按块保留 matches/exclude/run_at/all_frames，并生成在 documentStart/
/// documentEnd 执行的 dispatcher——iframe 的 URL 在注入时才知道，必须让脚本
/// 自己按 `location.href` 判断。
nonisolated enum PluginContentScriptCore {
    /// 某个阶段要注入的块（已按主框架/all_frames 过滤）。
    static func plan(_ scripts: [ExtensionManifestCore.ContentScript],
                     url: String,
                     isMainFrame: Bool,
                     phase: ExtensionManifestCore.ContentScript.RunAt)
        -> [ExtensionManifestCore.ContentScript] {
        scripts.filter { script in
            guard script.runAt == phase else { return false }
            if !isMainFrame && !script.allFrames { return false }
            guard script.matches.contains(where: {
                ExtensionManifestCore.matches(url: url, pattern: $0)
            }) else { return false }
            return !ExtensionManifestCore.isExcluded(
                url: url, patterns: script.excludeMatches)
        }
    }

    struct LegacyInjection: Equatable, Sendable {
        var script: ExtensionManifestCore.ContentScript
        var js: String
        var css: String
    }

    /// 旧包（合并字段）迁移成一个块；run_at 旧值直接映射。旧字段是**代码**
    /// 不是路径，所以单独带回 js/css 源码，安装器原样保留。
    static func legacy(urlPatterns: [String], excludePatterns: [String],
                       runAt: RunAt, js: String, css: String) -> LegacyInjection? {
        let matches = urlPatterns.isEmpty ? ["*"] : urlPatterns
        guard !js.isEmpty || !css.isEmpty else { return nil }
        let phase: ExtensionManifestCore.ContentScript.RunAt
        switch runAt {
        case .documentStart: phase = .documentStart
        case .documentEnd: phase = .documentEnd
        case .documentIdle: phase = .documentIdle
        }
        let script = ExtensionManifestCore.ContentScript(
            matches: matches, excludeMatches: excludePatterns,
            runAt: phase, allFrames: false, js: [], css: [])
        return LegacyInjection(script: script, js: js, css: css)
    }

    /// JS dispatcher：主框架/all_frames + matches/exclude 守卫，再执行源码。
    /// 源码在 try/catch 里，扩展报错不打断页面脚本。
    static func dispatcherJS(script: ExtensionManifestCore.ContentScript,
                             source: String) -> String {
        let matches = jsonArray(script.matches)
        let excludes = jsonArray(script.excludeMatches)
        let allFrames = script.allFrames ? "true" : "false"
        return """
        (function(){
          if (!\(allFrames) && window.top !== window) return;
          function w(s,p){
            if (p === "<all_urls>") return /^(https?|file):/i.test(s);
            var r = p.replace(/[.+?^${}()|[\\]\\\\]/g, "\\\\$&").replace(/\\*/g, ".*");
            try { return new RegExp("^" + r + "$").test(s); } catch (e) { return false; }
          }
          var u = location.href;
          var matches = \(matches);
          var excludes = \(excludes);
          if (!matches.some(function(p){ return w(u,p); })) return;
          if (excludes.some(function(p){ return w(u,p); })) return;
          try {
        \(source)
          } catch (e) { console.error("[Desire extension] content script failed:", e); }
        })();
        """
    }

    /// CSS dispatcher：命中才插入 `<style>`；documentStart 时 head 可能还没
    /// 出现，挂到 documentElement 也能立即生效。
    static func styleDispatcherJS(script: ExtensionManifestCore.ContentScript,
                                  css: String, pluginID: String) -> String {
        let matches = jsonArray(script.matches)
        let excludes = jsonArray(script.excludeMatches)
        let allFrames = script.allFrames ? "true" : "false"
        let cssJSON = jsonString(css)
        let idJSON = jsonString(pluginID)
        return """
        (function(){
          if (!\(allFrames) && window.top !== window) return;
          function w(s,p){
            if (p === "<all_urls>") return /^(https?|file):/i.test(s);
            var r = p.replace(/[.+?^${}()|[\\]\\\\]/g, "\\\\$&").replace(/\\*/g, ".*");
            try { return new RegExp("^" + r + "$").test(s); } catch (e) { return false; }
          }
          var u = location.href;
          var matches = \(matches);
          var excludes = \(excludes);
          if (!matches.some(function(p){ return w(u,p); })) return;
          if (excludes.some(function(p){ return w(u,p); })) return;
          var style = document.createElement("style");
          style.setAttribute("data-desire-plugin", \(idJSON));
          style.textContent = \(cssJSON);
          (document.head || document.documentElement).appendChild(style);
        })();
        """
    }

    private static func jsonArray(_ values: [String]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: values),
              let text = String(data: data, encoding: .utf8) else { return "[]" }
        return text
    }

    private static func jsonString(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let text = String(data: data, encoding: .utf8),
              text.count >= 2 else { return "\"\"" }
        return String(text.dropFirst().dropLast())
    }
}
