import AppKit
import Combine
import CryptoKit
import Foundation
import os
import Security
@preconcurrency import UserNotifications

/// Lightweight update check against GitHub Releases (no Sparkle dependency):
/// on launch AND on demand (Settings ▸ manual button), fetch the latest
/// release tag; when it differs from the current one, publish an in-app
/// banner state AND post ONE system notification.
///
/// State is Combine-published so ContentView can render the banner and
/// Settings can report check results without polling.
///
/// 版本判定（v0.8.94）：标签与 `CFBundleShortVersionString` **按数字段比较**
/// （`UpdateVersion`）。此前按"这个标签见过没有"判，重装同版、把更新的开发构建
/// 提示成"降级"、检查一次之后更新入口消失，都是它。发布流水线保证标签 =
/// `v` + `MARKETING_VERSION`。
///
/// Requires the repo to be PUBLIC (unauthenticated API). While the repo is
/// private, api.github.com 404s and this check is a silent no-op — it
/// starts working the moment the repo goes public, no code change needed.
@MainActor
final class UpdateChecker: NSObject, ObservableObject {
    static let shared = UpdateChecker()

    @Published private(set) var latestTag: String?
    @Published private(set) var releasePageURL: URL?
    @Published private(set) var lastCheckResult: CheckResult?

    /// Controls the in-app banner: reset by "跳过此版本" or by visiting.
    @Published var bannerDismissed = false

    // MARK: - 自更新（0.3.8）：下载 zip → SHA256 校验（SHASUMS256.txt
    // 资产）→ 替换 /Applications 里的 bundle → 重启。

    enum InstallState: Equatable {
        case idle
        case downloading
        case installing
        case failed(String)
        case readyToRelaunch
    }

    @Published private(set) var installState: InstallState = .idle
    /// 下载进度（0…1；按 5% 步进更新——UI 转圈/百分比用）。
    @Published private(set) var downloadProgress: Double = 0
    /// 最近一次验签的身份绑定口径（"cert" = 与运行中 app 同一张证书；
    /// "adhoc" = 运行中的是开发构建、只做了完整性校验）。桥 `/update` 用。
    private(set) var lastIdentityBinding: String?

    /// 只有装在 /Applications 的正式包才可自更新（DerivedData 调试包
    /// 替换没有意义且会被 Xcode 覆盖）。
    var canSelfUpdate: Bool {
        // E2E 钩子（defaults write me.siwi.Desire update.allowAnyPath 1）：
        // 放行任意路径——自更新全链在隔离副本上可测（绝不动 /Applications
        // 的正式安装，见 AGENTS 禁令）。生产用户不会设置。
        if AppPrefs.defaults.bool(forKey: "update.allowAnyPath") { return true }
        return Bundle.main.bundleURL.path.hasPrefix("/Applications/")
    }

    /// 先检查再安装（桥 /update/install）：无 release 信息时先跑一次检查。
    func startCheckThenInstall() {
        Task { [weak self] in
            guard let self else { return }
            if latestTag == nil { await check() }
            installNow()
        }
    }

    func installNow() {
        // .failed 可重试（此前 guard 只放行 .failed("")——永假，失败后按钮
        // 永远无声失效）；downloading/installing/readyToRelaunch 中不可重入。
        switch installState {
        case .idle, .failed: break
        default: return
        }
        guard canSelfUpdate else {
            installState = .failed("Move Desire to /Applications to enable in-app updates")
            return
        }
        // 只有"真的有更新"才允许安装：版本比较之后 latestTag 可能指向同版或更旧
        // （E2E 与真实用户都可能走到），那时装下去是重装 / 降级。
        guard case .available = lastCheckResult, let tag = latestTag else {
            installState = .failed(String(localized: "You're up to date"))
            return
        }
        downloadProgress = 0
        installState = .downloading
        Task { await install(tag: tag) }
    }

