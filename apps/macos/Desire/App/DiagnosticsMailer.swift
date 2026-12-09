import Foundation

/// 诊断包邮件（v0.9.8 R2）：生成/复制诊断 zip 并组织一封**草稿**。
/// 与 `composeEmail` 同一条「永不自动发送」路径；收件人留空。
@MainActor
enum DiagnosticsMailer {
    struct Prepared {
        let plan: ComposeEmailCore.Plan
        let archiveURL: URL
        let attachmentURL: URL
        let sizeBytes: Int
    }

    enum PrepareError: LocalizedError {
        case noArchive
        case planFailed(String)

        var errorDescription: String? {
            switch self {
            case .noArchive:
                return "Couldn't create the diagnostics archive. Try Export first and check the folder."
            case .planFailed(let detail):
                return "Couldn't prepare the diagnostics email: \(detail)"
            }
        }
    }

    static func prepare() -> Result<Prepared, Error> {
        guard let archive = MetricsManager.shared.exportDiagnosticsArchive() else {
            return .failure(PrepareError.noArchive)
        }
        let fm = FileManager.default
        // 附件放独立临时目录：用户删掉 Downloads 里的 zip 不影响已打开的草稿。
        let folder = fm.temporaryDirectory
            .appendingPathComponent("desire-diagnostics-mail-\(UUID().uuidString)",
                                    isDirectory: true)
        let copy = folder.appendingPathComponent(archive.lastPathComponent)
        var attachment = archive
        if (try? fm.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
           (try? fm.copyItem(at: archive, to: copy)) != nil {
            attachment = copy
        }
        let attributes = try? fm.attributesOfItem(atPath: attachment.path)
        let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let body = """
        Desire diagnostics — v\(version) (build \(build))
        macOS: \(os)

        Attached: \(attachment.lastPathComponent) (\(size / 1024) KB)

        What's inside:
        - MetricKit crash/hang/CPU/disk-write payloads
        - Desire's own unified-log excerpt from the last 30 minutes
        - Launch audit, runtime health (main-thread stalls), crash summary
        - Browser diagnostics collected by Desire

        Privacy: this archive is generated locally from Desire's own process.
        Page contents, passwords and API keys are not intentionally included;
        system logs are filtered to this app. Please review the archive before
        sending.

        Nothing is sent automatically. Add a recipient, review the draft, and
        press Send yourself.
        """
        do {
            let plan = try ComposeEmailCore.plan(
                to: "", cc: "", bcc: "",
                subject: "Desire diagnostics v\(version) (build \(build))",
                body: body,
                attachments: [ComposeEmailCore.Attachment(
                    path: attachment.path, exists: true, isDirectory: false,
                    sizeBytes: size)])
            return .success(Prepared(plan: plan, archiveURL: archive,
                                     attachmentURL: attachment, sizeBytes: size))
        } catch {
            return .failure(PrepareError.planFailed(error.localizedDescription))
        }
    }
}
