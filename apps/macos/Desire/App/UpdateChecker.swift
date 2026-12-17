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

    /// 横幅的"关闭"跨重启记住（v0.8.95 件 3）：旧版只在内存，重启后又弹。
    private override init() {
        super.init()
        dismissedTag = AppPrefs.defaults.string(forKey: Self.dismissedTagKey)
        channel = UpdateChannelCore.channel(
            AppPrefs.defaults.string(forKey: UpdateChannelCore.prefKey))
        refreshPreviousVersion()
    }

    @Published private(set) var latestTag: String?
    @Published private(set) var releasePageURL: URL?
    @Published private(set) var lastCheckResult: CheckResult?
    /// 更新渠道（v0.9.9 件 R1）：stable 只看正式版，beta 可看预发布。
    @Published private(set) var channel: UpdateChannel = .stable
    /// 灰度发布（v0.9.12 ⑧-1）：本次检查读到的百分比与本地分桶。
    @Published private(set) var rolloutPercent = 100
    @Published private(set) var rolloutBucket = 0
    /// 最近一次检查所用渠道；`betaAvailable` 与桥回显用它。
    @Published private(set) var lastCheckChannel: UpdateChannel?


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
    /// 最近一次成功替换走的通道（"delta" = 差量回放；"full" = 整包）。
    /// 和验签口径一样落偏好：重启后的新进程要能回答"上次是怎么装的"。
    private(set) var lastInstallMethod: String?
    /// 下次安装预计要下载的字节数（差量优先，没有差量就是全量包大小）。
    /// 检查时就从资产清单里算好——横幅在用户点"安装"之前就能显示大小。
    @Published private(set) var estimatedBytes: Int64?
    /// 用户关掉过哪个标签的横幅（按标签记，换新版重新出现）。
    @Published private(set) var dismissedTag: String?
    /// 上一版备份（v0.9.7 件 R2）：替换前整包复制，供「恢复上一版本」。
    @Published private(set) var previousVersion: PreviousVersionInfo?
    @Published private(set) var rollbackMessage: String?

    struct PreviousVersionInfo: Equatable {
        var version: String
        var build: String
        var appURL: URL
        var createdAt: Date
        var treeHash: String
    }

    /// 有可用更新（横幅与设置行共用）。
    var hasUpdate: Bool {
        if case .available = lastCheckResult { return true }
        return false
    }

    func dismissBanner() {
        dismissedTag = latestTag
        if let tag = latestTag {
            AppPrefs.defaults.set(tag, forKey: Self.dismissedTagKey)
        }
    }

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
            let assets: [UpdateAsset]
            do {
                assets = try await releaseAssets()
            } catch {
                // v0.9.0 追加项：API 失败（常见：共享出口 IP 触发 403 限流，
                // payload 里没有 assets）→ 用已知 tag 构造 github.com 直链继续；
                // 下载与 SHASUMS 走下载端点，不受 API 限流。
                Self.log.warning("update install: assets fetch failed (\(error.localizedDescription, privacy: .public)) — using direct URLs for \(tag, privacy: .public)")
                assets = Self.directAssets(forTag: tag)
            }
            guard let shasumURL = assets.first(where: { $0.name == "SHASUMS256.txt" })?.url else {
                throw UpdateError.noAssets
            }
            // 差量优先（v0.8.94）：只认"已装版本 → 目标标签"这一对（资产名里带两端
            // 版本）。任何一步失败都回退全量——差量是加速，不是唯一通路。
            let installed = UpdateVersion.installedVersion()
            if let delta = UpdateDelta.resolve(assets: assets.map { (name: $0.name, url: $0.url) },
                                               installed: installed,
                                               latestTag: tag, arch: Self.assetArchToken),
               let deltaAsset = assets.first(where: { $0.name == delta.name }) {
                do {
                    try await installDelta(asset: deltaAsset, tag: tag, shasumURL: shasumURL)
                    return
                } catch {
                    Self.log.warning("update install: delta failed, falling back to full — \(error.localizedDescription, privacy: .public)")
                    downloadProgress = 0
                }
            }
            guard let zip = UpdateDelta.fullAsset(
                assets: assets.map { (name: $0.name, url: $0.url) },
                arch: Self.assetArchToken) else {
                throw UpdateError.noAssets
            }
            try await installFull(asset: UpdateAsset(name: zip.name, url: zip.url,
                                                     size: assets.first { $0.name == zip.name }?.size ?? 0),
                                  shasumURL: shasumURL)
        } catch {
            Self.log.error("update install failed: \(error.localizedDescription, privacy: .public)")
            installState = .failed(error.localizedDescription)
        }
    }

    /// release 的资产清单（name → 下载地址）。SHASUMS 匹配用**资产名**而非 URL 尾段
    ///（镜像/短链的 URL 尾段与资产名不一致时旧写法静默 noChecksum）。
    private func releaseAssets() async throws -> [UpdateAsset] {
        // 优先抓“这次发现的标签”对应的 release（beta 的检查端点是数组，
        // 不能拿来取 assets）；E2E 的单 release 覆盖仍然优先。
        let url: URL
        if let raw = AppPrefs.defaults.string(forKey: "update.apiURL"),
           !raw.isEmpty, let override = URL(string: raw) {
            url = override
        } else if let tag = latestTag,
                  let tagged = URL(string:
                    "https://api.github.com/repos/browser-rs/Desire/releases/tags/\(tag)") {
            url = tagged
        } else {
            url = Self.releaseAPIURL(channel: .stable)!
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Desire-update", forHTTPHeaderField: "User-Agent")
        let (metaData, _) = try await ProxyEnvironment.session.data(for: request)
        guard let meta = (try? JSONSerialization.jsonObject(with: metaData)) as? [String: Any],
              meta["assets"] is [[String: Any]] else {
            throw UpdateError.noAssets
        }
        return Self.assets(from: meta)
    }

    struct UpdateAsset {
        let name: String
        let url: String
        let size: Int64?
    }

    private static func assets(from payload: [String: Any]) -> [UpdateAsset] {
        (payload["assets"] as? [[String: Any]] ?? []).compactMap { asset in
            guard let name = asset["name"] as? String,
                  let url = asset["browser_download_url"] as? String else { return nil }
            return UpdateAsset(name: name, url: url, size: asset["size"] as? Int64)
        }
    }

    /// 从 SHASUMS256.txt 里取某个资产的哈希。按"哈希 资产名"两列精确匹配——
    /// `contains` 会让 `Desire-v0.8.9-macos-arm64.zip` 命中 `...v0.8.93...zip`。
    private func expectedHash(for assetName: String, shasumURL: String) async throws -> String {
        let (sumData, _) = try await ProxyEnvironment.session.data(for: URLRequest(url: URL(string: shasumURL)!))
        let sums = String(data: sumData, encoding: .utf8) ?? ""
        for line in sums.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 2, parts[1] == Substring(assetName) else { continue }
            let hash = String(parts[0])
            guard hash.count == 64 else { throw UpdateError.noChecksum }
            return hash.lowercased()
        }
        throw UpdateError.noChecksum
    }

    /// 下载一个资产到 `path` 并核对 SHA-256。
    private func downloadAndVerify(_ asset: UpdateAsset,
                                   expected: String, to path: URL) async throws {
        Self.log.info("update install: downloading \(asset.name, privacy: .public)")
        // 进度走 delegate（v0.8.94）：旧实现只有 0.95 / 1.0 两个刻度。
        let response = try await ProgressDownloader(destination: path) { fraction in
            self.downloadProgress = fraction * 0.9
        }.download(URL(string: asset.url)!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.noAssets }
        let bytes = (try? FileManager.default.attributesOfItem(atPath: path.path)[.size] as? Int64) ?? 0
        Self.log.info("update install: downloaded \(bytes, privacy: .public) bytes, verifying")
        downloadProgress = 0.95
        // 分块算 SHA256（1MB 块读文件——不整包进内存）。
        let digest = try Self.sha256OfFile(path)
        guard digest == expected else { throw UpdateError.checksumMismatch }
        Self.log.info("update install: checksum ok")
    }

    /// 全量：整包 zip → 解包 → 通用收尾。
    private func installFull(asset: UpdateAsset, shasumURL: String) async throws {
        let expected = try await expectedHash(for: asset.name, shasumURL: shasumURL)
        let tmp = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tmp) }
        let zipPath = tmp.appendingPathComponent("update.zip")
        try await downloadAndVerify(asset, expected: expected, to: zipPath)
        try unpack(zipPath, into: tmp)
        let newApp = tmp.appendingPathComponent("Desire.app")
        guard FileManager.default.fileExists(atPath: newApp.path) else { throw UpdateError.unpack }
        recordInstallMethod("full")
        try finishInstall(newApp: newApp, tmp: tmp)
    }

    /// 差量：清单 + 补丁 → 克隆已装包 → 回放 → 通用收尾。
    private func installDelta(asset: UpdateAsset, tag: String,
                              shasumURL: String) async throws {
        let installed = UpdateVersion.installedVersion()
        let expected = try await expectedHash(for: asset.name, shasumURL: shasumURL)
        let tmp = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tmp) }
        let zipPath = tmp.appendingPathComponent("delta.zip")
        try await downloadAndVerify(asset, expected: expected, to: zipPath)
        let deltaRoot = tmp.appendingPathComponent("delta", isDirectory: true)
        try unpack(zipPath, into: deltaRoot)
        let manifestURL = deltaRoot.appendingPathComponent("manifest.json")
        guard let manifestData = try? Data(contentsOf: manifestURL) else { throw UpdateError.delta("manifest missing") }
        let manifest: UpdateDeltaManifest
        do {
            manifest = try JSONDecoder().decode(UpdateDeltaManifest.self, from: manifestData)
        } catch {
            throw UpdateError.delta("manifest unreadable")
        }
        guard UpdateDelta.matches(manifest, installed: installed, latestTag: tag, arch: Self.assetArchToken) else {
            throw UpdateError.delta("manifest does not match this install")
        }
        let newApp = tmp.appendingPathComponent("Desire.app")
        try FileManager.default.copyItem(at: Bundle.main.bundleURL, to: newApp)
        try UpdateDeltaApplier.apply(manifest, bundle: newApp, deltaRoot: deltaRoot)
        Self.log.info("update install: delta applied (\(manifest.files.count, privacy: .public) entries)")
        recordInstallMethod("delta")
        try finishInstall(newApp: newApp, tmp: tmp)
    }

    /// 替换前的公共收尾：验签 → **备份上一版** → 替换 → 重启。
    private func finishInstall(newApp: URL, tmp: URL) throws {
        // 验签（v0.8.94）：SHA256 与 zip 同源，只能证明"下载没坏"；这一步证明
        // "是我们发的"——新包必须由正在运行的这个 app 的同一张证书签发。
        Self.log.info("update install: verifying code signature")
        try verifyUpdateSignature(at: newApp)

        // 回滚保险（v0.9.7 件 R2）：替换前把当前 app 整包留一份。备份失败就
        // 中止更新——没有退路的替换比"这次没装成"更糟。
        try backupCurrentInstall()

        downloadProgress = 1
        installState = .installing
        let destination = Bundle.main.bundleURL
        Self.log.fault("update install: replacing \(destination.path, privacy: .public)")
        _ = try FileManager.default.replaceItemAt(destination, withItemAt: newApp)
        // 装完立刻清临时目录：紧接着的 requestTerminate 可能在返回前就退出进程
        // （NSTerminateNow → exit），defer 不保证跑得到。
        try? FileManager.default.removeItem(at: tmp)
        Self.log.info("update install: replaced, relaunching")
        installState = .readyToRelaunch
        Self.relaunchReplacing(destination)
        AppDelegate.requestTerminate()
    }

    // MARK: - 回滚（v0.9.7 件 R2）

    /// 读备份记录并校验（Info.plist 版本/build + 目录存在）。不算签名。
    private func refreshPreviousVersion() {
        let root = StorageRoot.directory
        let appURL = UpdateRollbackCore.backupAppURL(root: root)
        guard let data = try? Data(contentsOf: UpdateRollbackCore.recordURL(root: root)),
              let record = try? UpdateRollbackCore.decode(data),
              UpdateRollbackCore.validate(backupApp: appURL, record: record) else {
            previousVersion = nil
            return
        }
        previousVersion = PreviousVersionInfo(
            version: record.version, build: record.build, appURL: appURL,
            createdAt: record.createdAt, treeHash: record.treeHash)
    }

    /// 替换前整包复制当前 app 到 `<存储根>/updates/previous/`，验签后写记录。
    private func backupCurrentInstall() throws {
        let fm = FileManager.default
        let root = StorageRoot.directory
        let previous = UpdateRollbackCore.previousDirectory(root: root)
        let destination = UpdateRollbackCore.backupAppURL(root: root)
        do {
            try fm.createDirectory(at: previous, withIntermediateDirectories: true)
            if fm.fileExists(atPath: destination.path) {
                try fm.removeItem(at: destination)
            }
            try fm.copyItem(at: Bundle.main.bundleURL, to: destination)
        } catch {
            throw UpdateRollbackCore.RollbackError.backupFailed(error.localizedDescription)
        }
        do {
            try verifyCodeSignature(at: destination)
        } catch {
            try? fm.removeItem(at: destination)
            throw UpdateRollbackCore.RollbackError.backupFailed(error.localizedDescription)
        }
        let info = Bundle(url: destination)?.infoDictionary
        let record = UpdateRollbackCore.BackupRecord(
            version: info?["CFBundleShortVersionString"] as? String
                ?? UpdateVersion.installedVersion(),
            build: info?["CFBundleVersion"] as? String
                ?? (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""),
            createdAt: Date(),
            sourcePath: Bundle.main.bundleURL.path,
            treeHash: (try? UpdateRollbackCore.treeHash(of: destination)) ?? "")
        do {
            let data = try UpdateRollbackCore.encode(record)
            try data.write(to: UpdateRollbackCore.recordURL(root: root), options: .atomic)
        } catch {
            throw UpdateRollbackCore.RollbackError.backupFailed(error.localizedDescription)
        }
        refreshPreviousVersion()
        Self.log.info("update backup: kept v\(record.version, privacy: .public) at \(destination.path, privacy: .public)")
    }

    struct RollbackOutcome {
        var ok: Bool
        var message: String
        var version: String?
    }

    /// 用户显式触发的「恢复上一版本」。`dryRun` 只验签/校验，不替换不重启
    /// （桥 E2E 用）。恢复后当前版本不会自动再回滚。
    func restorePreviousVersion(dryRun: Bool = false) async -> RollbackOutcome {
        refreshPreviousVersion()
        guard canSelfUpdate else {
            rollbackMessage = "Move Desire to /Applications to enable restoring a previous version"
            return RollbackOutcome(ok: false, message: rollbackMessage ?? "", version: nil)
        }
        guard let previous = previousVersion else {
            let message = UpdateRollbackCore.RollbackError.noBackup.localizedDescription
            rollbackMessage = message
            return RollbackOutcome(ok: false, message: message, version: nil)
        }
        do {
            try verifyUpdateSignature(at: previous.appURL)
        } catch {
            let message = "The previous version backup failed verification — \(error.localizedDescription)"
            rollbackMessage = message
            Self.log.error("rollback: verify failed — \(error.localizedDescription, privacy: .public)")
            return RollbackOutcome(ok: false, message: message, version: previous.version)
        }
        if dryRun {
            rollbackMessage = "Previous version v\(previous.version) is verified and ready to restore."
            return RollbackOutcome(ok: true, message: rollbackMessage ?? "", version: previous.version)
        }
        do {
            let tmp = try makeTempDirectory()
            let staged = tmp.appendingPathComponent("Desire.app")
            try FileManager.default.copyItem(at: previous.appURL, to: staged)
            try verifyCodeSignature(at: staged)
            installState = .installing
            Self.log.fault("rollback: restoring v\(previous.version, privacy: .public)")
            _ = try FileManager.default.replaceItemAt(Bundle.main.bundleURL, withItemAt: staged)
            try? FileManager.default.removeItem(at: tmp)
            installState = .readyToRelaunch
            Self.relaunchReplacing(Bundle.main.bundleURL)
            AppDelegate.requestTerminate()
            return RollbackOutcome(ok: true, message: "Restoring v\(previous.version)…",
                                   version: previous.version)
        } catch {
            installState = .idle
            rollbackMessage = "Restore failed — \(error.localizedDescription)"
            Self.log.error("rollback failed: \(error.localizedDescription, privacy: .public)")
            return RollbackOutcome(ok: false, message: rollbackMessage ?? "", version: previous.version)
        }
    }

    /// 桥 /update 的回滚段。
    private func rollbackBridgeState() -> [String: Any] {
        var state: [String: Any] = ["available": previousVersion != nil]
        if let previous = previousVersion {
            state["version"] = previous.version
            state["build"] = previous.build
            state["path"] = previous.appURL.path
            state["treeHash"] = previous.treeHash
        }
        if let rollbackMessage { state["message"] = rollbackMessage }
        return state
    }

    private func makeTempDirectory() throws -> URL {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("desire-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        return tmp
    }

    private func unpack(_ zipPath: URL, into destination: URL) throws {
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        proc.arguments = ["-x", "-k", zipPath.path, destination.path]
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else { throw UpdateError.unpack }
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

    private func recordInstallMethod(_ method: String) {
        lastInstallMethod = method
        AppPrefs.defaults.set(method, forKey: "update.lastInstallMethod")
    }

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
        try verifyCodeSignature(at: appURL)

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
        switch UpdateSigningPolicyCore.evaluate(running: running, incoming: incoming) {
        case .accept(let reason):
            Self.log.info("update install: signature ok (\(reason, privacy: .public), \(running.identifier, privacy: .public), team=\(running.teamIdentifier ?? "-", privacy: .public)→\(incoming.teamIdentifier ?? "-", privacy: .public))")
        case .reject(let message):
            throw UpdateError.signature(message)
        }
    }

    /// 完整性校验（嵌套代码 + 资源）。备份/恢复与更新共用。
    private func verifyCodeSignature(at appURL: URL) throws {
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
    }

    /// 签名身份：bundle identifier、叶子证书 DER 的 SHA-256 与 Apple Team ID。
    /// 没有证书（ad-hoc）返回 nil。
    private static func signingIdentity(of staticCode: SecStaticCode) throws -> UpdateSigningPolicyCore.Identity? {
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
        let team = dict[kSecCodeInfoTeamIdentifier as String] as? String
        return UpdateSigningPolicyCore.Identity(
            identifier: identifier,
            leafSHA256: digest.map { String(format: "%02x", $0) }.joined(),
            teamIdentifier: team)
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
            "channel": channel.rawValue,
            "lastCheckChannel": (lastCheckChannel ?? channel).rawValue,
            "betaAvailable": (lastCheckChannel == .beta && hasUpdate),
            "rolloutPercent": rolloutPercent,
            "rolloutBucket": rolloutBucket,
            "rolloutEligible": UpdateRolloutCore.eligible(bucket: rolloutBucket,
                                                           percent: rolloutPercent),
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
        if let method = lastInstallMethod ?? AppPrefs.defaults.string(forKey: "update.lastInstallMethod") {
            state["installMethod"] = method
        }
        if let estimatedBytes { state["estimatedBytes"] = estimatedBytes }
        if let dismissedTag { state["dismissedTag"] = dismissedTag }
        state["rollback"] = rollbackBridgeState()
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
        case delta(String)

        var errorDescription: String? {
            switch self {
            case .noAssets: "Release has no macOS zip asset for this architecture"
            case .noChecksum: "SHASUMS256.txt missing or unparsable"
            case .checksumMismatch: "SHA256 mismatch — download rejected"
            case .unpack: "Couldn't unpack the update"
            case .signature(let detail): "Update signature check failed — \(detail)"
            case .delta(let detail): "Delta update rejected — \(detail)"
            }
        }
    }

    enum CheckResult: Equatable {
        case upToDate
        case available(String)
        case failed(String)
    }

    private static let seenTagKey = "update.seenTag"
    private static let dismissedTagKey = "update.dismissedTag"
    /// 发布页（设置里的“查看发布页”按钮也要用，所以不是 private）。
    static let releasesURL = URL(string: "https://github.com/browser-rs/Desire/releases/latest")!
    /// E2E/调试：defaults write me.siwi.Desire update.apiURL <url> 覆盖
    /// （自动更新链路由此可离线验证；生产不设置 = GitHub 正式端点）。
    /// 覆盖值可返回单个 release 或 release 数组（beta 用数组）。
    private static func releaseAPIURL(channel: UpdateChannel) -> URL? {
        if let raw = AppPrefs.defaults.string(forKey: "update.apiURL"),
           !raw.isEmpty, let url = URL(string: raw) {
            return url
        }
        let path = channel == .beta
            ? "https://api.github.com/repos/browser-rs/Desire/releases?per_page=20"
            : "https://api.github.com/repos/browser-rs/Desire/releases/latest"
        return URL(string: path)
    }

    private static let log = Log.app
    private var checkTask: Task<Void, Never>?
    private var recheckTask: Task<Void, Never>?
    private var lastCheckAt: Date?
    /// 渠道切换会取消旧检查；旧任务晚到的网络响应不能覆盖新渠道的结果。
    private var checkGeneration = 0

    /// 常开时的复查间隔（v0.8.95 件 3，默认 6 小时；E2E 用
    /// `update.recheckSeconds` 调小）。
    private static var recheckInterval: TimeInterval {
        let raw = AppPrefs.defaults.double(forKey: "update.recheckSeconds")
        return raw > 0 ? raw : 6 * 3600
    }

    func checkIfNeeded() {
        // 通知委托由 NotificationRouter 统一安装（app init 时），点击经它转发
        // 回 handleTap。启动查一次 + 常开期间定时复查（v0.8.95 件 3）。
        startCheck(force: false)
        startPeriodicRechecks()
    }

    /// 切换渠道并立即检查一次；旧任务取消，避免 beta/stable 结果互相覆盖。
    func setChannel(_ next: UpdateChannel) {
        guard next != channel else { return }
        channel = next
        AppPrefs.defaults.set(next.rawValue, forKey: UpdateChannelCore.prefKey)
        lastCheckResult = nil
        latestTag = nil
        lastCheckAt = nil
        checkGeneration += 1
        checkTask?.cancel()
        checkTask = nil
        Self.log.info("update channel=\(next.rawValue, privacy: .public)")
        startCheck(force: true)
    }

    private func startPeriodicRechecks() {
        guard recheckTask == nil else { return }
        recheckTask = Task { [weak self] in
            while !Task.isCancelled {
                let interval = Self.recheckInterval
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, let self else { break }
                // 间隔本身就是节流；不能再被 60 秒的"重复检查"闸挡掉。
                self.startCheck(force: true)
            }
        }
    }

    /// `force = false` 时 60 秒内的重复检查直接复用结果（`lastCheckAt` 此前
    /// 只写不读，是死代码）。
    func startCheck(force: Bool = true) {
        guard checkTask == nil else { return }
        if !force, let last = lastCheckAt, Date().timeIntervalSince(last) < 60 { return }
        lastCheckAt = Date()
        checkGeneration += 1
        let generation = checkGeneration
        checkTask = Task { [weak self] in
            await self?.check(generation: generation, force: force)
            await MainActor.run { [weak self] in
                guard let self, self.checkGeneration == generation else { return }
                self.checkTask = nil
            }
        }
    }

    var isChecking: Bool { checkTask != nil }

    private func check(generation: Int? = nil, force: Bool = false) async {
        if let generation, generation != checkGeneration { return }
        let channel = self.channel
        lastCheckChannel = channel
        // v0.9.0 追加项：API 失败（常见：共享出口 IP 触发 GitHub 403 限流，
        // payload 里没有 assets）→ releases.atom 回退（atom 不走 API 限流）。
        guard let release = await Self.latestRelease(channel: channel) else {
            if let generation, generation != checkGeneration { return }
            Self.log.info("update check: no release info (channel=\(channel.rawValue, privacy: .public))")
            lastCheckResult = .failed("Couldn't reach the update server — try again later")
            return
        }
        if let generation, generation != checkGeneration { return }
        let tag = release.tag
        latestTag = tag
        if let url = release.htmlURL { releasePageURL = url }

        // stable 忽略预发布（即使 feed 配错也不提示 beta）。
        if channel == .stable, UpdateChannelCore.isPrerelease(tag) {
            Self.log.info("update check: ignoring prerelease \(tag, privacy: .public) on stable")
            lastCheckResult = .upToDate
            return
        }

        // 版本判定（v0.9.9 R1）：预发布按 semver 排序（beta.2 > beta.1；
        // 预发布 < 同版正式）。旧逻辑忽略预发布后缀，beta.1→beta.2 看不到。
        let installed = UpdateVersion.installedVersion()
        guard UpdateChannelCore.isNewer(tag, than: installed) else {
            Self.log.info("update check: \(tag, privacy: .public) not newer than \(installed, privacy: .public) (channel=\(channel.rawValue, privacy: .public))")
            lastCheckResult = .upToDate
            return
        }

        // 灰度发布（v0.9.12）：stable 自动检查按 release 的 rollout.json 分桶；
        // 手动 Check Now 绕过。缺失/非法/版本不符 = 100%，绝不阻塞更新。
        if channel == .stable, !force {
            let percent = await Self.rolloutPercent(assets: release.assets, tag: tag)
            rolloutPercent = percent
            rolloutBucket = UpdateRolloutCore.bucket(
                installID: UpdateRolloutCore.installID(), tag: tag)
            if !UpdateRolloutCore.eligible(bucket: rolloutBucket, percent: percent) {
                Self.log.info("update check: deferred by rollout bucket=\(self.rolloutBucket) percent=\(percent) tag=\(tag, privacy: .public)")
                lastCheckResult = .upToDate
                return
            }
        } else {
            rolloutPercent = 100
            rolloutBucket = UpdateRolloutCore.bucket(
                installID: UpdateRolloutCore.installID(), tag: tag)
        }

        // 预计下载大小（v0.8.94）：差量优先、没有差量就是全量包——横幅在点
        // "安装"之前就能显示"要下多少"。资产清单就来自这次检查的响应（atom
        // 回退时是按 tag 构造的直链，没有 size）。
        let assets = release.assets
        if let delta = UpdateDelta.resolve(assets: assets.map { (name: $0.name, url: $0.url) },
                                           installed: installed,
                                           latestTag: tag, arch: Self.assetArchToken) {
            estimatedBytes = assets.first(where: { $0.name == delta.name })?.size
        } else if let full = UpdateDelta.fullAsset(
            assets: assets.map { (name: $0.name, url: $0.url) },
            arch: Self.assetArchToken) {
            estimatedBytes = assets.first { $0.name == full.name }?.size
        } else {
            estimatedBytes = nil
        }

        // seenTag 只用来防重复通知，不再兼作"有没有更新"。
        let seen = AppPrefs.defaults.string(forKey: Self.seenTagKey)
        AppPrefs.defaults.set(tag, forKey: Self.seenTagKey)
        if seen != tag {
            notify(tag: tag, url: release.htmlURL?.absoluteString ?? Self.releasesURL.absoluteString)
        }
        lastCheckResult = .available(tag)
    }

    /// API → atom 回退（v0.9.0 追加项）：API 被限流时用 releases.atom 取 tag
    ///（atom 不走 API 限流），资产按发布约定构造直链。
    private struct ReleaseInfo {
        let tag: String
        let htmlURL: URL?
        let assets: [UpdateAsset]
    }

    /// 拉 release 的可选 rollout.json；任何失败返回 100。
    private static func rolloutPercent(assets: [UpdateAsset], tag: String) async -> Int {
        guard let asset = assets.first(where: { $0.name == UpdateRolloutCore.assetName }),
              asset.url.hasPrefix("https://"),
              let url = URL(string: asset.url) else { return 100 }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        request.setValue("Desire-update-rollout", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await ProxyEnvironment.session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              data.count <= 4096 else { return 100 }
        return UpdateRolloutCore.percent(from: data, tag: tag)
    }

    private static func latestRelease(channel: UpdateChannel) async -> ReleaseInfo? {
        guard let apiURL = Self.releaseAPIURL(channel: channel) else { return nil }
        var request = URLRequest(url: apiURL)
        request.timeoutInterval = 10
        request.setValue("Desire-update-check", forHTTPHeaderField: "User-Agent")
        if let (data, response) = try? await ProxyEnvironment.session.data(for: request),
           (response as? HTTPURLResponse)?.statusCode == 200,
           let object = try? JSONSerialization.jsonObject(with: data) {
            if let payload = object as? [String: Any],
               let release = Self.releaseInfo(from: payload) {
                return release
            }
            if let payloads = object as? [[String: Any]] {
                let releases = payloads.compactMap { dict -> ReleaseInfo? in
                    guard (dict["draft"] as? Bool) != true else { return nil }
                    return Self.releaseInfo(from: dict)
                }
                let prereleases = releases.filter {
                    UpdateChannelCore.isPrerelease($0.tag)
                }
                let stables = releases.filter {
                    !UpdateChannelCore.isPrerelease($0.tag)
                }
                let pool = (channel == .beta && !prereleases.isEmpty)
                    ? prereleases : stables
                if let newest = pool.compactMap({ release -> (UpdateChannelCore.Version, ReleaseInfo)? in
                    guard let version = UpdateChannelCore.parse(release.tag) else { return nil }
                    return (version, release)
                }).max(by: { $0.0 < $1.0 }) {
                    return newest.1
                }
            }
        }
        Self.log.warning("update check: API unavailable — falling back to releases.atom")
        guard let tag = await Self.atomTag() else { return nil }
        // stable 从 atom 也只接受正式版；beta 接受任何更新标签。
        if channel == .stable, UpdateChannelCore.isPrerelease(tag) { return nil }
        return ReleaseInfo(
            tag: tag,
            htmlURL: URL(string: "https://github.com/browser-rs/Desire/releases/tag/\(tag)"),
            assets: Self.directAssets(forTag: tag))
    }

    private static func releaseInfo(from payload: [String: Any]) -> ReleaseInfo? {
        guard let tag = payload["tag_name"] as? String, !tag.isEmpty else { return nil }
        let htmlURL = (payload["html_url"] as? String).flatMap { URL(string: $0) }
        return ReleaseInfo(tag: tag, htmlURL: htmlURL,
                           assets: Self.assets(from: payload))
    }

    private static func atomTag() async -> String? {
        var request = URLRequest(url: UpdateFeedCore.feedURL)
        request.timeoutInterval = 10
        request.setValue("Desire-update-check", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await ProxyEnvironment.session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let xml = String(data: data, encoding: .utf8) else { return nil }
        return UpdateFeedCore.latestTag(fromAtom: xml)
    }

    /// 由已知 tag 构造资产直链（github.com 下载端点不受 API 限流）。
    private static func directAssets(forTag tag: String) -> [UpdateAsset] {
        var assets: [UpdateAsset] = []
        let zipName = UpdateFeedCore.fullAssetName(tag: tag, arch: Self.assetArchToken)
        if let url = UpdateFeedCore.downloadURL(tag: tag, name: zipName) {
            assets.append(UpdateAsset(name: zipName, url: url.absoluteString, size: nil))
        }
        if let url = UpdateFeedCore.downloadURL(tag: tag, name: "SHASUMS256.txt") {
            assets.append(UpdateAsset(name: "SHASUMS256.txt", url: url.absoluteString, size: nil))
        }
        return assets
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

/// 带进度的下载（v0.8.94 件 3）：`URLSession.download` 的 delegate 版本。
///
/// 旧实现拿不到中途进度（只有下载完的 0.95 与装完的 1.0 两个刻度），用户看不到
/// "下到哪了"。delegate 在独立队列上回调：进度跳主线程，完成把临时文件搬走后
/// 再恢复 continuation（`didFinishDownloadingTo` 返回后系统就删临时文件）。
private final class ProgressDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let onProgress: @MainActor @Sendable (Double) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URLResponse, Error>?
    private var session: URLSession?
    private var finished = false

    init(destination: URL, onProgress: @escaping @MainActor @Sendable (Double) -> Void) {
        self.destination = destination
        self.onProgress = onProgress
    }

    func download(_ url: URL) async throws -> URLResponse {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            self.continuation = continuation
            let config = URLSessionConfiguration.ephemeral
            ProxyEnvironment.apply(to: config)
            config.timeoutIntervalForRequest = 30
            let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            self.session = session
            lock.unlock()
            session.downloadTask(with: url).resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0), 1)
        Task { @MainActor in onProgress(fraction) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
            finish(.success(downloadTask.response ?? URLResponse()))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) }
    }

    private func finish(_ result: Result<URLResponse, Error>) {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true
        let continuation = self.continuation
        self.continuation = nil
        let session = self.session
        self.session = nil
        lock.unlock()
        session?.invalidateAndCancel()
        switch result {
        case .success(let response): continuation?.resume(returning: response)
        case .failure(let error): continuation?.resume(throwing: error)
        }
    }
}