    private func install(tag: String) async {
        do {
            Self.log.info("update install: begin tag=\(tag, privacy: .public) self=\(Bundle.main.bundleURL.path, privacy: .public)")
            // 1) 取 release 资产清单（重新拉，带 assets）。
            var req = URLRequest(url: Self.apiURL)
            req.timeoutInterval = 15
            req.setValue("Desire-update", forHTTPHeaderField: "User-Agent")
            let (metaData, _) = try await URLSession.shared.data(for: req)
            guard let meta = (try? JSONSerialization.jsonObject(with: metaData)) as? [String: Any],
                  let assets = meta["assets"] as? [[String: Any]] else {
                throw UpdateError.noAssets
            }
            // 资产名一并取出——SHASUMS 匹配用**资产名**而非 URL 尾段
            //（镜像/短链的 URL 尾段与资产名不一致时旧写法静默 noChecksum）。
            // 架构（v0.8.94）：此前写死 `macos-arm64`，Intel 包每版都发、应用内
            // 却报"没有 macOS zip 资产"——按当前运行架构选。
            let zipAsset = assets.compactMap { a -> (name: String, url: String)? in
                guard let name = a["name"] as? String, name.hasSuffix(".zip"),
                      name.contains(Self.assetArchToken),
                      let url = a["browser_download_url"] as? String else { return nil }
                return (name, url)
            }.first
            let zipURL = zipAsset?.url
            let shasumURL = assets.compactMap { a -> String? in
                guard let name = a["name"] as? String, name == "SHASUMS256.txt",
                      let url = a["browser_download_url"] as? String else { return nil }
                return url
            }.first
            guard let zipURL, let shasumURL else { throw UpdateError.noAssets }

            // 2) 下载 SHASUMS256.txt 并取 zip 对应哈希。
            let (sumData, _) = try await URLSession.shared.data(for: URLRequest(url: URL(string: shasumURL)!))
            let sums = String(data: sumData, encoding: .utf8) ?? ""
            let zipName = zipAsset?.name ?? (zipURL as NSString).lastPathComponent
            let expectedHash = sums.split(separator: "\n")
                .first(where: { $0.contains(zipName) })?
                .split(separator: " ").first.map(String.init)
            guard let expectedHash, expectedHash.count == 64 else { throw UpdateError.noChecksum }
            Self.log.info("update install: assets resolved \(zipName, privacy: .public)")

            // 3) 下载 zip：**URLSession.download 落盘**（URL 系统内部高效传输，
            // 进度按落盘字节数轮询）——旧实现逐字节 `for try await byte` 喂
            // SHA256，几十 MB = 千万次 async 迭代，慢到像"无法下载"。
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("desire-update-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            // 装完 / 失败都要清：此前每次应用内更新都在临时目录留下整包
            // （本机 12-01 那次留的 53MB 一天多没清）。
            defer { try? FileManager.default.removeItem(at: tmp) }
            let zipPath = tmp.appendingPathComponent("update.zip")
            Self.log.info("update install: downloading \(zipURL, privacy: .public)")
            let (tmpFile, zipResponse) = try await URLSession.shared.download(
                for: URLRequest(url: URL(string: zipURL)!))
            guard (zipResponse as? HTTPURLResponse)?.statusCode == 200 else {
                throw UpdateError.noAssets
            }
            try FileManager.default.moveItem(at: tmpFile, to: zipPath)
            let bytes = (try? FileManager.default.attributesOfItem(
                atPath: zipPath.path)[.size] as? Int64) ?? 0
            Self.log.info("update install: downloaded \(bytes, privacy: .public) bytes, verifying")
            downloadProgress = 0.95

            // 4) 分块算 SHA256（1MB 块读文件——不整包进内存）。
            let digest = try Self.sha256OfFile(zipPath)
            guard digest == expectedHash.lowercased() else { throw UpdateError.checksumMismatch }
            Self.log.info("update install: checksum ok")
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            proc.arguments = ["-x", "-k", zipPath.path, tmp.path]
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { throw UpdateError.unpack }
            let newAppURL = tmp.appendingPathComponent("Desire.app")
            guard FileManager.default.fileExists(atPath: newAppURL.path) else { throw UpdateError.unpack }

            // 4.5) 验签（v0.8.94）：SHA256 与 zip 同源，只能证明"下载没坏"；
            // 这一步证明"是我们发的"——新包必须满足**正在运行的这个 app** 的
            // 指定要求（发布包是自签身份，指定要求跨版本稳定）。本机 adhoc
            // 开发构建没有证书，退化为完整性校验。
            Self.log.info("update install: verifying code signature")
            try verifyUpdateSignature(at: newAppURL)

            // 5) 替换 /Applications/Desire.app。
            downloadProgress = 1
            installState = .installing
            let destination = Bundle.main.bundleURL
            Self.log.fault("update install: replacing \(destination.path, privacy: .public)")
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: newAppURL)
            // 装完立刻清临时目录：紧接着的 requestTerminate 可能在返回前就退出进程
            // （NSTerminateNow → exit），defer 不保证跑得到。
            try? FileManager.default.removeItem(at: tmp)
            Self.log.info("update install: replaced, relaunching")

            // 6) 重启。
            installState = .readyToRelaunch
            Self.relaunchReplacing(destination)
            AppDelegate.requestTerminate()
        } catch {
            Self.log.error("update install failed: \(error.localizedDescription, privacy: .public)")
            installState = .failed(error.localizedDescription)
        }
    }

