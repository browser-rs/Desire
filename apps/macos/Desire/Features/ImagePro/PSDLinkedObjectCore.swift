import Foundation

/// PSD 链接智能对象（SoLd）的最小写回载荷（v0.9.17 ⑥-1，Foundation-only）。
///
/// 只写自家解析器能读回的最少字段（SoLd/lnkD 标记 + ASCII/UTF-16BE 路径）；
/// Photoshop 真机兼容未验证，导出选项默认关。不要把它当成完整 Adobe descriptor。
nonisolated enum PSDLinkedObjectCore {
    static func payload(path: String, name: String) -> Data {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        var data = Data()
        // 标记 + 路径（ASCII 段供解析器直接读）。
        let markers = "8BIMSoLdlnkDlnk2lnk3plcL"
        data.append(contentsOf: Array(markers.utf8))
        data.append(0)
        data.append(contentsOf: Array(trimmed.utf8))
        data.append(0)
        // UTF-16BE 镜像（Photoshop descriptor 常见形态）。
        if let utf16 = trimmed.data(using: .utf16BigEndian) {
            data.append(utf16)
        }
        data.append(0)
        if let nameData = name.data(using: .utf16BigEndian) {
            data.append(nameData)
        }
        return data
    }
}
