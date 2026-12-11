import Foundation
import WebKit

/// WebKit 下载的**常驻代理**（v0.9.18 下载卡死修复）。
///
/// 此前 WKDownload 的 delegate / progress 观察都挂在**标签页的 Coordinator** 上：
/// 切标签时 `SelectedTabContent` 被拆、Coordinator 释放（delegate 是 weak），
/// 下载仍在 WebKit 侧写文件，但 `downloadDidFinish` 永远送不到——UI 行停在
/// 最后一个进度点，文件其实已经落到 Downloads。这里把 WKDownload、进度观察、
/// 完成/失败回调移到进程级单例，切换/关闭标签页都不再影响下载生命周期。
@MainActor
final class WebKitDownloadRelay: NSObject, WKDownloadDelegate {
    static let shared = WebKitDownloadRelay()

    private struct Entry {
        let itemID: UUID
        let store: DownloadStore
        /// 强持有：delegate 是 weak，relay 不持有的话 WKDownload 会被提前释放。
        let download: WKDownload
        var observation: NSKeyValueObservation?
        /// 续传下载沿用原来的部分文件。
        var partialDestination: URL?
    }

    private var entries: [ObjectIdentifier: Entry] = [:]

    private override init() {
        super.init()
    }

    /// 接管一个新下载：设置 delegate、记 id、观察进度。
    func adopt(_ download: WKDownload, itemID: UUID, store: DownloadStore,
               partialDestination: URL? = nil) {
        download.delegate = self
        let oid = ObjectIdentifier(download)
        var entry = Entry(itemID: itemID, store: store, download: download,
                          observation: nil, partialDestination: partialDestination)
        entry.observation = download.progress.observe(\.fractionCompleted) { progress, _ in
            let total = progress.totalUnitCount
            let done = progress.completedUnitCount
            Task { @MainActor in
                store.updateProgress(id: itemID, totalBytes: total, downloadedBytes: done)
            }
        }
        entries[oid] = entry
    }

    /// 续传：同一个行 id，不重复建行；沿用调用方给的部分文件。
    func attachResumed(_ download: WKDownload, itemID: UUID, store: DownloadStore,
                       partialDestination: URL?) {
        adopt(download, itemID: itemID, store: store,
              partialDestination: partialDestination)
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let oid = ObjectIdentifier(download)
        guard let entry = entries[oid] else {
            completionHandler(nil)
            return
        }
        let destination: URL
        if let partial = entry.partialDestination {
            destination = partial
        } else {
            destination = entry.store.uniqueURL(for: suggestedFilename)
        }
        entries[oid]?.partialDestination = nil
        entry.store.setDestination(
            id: entry.itemID,
            filename: suggestedFilename,
            fileURL: destination,
            totalBytes: response.expectedContentLength)
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        let oid = ObjectIdentifier(download)
        guard let entry = entries.removeValue(forKey: oid) else { return }
        entry.observation?.invalidate()
        entry.store.complete(id: entry.itemID)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let oid = ObjectIdentifier(download)
        guard let entry = entries.removeValue(forKey: oid) else { return }
        entry.observation?.invalidate()
        // 暂停 = cancel；行保持暂停并留下 resumeData，不能判失败。
        let wasPaused = entry.store.downloads
            .first(where: { $0.id == entry.itemID })?.isPaused == true
        entry.store.storeResumeData(resumeData, for: entry.itemID)
        if wasPaused { return }
        entry.store.fail(id: entry.itemID,
                         message: DownloadStore.DownloadFailure.describe(error))
    }
}