    /// 1MB 块读文件算 SHA256。
    private static func sha256OfFile(_ path: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: path)
        defer { try? handle.close() }
        var sha = SHA256()
        let chunkSize = 1 << 20
        while let data = try handle.read(upToCount: chunkSize), !data.isEmpty {
            sha.update(data: data)
        }
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// 当前进程该用哪一套发布资产（发布包按架构各一个 zip）。
    static let assetArchToken: String = {
        #if arch(arm64)
        "macos-arm64"
        #else
        "macos-x86_64"
        #endif
    }()

    /// 记下"这次更新是怎么验的"（cert = 绑定了签名证书；adhoc = 只做完整性）。
    /// 同时落偏好：重启后的新进程没验过签，`/update` 要能回答上一次的口径。
    private func recordIdentityBinding(_ mode: String) {
        lastIdentityBinding = mode
        AppPrefs.defaults.set(mode, forKey: "update.lastIdentityBinding")
    }

    /// **验签**（v0.8.94）：完整性 + 身份绑定。
    ///
    /// 为什么不是"只校验 SHA256"：`SHASUMS256.txt` 与 zip 同处一个 Release——
    /// 同一个信任来源，哈希只能证明"下载没坏"。这里的信任锚是**当前安装的这个
    /// app 的签名证书**：新包必须由同一张证书签发（发布包是自签身份
    /// `Desire Local Signing`），拿不到签名密钥就装不上改过的包。
    ///
    /// 为什么不用 `codesign -R <指定要求>`：自签证书没有信任锚，
    /// `-R "certificate root = H…"` 在验证时会因"证书不受信任"失败（2026-12-05
    /// 实测，A 对自己都过不了）。改成直接比对**叶子证书 DER 的 SHA-256**——
    /// 不依赖信任链，语义也更清楚。
    private func verifyUpdateSignature(at appURL: URL) throws {
        // 1) 完整性：嵌套代码 + 资源（CLI 的 --deep --strict 比 Sec API 的
        //    默认校验严；交叉签名错误在这里暴露）。
        var args = ["--verify", "--deep", "--strict"]
        args.append(appURL.path)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        proc.arguments = args
        let errPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = Pipe()
        do {
            try proc.run()
        } catch {
            throw UpdateError.signature("could not run codesign: \(error.localizedDescription)")
        }
        // 先读到 EOF 再等退出：不读会把子进程堵在写 stderr 上。
        let data = errPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            let detail = String(data: data, encoding: .utf8)?
                .split(separator: "\n")
                .last
                .map(String.init) ?? ""
            throw UpdateError.signature(detail.isEmpty ? "signature check failed" : detail)
        }

