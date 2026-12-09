import Foundation

/// 按版本结构化维护的 What's New：每个版本一条记录（新→旧）。
///
/// **发版闸门**（`tests/check-whatsnew.py --require <version>`，由 `scripts/release.sh`
/// 调用）：本次发布的版本号必须有一条记录、且至少 3 条亮点——v0.8.97 漏更过一次
/// （用户更新后看到的还是上一版亮点），现在漏更会让发版直接失败。
/// 结构本身（版本唯一、新→旧、每条 ≥3）由 harness 与同一个脚本校验。
nonisolated enum WhatsNewCatalog {
    struct Highlight: Identifiable {
        let id = UUID()
        let icon: String
        let title: String
        let detail: String
    }

    struct Release: Identifiable {
        let version: String
        let highlights: [Highlight]
        var id: String { version }
    }

    /// 新→旧。新增版本加在最前面，并同步 `versionTag` 不再单独维护。
    static let releases: [Release] = [
        .init(version: "0.9.6", highlights: [
            .init(icon: "tablecells",
                  title: String(localized: "Formulas you can see and change"),
                  detail: String(localized: "The spreadsheet viewer can show the formula behind a cell and write a new one when you start with =. Shared and array formulas stay read-only with a clear message, and PDF forms now accept checkboxes, radio groups and drop-down choices alongside text.")),
            .init(icon: "rectangle.and.pencil.and.ellipsis",
                  title: String(localized: "Forms that remember the previous step"),
                  detail: String(localized: "Values you applied on one page of a multi-step form are offered on the next page, marked “from previous step”. Sensitive fields never carry over, tool suggestions win, and Undo also forgets what that fill remembered.")),
            .init(icon: "bell.badge",
                  title: String(localized: "A watched page can do the work"),
                  detail: String(localized: "Give a page watch an action — a prompt, a job template or a workflow — and choose whether it only suggests or actually runs. The first check builds a baseline, the same content only fires once, and cooldowns, a daily cap, quiet hours and the cost budget all apply before anything runs.")),
            .init(icon: "dollarsign.circle",
                  title: String(localized: "Budgets that actually stop"),
                  detail: String(localized: "Daily and monthly cost budgets now reconcile after every turn and warn once at 80% and 100%. Turn on “Stop at budget” and the next turn stops before spending more; “Continue one turn” allows a single turn, and unpriced models are never blocked.")),
            .init(icon: "film.stack",
                  title: String(localized: "Transitions with sound and shapes that clip"),
                  detail: String(localized: "Cross dissolves take any length from 0.1 to 2 seconds and automatically fade the outgoing and incoming audio so it no longer doubles. ImagePro layers can clip to the layer below, following its shape, mask and transforms wherever it moves.")),
            .init(icon: "character.bubble",
                  title: String(localized: "Reader speaks your chosen language"),
                  detail: String(localized: "Reader translation now offers a target language menu (Follow System, Simplified or Traditional Chinese, English, Japanese) instead of always using the system language. Changing it re-translates, and DPP forms extraction reads live field values while DOCX reading now keeps footnotes, endnotes and hyperlinks.")),
        ]),
        .init(version: "0.9.5", highlights: [
            .init(icon: "checklist",
                  title: String(localized: "Forms you approve before they fill"),
                  detail: String(localized: "previewFormFill reads the page's fields and opens a review window with current and proposed values. Uncheck or edit any row, then Apply; passwords, payment fields and one-time codes stay locked. One undo restores the whole fill, and a field you edited yourself is never overwritten.")),
            .init(icon: "rectangle.on.rectangle",
                  title: String(localized: "Slides are editable, not just readable"),
                  detail: String(localized: "Change title, body and speaker-note text in a .pptx from the presentation viewer or with editDocument. The first run's formatting is kept, group shapes stay read-only, tables and charts are untouched, and layout, theme and images keep their bytes.")),
            .init(icon: "tablecells",
                  title: String(localized: "Large sheets no longer lose their tail"),
                  detail: String(localized: "Saving an edited .xlsx now patches only the cells you changed, so rows beyond the viewer's load limit, formulas, styles and shared strings survive. editDocument can also target any worksheet by name or index.")),
            .init(icon: "pause.circle",
                  title: String(localized: "Pause a long command, keep its place"),
                  detail: String(localized: "Running background commands can be paused and resumed from the Jobs panel or the bridge. The whole process group stops, the timeout clock stops with it, output continues in the same log, and Cancel still works while paused.")),
            .init(icon: "person.crop.rectangle",
                  title: String(localized: "Green screens and crooked photos"),
                  detail: String(localized: "VideoPro gains chroma keying with similarity, softness and spill suppression, previewed and exported through the same compositor. ImagePro gains a four-corner perspective tool with Vision auto-detect; the corrected document becomes the canvas in one undo step.")),
            .init(icon: "doc.on.doc",
                  title: String(localized: "A bookmark library without duplicates"),
                  detail: String(localized: "Find structurally identical bookmarks across the library (or across folders), preview which copy is kept, merge tags and remove the rest with sync tombstones. The merge can be undone once from the panel.")),
        ]),
        .init(version: "0.9.4", highlights: [
            .init(icon: "pencil.and.outline",
                  title: String(localized: "Rewrite it right where it is"),
                  detail: String(localized: "Select text in an editable field or on a page, pick Shorter, More formal, Casual or Polish (or type your own instruction), preview the rewrite, then apply it in place with one-click undo. Passwords, payment fields, one-time codes and read-only targets are refused.")),
            .init(icon: "doc.text.magnifyingglass",
                  title: String(localized: "Word files are editable, not just viewable"),
                  detail: String(localized: "Edit paragraph text in a .docx from the viewer or with editDocument: the first run's formatting, tables, images and headers stay intact, locked content is skipped, and a .docx.bak is written first.")),
            .init(icon: "person.3.sequence",
                  title: String(localized: "A crew you can pick up again"),
                  detail: String(localized: "Crew runs are saved with every task's state, dependencies and usage. After a crash or quit the next launch marks unfinished tasks interrupted and offers Resume, which runs only what was not finished.")),
            .init(icon: "trash.slash",
                  title: String(localized: "Deleted chats get a second chance"),
                  detail: String(localized: "Deleting a conversation moves it to a 30-day Trash instead of destroying it; restore it or empty the trash from the sidebar.")),
            .init(icon: "tablecells",
                  title: String(localized: "Spreadsheets keep their formulas"),
                  detail: String(localized: "Saving an edited sheet now replaces only the cells you changed: formulas, styles and row heights of untouched cells survive, and Excel recalculates on open.")),
            .init(icon: "camera.filters",
                  title: String(localized: "Scopes, path text and scoped site data"),
                  detail: String(localized: "VideoPro's grade inspector gains luma/RGB scopes and a vectorscope, ImagePro can attach text to an ellipse or rounded rectangle, and website data is cleared per profile, container or web app.")),
        ]),
        .init(version: "0.9.3", highlights: [
            .init(icon: "viewfinder.circle",
                  title: String(localized: "The subject stays in frame"),
                  detail: String(localized: "Auto-Reframe samples a clip with Vision and writes position and scale keyframes that keep the subject centered when you switch a horizontal project to 9:16, 1:1 or 16:9 — smoothed, speed-limited, and one undo step.")),
            .init(icon: "person.crop.rectangle",
                  title: String(localized: "Cutouts and masks in one step"),
                  detail: String(localized: "Turn a selection or a subject, color-range or luminance mask into the active layer's mask or a new masked layer, and batch-remove backgrounds from a whole folder to transparent PNG.")),
            .init(icon: "rectangle.on.rectangle",
                  title: String(localized: "Presentations and Markdown, writable"),
                  detail: String(localized: "Export a real .pptx from the agent, the presentation viewer or a whiteboard, and edit Markdown in a workspace with live preview, .bak saves and Word or PDF export.")),
            .init(icon: "archivebox",
                  title: String(localized: "Old conversations still answer"),
                  detail: String(localized: "Search and read turns that automatic compaction moved into the archive, and let the opt-in semantic index include them too.")),
            .init(icon: "person.badge.key",
                  title: String(localized: "Background work uses the right login"),
                  detail: String(localized: "Scheduled workflows, page watches and dataset collection now run in the profile or container they were created under, so the same cookies apply and nothing leaks across profiles.")),
            .init(icon: "arrow.triangle.2.circlepath",
                  title: String(localized: "Smaller upgrades that add up"),
                  detail: String(localized: "DPP adapters can check their recorded source for updates, the packaged extractor reads ODT and EPUB, and xlsx writes replace only the sheets you edited.")),
        ]),
        .init(version: "0.9.2", highlights: [
            .init(icon: "checkmark.seal",
                  title: String(localized: "Jobs that no longer vanish"),
                  detail: String(localized: "A job that finishes while the agent is busy keeps its one chance to report; queued commands start as soon as any kind of dependency finishes, and a restart marks every interrupted job instead of leaving it running forever.")),
            .init(icon: "arrow.down.circle",
                  title: String(localized: "Downloads that tell the truth"),
                  detail: String(localized: "Items waiting for a free slot say Waiting for slot instead of pretending to be paused, Resume All no longer jumps the queue, and the speed-limit menu only appears for transfers that can honor it.")),
            .init(icon: "square.stack.3d.up",
                  title: String(localized: "Tab groups survive a relaunch"),
                  detail: String(localized: "Group membership is saved with stable tab IDs, so groups come back after a restart; closing a tab also removes it from its group.")),
            .init(icon: "puzzlepiece.extension",
                  title: String(localized: "MCP servers you can manage"),
                  detail: String(localized: "Duplicate server names are rejected instead of silently shadowing tools, a server can be edited and reconnected in place, and each keeps a small log of notifications and stderr.")),
            .init(icon: "text.magnifyingglass",
                  title: String(localized: "Long conversations stay searchable"),
                  detail: String(localized: "Find and Markdown export now include turns that compaction moved into the archive, and the capabilities page lists recent approval decisions with a deny-only filter.")),
            .init(icon: "lock.shield",
                  title: String(localized: "The lock tells the truth again"),
                  detail: String(localized: "The mixed-content warning no longer counts links a page never loads (canonical, preconnect, schema.org microdata), so a YouTube video restored after a restart keeps its normal lock.")),
        ]),
        .init(version: "0.9.1", highlights: [
            .init(icon: "text.magnifyingglass",
                  title: String(localized: "Find the sentence, not just the count"),
                  detail: String(localized: "The find bar's other-tabs list now shows the first matching line from each tab (with its context), so you can tell which page has that sentence before switching.")),
            .init(icon: "clock.arrow.circlepath",
                  title: String(localized: "See exactly what a watch changed"),
                  detail: String(localized: "Page watches keep their last 12 changes with added/removed line counts and a short before/after excerpt. Expand a watch in the center, or send one change straight to the Agent.")),
            .init(icon: "gauge.with.dots.needle.33percent",
                  title: String(localized: "Scheduled tasks have a meter"),
                  detail: String(localized: "Every unattended run records the tokens and model it used; each task shows today and 30-day spend with an estimated cost, and a daily token budget can pause it until tomorrow.")),
            .init(icon: "waveform.path.ecg.rectangle",
                  title: String(localized: "Why an event didn't fire"),
                  detail: String(localized: "The DPP inspector now keeps an event decision log — fired, suppressed, debounced, rate-limited, or no delivery target — with a Simulate button to dry-run a site's event setup.")),
            .init(icon: "checklist.checked",
                  title: String(localized: "History and imports, repaired"),
                  detail: String(localized: "Clear Today/Yesterday/This Week/This Month now clears the period named instead of everything older, duplicate merging updates the right profile, Safari bookmarks import every leaf, and memory import works on a fresh library.")),
        ]),
        .init(version: "0.9.0", highlights: [
            .init(icon: "bell.badge.waveform",
                  title: String(localized: "Pages can watch a value for you"),
                  detail: String(localized: "Page-declared events now honor the documented form: text-change events with their own debounce, and numeric thresholds that wake the agent only when a watched price or stock crosses your line.")),
            .init(icon: "pencil.and.outline",
                  title: String(localized: "Breakpoints that rewrite bodies"),
                  detail: String(localized: "A paused request can now have its body replaced — rewrite the request before it leaves, or swap the response the page sees, right from the inspector or through the agent. Chunked forwarding no longer drops bytes.")),
            .init(icon: "hand.raised.fingers.spread",
                  title: String(localized: "Borrowing your model, with permission"),
                  detail: String(localized: "MCP sampling asks every time by default (Allow Once / Allow Always / Deny, a silent 30 seconds means no), and servers you trust with roots can list extra folders you explicitly share.")),
            .init(icon: "person.crop.circle.badge.minus",
                  title: String(localized: "Delete a profile, clean the server too"),
                  detail: String(localized: "Deleting a browsing profile now offers to mark its synced bookmarks, history and quick dials deleted on the server, with a dry-run count first. Other profiles are untouched.")),
            .init(icon: "arrow.triangle.2.circlepath.circle",
                  title: String(localized: "Updates that survive rate limits"),
                  detail: String(localized: "When GitHub rate-limits your network's exit IP, update checks fall back to the releases feed and direct download links instead of claiming a missing asset. Mode badges and file drops onto the tab strip round out the window.")),
        ]),
        .init(version: "0.8.100", highlights: [
            .init(icon: "arrow.up.arrow.down.square",
                  title: String(localized: "See exactly what a request sent"),
                  detail: String(localized: "HTTPS inspection now keeps request headers and bounded request/response bodies (32 KB per side). Expand a row in the network inspector, copy it as cURL, or hand it to the agent with the bodies attached.")),
            .init(icon: "pause.circle",
                  title: String(localized: "Pause a request before it leaves"),
                  detail: String(localized: "Breakpoints hold matching requests until you allow, block or mock them from the inspector — or let the agent decide with its networkBreakpoints tool. Unanswered requests continue after 30 seconds.")),
            .init(icon: "person.2.wave.2",
                  title: String(localized: "MCP servers that talk back"),
                  detail: String(localized: "MCP tools can return images that reach the model's vision, announce tool changes without a reconnect, ask you structured questions, and borrow your model when you enable it. Argument guards can restrict what a tool may do before approval.")),
            .init(icon: "lock.shield",
                  title: String(localized: "WebSockets and authenticated proxies"),
                  detail: String(localized: "WebSocket traffic now travels through HTTPS inspection instead of failing, with byte counts in the inspector. Chained HTTP/SOCKS5 upstreams can authenticate with credentials kept in the Keychain.")),
            .init(icon: "archivebox",
                  title: String(localized: "More of the page, saved"),
                  detail: String(localized: "Save a page's images, styles, scripts, fonts and media with a manifest, download the links that match a pattern, and turn an article into an audio file — all from the agent, into Downloads.")),
        ]),
        .init(version: "0.8.99", highlights: [
            .init(icon: "person.badge.key",
                  title: String(localized: "MCP sign-in, done properly"),
                  detail: String(localized: "Remote MCP servers can sign in with OAuth 2.1: the provider is discovered, the client registers itself, tokens live in the Keychain and refresh silently when they expire. Manual bearer tokens still work as a fallback.")),
            .init(icon: "speedometer",
                  title: String(localized: "Downloads at your pace"),
                  detail: String(localized: "Limit any download to 1 MB/s, 500 KB/s or 100 KB/s from its row menu — applied live and kept across pause and relaunch. Finished downloads can open or reveal themselves in Finder if you ask.")),
            .init(icon: "photo.on.rectangle.angled",
                  title: String(localized: "Pages, pictures and links, saved in bulk"),
                  detail: String(localized: "The agent can save every large image on a page, write the article to a Markdown file, and read several links in one call with per-link timeouts and individual failure notes.")),
            .init(icon: "shield.lefthalf.filled",
                  title: String(localized: "Approval that matches the tool"),
                  detail: String(localized: "MCP tools now follow their own read-only and destructive hints: read-only tools run quietly, safe writes can be remembered, destructive ones still ask every time. Each server has a master approval switch, per-tool toggles and a prompts/resources browser.")),
        ]),
        .init(version: "0.8.98", highlights: [
            .init(icon: "wifi.exclamationmark",
                  title: String(localized: "Network conditions that tell the truth"),
                  detail: String(localized: "Throttling now shares one budget across every connection and both directions, so Slow 3G really is slow instead of multiplying with each parallel request. You can also limit the slowdown to specific hosts.")),
            .init(icon: "lock.shield",
                  title: String(localized: "HTTPS inspection without the breakage"),
                  detail: String(localized: "Inspected connections now reuse one TLS session for many requests, so pages load faster. Sites that pin certificates or use WebSockets can be excluded from inspection, and an unsupported upgrade gets a clear message instead of a silent hang.")),
            .init(icon: "arrow.down.circle",
                  title: String(localized: "Downloads that survive a relaunch"),
                  detail: String(localized: "Pause a download, quit, come back later: it resumes from the exact byte instead of starting over. Finished files carry a SHA-256 you can copy from the row menu.")),
            .init(icon: "list.bullet.rectangle.portrait",
                  title: String(localized: "A window into the traffic"),
                  detail: String(localized: "A new network inspector lists recent URLs, per-host bytes, blocked requests and mocked responses. Filter by host, copy the log as JSON, or stop inspecting a host with one click.")),
        ]),
        .init(version: "0.8.97", highlights: [
            .init(icon: "gearshape.2",
                  title: String(localized: "A faster helper under the hood"),
                  detail: String(localized: "Ranged file reads, recursive directory listing, 7z and tar archives, and document extraction for xlsx, docx and pptx now run through a small bundled helper. Static pages are fetched without opening a tab.")),
            .init(icon: "network",
                  title: String(localized: "Network conditions in the browser"),
                  detail: String(localized: "Slow 3G, Fast 3G, Wi-Fi or a custom rate with latency, host blocking and a per-host traffic ledger. HTTPS inspection can mock responses, rewrite request headers and log URLs, with the CA kept in the Keychain.")),
            .init(icon: "arrow.down.to.line",
                  title: String(localized: "Downloads with a paper trail"),
                  detail: String(localized: "A new download engine fetches files in parallel ranges, pauses and resumes in place, and reports a SHA-256. The agent can set network conditions, add response mocks and read the traffic log.")),
        ]),
        .init(version: "0.8.96", highlights: [
            .init(icon: "macwindow", title: String(localized: "Web apps that behave like apps"),
                  detail: String(localized: "Web app windows can now download files, pick uploads and use camera, microphone and location under your per-site rules. OAuth popups keep window.opener, alert/confirm/prompt work, phishing warnings show up, and each app remembers its window size.")),
            .init(icon: "list.bullet.rectangle", title: String(localized: "Subtitles you can edit"),
                  detail: String(localized: "VideoPro lists every cue: fix text, type in/out points, merge, split, delete, jump. Import into a chosen or new track, export one track or a bilingual SRT.")),
            .init(icon: "character.bubble", title: String(localized: "Translate subtitles on-device"),
                  detail: String(localized: "One click turns the subtitle track into a second, translated track placed above the original — batched, with progress, cancel and a per-cue cache. No model tokens.")),
            .init(icon: "captions.bubble", title: String(localized: "Captions that travel with the video"),
                  detail: String(localized: "Explainer videos now burn the narration captions into the mp4 (and keep the .srt). Transcription reports progress, can be cancelled, and follows every clip's timeline offset.")),
            .init(icon: "externaldrive.badge.checkmark", title: String(localized: "A backup that takes everything"),
                  detail: String(localized: "The unified backup now includes whiteboards, scheduled tasks, skills, RSS subscriptions, form profiles, site settings, permission rules and tab groups. Old backups still import.")),
            .init(icon: "pin", title: String(localized: "Pins, console, apps and privacy"),
                  detail: String(localized: "Pin conversations to the top of the history list. The agent can read console logs, pause downloads, manage web apps and search history semantically. GPC now sends the Sec-GPC header on macOS 27+.")),
        ]),
    ]

    /// 语义化版本比较（0.8.10 > 0.8.9），供"自上次以来"的版本选择与测试使用。
    static func isVersion(_ lhs: String, newerThan rhs: String) -> Bool {
        let left = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let right = rhs.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a > b }
        }
        return false
    }
}