        // 2) 身份绑定。运行中的包是 adhoc（本机开发构建）时没有证书，无法绑定
        //    身份，只留完整性校验并如实记下口径。
        guard let running = try Self.signingIdentity(of: try Self.runningStaticCode()) else {
            recordIdentityBinding("adhoc")
            Self.log.info("update install: signature ok (no identity binding: running app is ad-hoc)")
            return
        }
        recordIdentityBinding("cert")
        let incoming = try Self.signingIdentity(of: try Self.staticCode(at: appURL))
        guard let incoming else {
            throw UpdateError.signature("updated app is not signed with a certificate")
        }
        guard incoming.identifier == running.identifier, incoming.leaf == running.leaf else {
            throw UpdateError.signature("updated app was signed by a different identity")
        }
        Self.log.info("update install: signature ok (identity bound to \(running.identifier, privacy: .public))")
    }

    /// 签名身份：(bundle identifier, 叶子证书 DER 的 SHA-256)。没有证书返回 nil。
    private static func signingIdentity(of staticCode: SecStaticCode) throws -> (identifier: String, leaf: String)? {
        var info: CFDictionary?
        let status = SecCodeCopySigningInformation(
            staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        guard status == errSecSuccess, let dict = info as? [String: Any] else {
            throw UpdateError.signature("could not read the app's signature (OSStatus \(status))")
        }
        let identifier = dict[kSecCodeInfoIdentifier as String] as? String ?? ""
        let certificates = dict[kSecCodeInfoCertificates as String] as? [SecCertificate] ?? []
        guard let leaf = certificates.first else { return nil }
        let digest = SHA256.hash(data: SecCertificateCopyData(leaf) as Data)
        return (identifier, digest.map { String(format: "%02x", $0) }.joined())
    }

    /// 运行中的 app → 静态代码（签名信息只接受 SecStaticCode）。
    private static func runningStaticCode() throws -> SecStaticCode {
        var code: SecCode?
        guard SecCodeCopySelf(SecCSFlags(rawValue: 0), &code) == errSecSuccess, let code else {
            throw UpdateError.signature("could not inspect the running app")
        }
        var staticCode: SecStaticCode?
        let status = SecCodeCopyStaticCode(code, SecCSFlags(rawValue: 0), &staticCode)
        guard status == errSecSuccess, let staticCode else {
            throw UpdateError.signature("could not inspect the running app (OSStatus \(status))")
        }
        return staticCode
    }

    /// 磁盘上的 app bundle → 静态代码。
    private static func staticCode(at appURL: URL) throws -> SecStaticCode {
        var staticCode: SecStaticCode?
        let status = SecStaticCodeCreateWithPath(appURL as CFURL, SecCSFlags(rawValue: 0), &staticCode)
        guard status == errSecSuccess, let staticCode else {
            throw UpdateError.signature("could not read the update's signature (OSStatus \(status))")
        }
        return staticCode
    }

    /// 重启到新包（v0.8.94）。
    ///
    /// 两件事是硬要求：
    /// - `createsNewApplicationInstance`：旧进程还活着时 `open` 只会 activate
    ///   （`LaunchWindowHealer` 的注释记过这个坑），不强制新实例等于装完不重启。
    /// - 保留 `--data-dir` / `--automation`：封闭实例更新后必须仍是封闭实例，
    ///   否则新进程会恢复用户真实会话、写用户真实存储（E2E 也靠它认回自己）。
    private static func relaunchReplacing(_ destination: URL) {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        let preserved = CommandLine.arguments.filter {
            $0.hasPrefix("--data-dir=") || $0 == "--automation"
        }
        if !preserved.isEmpty {
            config.arguments = preserved
        }
        NSWorkspace.shared.openApplication(at: destination, configuration: config) { _, error in
            if let error {
                Log.app.error("update install: relaunch failed — \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// 桥的诊断 / 自动化视图（`GET /update`）。
    func bridgeState() -> [String: Any] {
        var state: [String: Any] = [
            "installed": UpdateVersion.installedVersion(),
            "checking": isChecking,
            "canSelfUpdate": canSelfUpdate,
            "progress": downloadProgress,
            "arch": Self.assetArchToken,
        ]
        if let latestTag { state["latestTag"] = latestTag }
        switch lastCheckResult {
        case .available(let tag):
            state["updateAvailable"] = true
            state["availableTag"] = tag
        case .upToDate:
            state["updateAvailable"] = false
        case .failed(let reason):
            state["updateAvailable"] = false
            state["checkError"] = reason
        case nil:
            break
        }
        if let releasePageURL { state["releasePage"] = releasePageURL.absoluteString }
        if let binding = lastIdentityBinding ?? AppPrefs.defaults.string(forKey: "update.lastIdentityBinding") {
            state["identityBinding"] = binding
        }
        switch installState {
        case .idle: state["installState"] = "idle"
        case .downloading: state["installState"] = "downloading"
        case .installing: state["installState"] = "installing"
        case .readyToRelaunch: state["installState"] = "readyToRelaunch"
        case .failed(let reason):
            state["installState"] = "failed"
            state["installError"] = reason
        }
        return state
    }

    enum UpdateError: LocalizedError {
        case noAssets, noChecksum, checksumMismatch, unpack
        case signature(String)

        var errorDescription: String? {
            switch self {
            case .noAssets: "Release has no macOS zip asset for this architecture"
            case .noChecksum: "SHASUMS256.txt missing or unparsable"
            case .checksumMismatch: "SHA256 mismatch — download rejected"
            case .unpack: "Couldn't unpack the update"
            case .signature(let detail): "Update signature check failed — \(detail)"
            }
        }
    }

    enum CheckResult: Equatable {
        case upToDate
        case available(String)
        case failed(String)
    }

    private static let seenTagKey = "update.seenTag"
    /// 发布页（设置里的“查看发布页”按钮也要用，所以不是 private）。
    static let releasesURL = URL(string: "https://github.com/browser-rs/Desire/releases/latest")!
    /// E2E/调试：defaults write me.siwi.Desire update.apiURL <url> 覆盖
    /// （自动更新链路由此可离线验证；生产不设置 = GitHub 正式端点）。
    private static let apiURL = URL(
        string: AppPrefs.defaults.string(forKey: "update.apiURL")
            ?? "https://api.github.com/repos/browser-rs/Desire/releases/latest")!

    private static let log = Log.app
    private var checkTask: Task<Void, Never>?
    private var lastCheckAt: Date?

    func checkIfNeeded() {
        // 通知委托由 NotificationRouter 统一安装（app init 时），点击经它转发
        // 回 handleTap。
        startCheck()
    }

    func startCheck() {
        guard checkTask == nil else { return }
        lastCheckAt = Date()
        checkTask = Task { [weak self] in
            await self?.check()
            await MainActor.run { [weak self] in
                self?.checkTask = nil
            }
        }
    }

    var isChecking: Bool { checkTask != nil }

    private func check() async {
        var request = URLRequest(url: Self.apiURL)
        request.timeoutInterval = 10
        request.setValue("Desire-update-check", forHTTPHeaderField: "User-Agent")
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            guard let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let tag = payload["tag_name"] as? String, !tag.isEmpty,
                  let htmlURL = payload["html_url"] as? String else {
                Self.log.info("update check: no release info")
                lastCheckResult = .failed("no release info")
                return
            }
            latestTag = tag
            releasePageURL = URL(string: htmlURL)

            // 版本判定（v0.8.94）：标签比已装版本新才算"有更新"。旧逻辑按
            // "这个标签见过没有"判——重装同版、把更新的开发构建提示成降级、
            // 检查一次之后更新入口消失，都是它。全新安装最新版时这里直接
            // "已是最新"，不再需要"首次启动静默记下标签"那套。
            let installed = UpdateVersion.installedVersion()
            guard UpdateVersion.isNewer(tag, than: installed) else {
                Self.log.info("update check: \(tag, privacy: .public) not newer than \(installed, privacy: .public)")
                lastCheckResult = .upToDate
                return
            }

            // seenTag 只用来防重复通知，不再兼作"有没有更新"。
            let seen = AppPrefs.defaults.string(forKey: Self.seenTagKey)
            AppPrefs.defaults.set(tag, forKey: Self.seenTagKey)
            if seen != tag {
                notify(tag: tag, url: htmlURL)
            }
            lastCheckResult = .available(tag)
        } catch {
            Self.log.info("update check failed: \(error.localizedDescription, privacy: .public)")
            lastCheckResult = .failed(error.localizedDescription)
        }
    }

    private func notify(tag: String, url: String) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "New version available")
            content.body = String(localized: "\(tag) is out — click to view the release notes.")
            content.userInfo = ["url": url]
            center.add(UNNotificationRequest(
                identifier: "desire.update.\(tag)", content: content, trigger: nil))
        }
    }

    /// 通知点击处理（由 NotificationRouter 转发：更新通知打开 release 页）。
    nonisolated static func handleTap(userInfo: [AnyHashable: Any]) {
        if let url = userInfo["url"] as? String {
            Task { @MainActor in
                NSWorkspace.shared.open(URL(string: url) ?? releasesURL)
            }
        }
    }
}
