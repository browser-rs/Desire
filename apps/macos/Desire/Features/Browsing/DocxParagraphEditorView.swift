import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// docx 段落纯文本编辑 sheet（v0.9.4 件 7-1；v0.9.10 ⑦-1 正文+页眉页脚）：
/// 只改文字，保留首个 run 的格式；内容控件/域/修订段落只读并注明原因。
/// 图片、表格、其他 part 原样保留，写前 .bak。
struct DocxParagraphEditorView: View {
    let fileURL: URL
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var parts: [DocxTextPatcher.PartParagraphs] = []
    @State private var tables: [DocxTableCore.Table] = []
    @State private var edits: [String: String] = [:]
    @State private var cellEdits: [String: String] = [:]
    @State private var errorText: String?
    @State private var showRevisions = false
    // v0.9.24 ⑦-2：段落插入/删除（只对顶层可编辑正文段）
    private struct PendingInsert: Equatable {
        let paragraph: Int
        let before: Bool
    }
    @State private var pendingInsert: PendingInsert?
    @State private var insertText = ""
    @State private var showInsertDialog = false
    @State private var pendingDelete: Int?
    @State private var showDeleteConfirm = false
    @State private var sourceSnapshot: OfficeSourceSnapshot?
    @State private var conflictStamp: OfficeSourceVersionCore.Stamp?
    @State private var showConflict = false

    private var changed: [DocxTextPatcher.PartEdit] {
        parts.flatMap { part in
            part.paragraphs.compactMap { paragraph in
                guard paragraph.editable,
                      let value = edits[key(part, paragraph)],
                      value != paragraph.text else { return nil }
                return DocxTextPatcher.PartEdit(part: part.part,
                                                paragraph: paragraph.index,
                                                text: value)
            }
        }
    }

    private var changedCells: [DocxTextPatcher.CellEdit] {
        tables.flatMap { table in
            table.rows.flatMap { row in
                row.cells.compactMap { cell in
                    guard cell.editable,
                          let value = cellEdits[cellKey(table, row, cell)],
                          value != cell.text else { return nil }
                    return DocxTextPatcher.CellEdit(table: table.index,
                                                    row: row.index,
                                                    column: cell.column,
                                                    text: value)
                }
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "pencil.line")
                    .foregroundStyle(.secondary)
                Text("Edit Paragraphs")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(String(localized: "Tracked Changes…")) { showRevisions = true }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button(String(localized: "Cancel")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button(String(localized: "Save")) { save() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(changed.isEmpty && changedCells.isEmpty)
            }
            .padding(12)
            if let errorText {
                Text(errorText)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 12)
            }
            Divider()
            List {
                ForEach(tables, id: \.index) { table in
                    Section(header: Text(String(localized: "Table \(table.index + 1)"))) {
                        ForEach(table.rows, id: \.index) { row in
                            ForEach(row.cells, id: \.column) { cell in
                                tableCellRow(cell, table: table, row: row)
                                    .contextMenu {
                                        tableMenu(table: table, row: row, cell: cell)
                                    }
                            }
                        }
                    }
                }
                ForEach(parts, id: \.part) { part in
                    Section(header: Text(part.label)) {
                        ForEach(part.paragraphs, id: \.index) { paragraph in
                            row(paragraph, part: part)
                        }
                    }
                }
            }
            .listStyle(.inset)
        }
        .frame(width: 680, height: 620)
        .sheet(isPresented: $showRevisions) {
            DocxRevisionPanel(fileURL: fileURL) { load() }
        }
        .alert(String(localized: "Insert Paragraph"), isPresented: $showInsertDialog) {
            TextField(String(localized: "Paragraph text"), text: $insertText)
            Button(String(localized: "Insert")) { commitInsert() }
            Button(String(localized: "Cancel"), role: .cancel) { pendingInsert = nil }
        } message: {
            Text(pendingInsert?.before == true
                 ? String(localized: "The new paragraph is inserted above and copies the current paragraph's style.")
                 : String(localized: "The new paragraph is inserted below and copies the current paragraph's style."))
        }
        .alert(String(localized: "Delete this paragraph?"), isPresented: $showDeleteConfirm) {
            Button(String(localized: "Delete"), role: .destructive) { commitDelete() }
            Button(String(localized: "Cancel"), role: .cancel) { pendingDelete = nil }
        } message: {
            Text(String(localized: "The paragraph is removed from the document. A .docx.bak backup is written first."))
        }
        .onAppear(perform: load)
        .sheet(isPresented: $showConflict) {
            if let snapshot = sourceSnapshot {
                OfficeSourceConflictSheet(
                    fileName: fileURL.lastPathComponent,
                    opened: snapshot.stamp,
                    current: conflictStamp,
                    onReload: {
                        showConflict = false
                        load()
                    },
                    onSaveCopy: {
                        showConflict = false
                        saveCopy()
                    },
                    onCancel: { showConflict = false })
            }
        }
    }

    private func row(_ paragraph: DocxParagraphCore.Paragraph,
                     part: DocxTextPatcher.PartParagraphs) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("#\(paragraph.index)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary)
                if paragraph.isTextBox {
                    Text("Text box")
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                }
                if !paragraph.editable {
                    Text(paragraph.reason ?? String(localized: "Read-only"))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.orange)
                }
            }
            if paragraph.editable {
                TextField(String(localized: "Paragraph text"),
                          text: Binding(
                            get: { edits[key(part, paragraph)] ?? paragraph.text },
                            set: { edits[key(part, paragraph)] = $0 }),
                          axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .lineLimit(1...6)
                if paragraph.canInsertDelete, part.part == "body" {
                    HStack(spacing: 10) {
                        Button(String(localized: "Insert Above")) {
                            pendingInsert = PendingInsert(paragraph: paragraph.index, before: true)
                            insertText = ""
                            showInsertDialog = true
                        }
                        Button(String(localized: "Insert Below")) {
                            pendingInsert = PendingInsert(paragraph: paragraph.index, before: false)
                            insertText = ""
                            showInsertDialog = true
                        }
                        Button(String(localized: "Delete Paragraph"), role: .destructive) {
                            pendingDelete = paragraph.index
                            showDeleteConfirm = true
                        }
                        Spacer()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                }
            } else {
                Text(paragraph.text.isEmpty ? "—" : paragraph.text)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                if let instruction = paragraph.fieldInstruction {
                    HStack(spacing: 4) {
                        Text("Field:")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text(instruction)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    .accessibilityIdentifier("docx.field.instruction.\(paragraph.index)")
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func tableCellRow(_ cell: DocxTableCore.Cell,
                              table: DocxTableCore.Table,
                              row: DocxTableCore.Row) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("R\(row.index + 1)C\(cell.column + 1)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary)
                if !cell.editable, let reason = cell.reason {
                    Text(reason)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.orange)
                }
            }
            if cell.editable {
                TextField(String(localized: "Cell text"),
                          text: Binding(
                            get: { cellEdits[cellKey(table, row, cell)] ?? cell.text },
                            set: { cellEdits[cellKey(table, row, cell)] = $0 }),
                          axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .lineLimit(1...6)
            } else {
                Text(cell.text.isEmpty ? "—" : cell.text)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func tableMenu(table: DocxTableCore.Table,
                           row: DocxTableCore.Row,
                           cell: DocxTableCore.Cell) -> some View {
        Button(String(localized: "Insert Row After")) {
            applyTableOp(table, .insertRow(after: row.index))
        }
        Button(String(localized: "Insert Column After")) {
            applyTableOp(table, .insertColumn(after: cell.column))
        }
        Button(String(localized: "Merge with Next Cell")) {
            applyTableOp(table, .merge(row: row.index, column: cell.column, span: 2))
        }
        Button(String(localized: "Split Cell")) {
            applyTableOp(table, .split(row: row.index, column: cell.column))
        }
        Divider()
        Button(String(localized: "Delete Row"), role: .destructive) {
            applyTableOp(table, .deleteRow(row.index))
        }
        Button(String(localized: "Delete Column"), role: .destructive) {
            applyTableOp(table, .deleteColumn(cell.column))
        }
    }

    private func applyTableOp(_ table: DocxTableCore.Table,
                              _ operation: DocxTableEditCore.Operation) {
        guard sourceStillMatches() else { return }
        let receipt: OfficeBackupHistoryService.BackupReceipt
        switch OfficeBackupHistoryService.beginBackup(for: fileURL) {
        case .failure(let error):
            errorText = error.rawValue
            return
        case .success(let value):
            receipt = value
        }
        switch DocxTextPatcher.editTables(file: fileURL, tableIndex: table.index,
                                           operations: [operation]) {
        case .success(let applied):
            if applied > 0 {
                OfficeBackupHistoryService.commitBackup(receipt)
                load()
                errorText = String(localized: "Table updated. Paragraph indexes were reloaded.")
            } else {
                OfficeBackupHistoryService.rollbackBackup(receipt)
            }
        case .failure(let error):
            OfficeBackupHistoryService.rollbackBackup(receipt)
            errorText = error.localizedDescription
        }
    }

    private func runParagraphOps(_ ops: [DocxParagraphCore.ParagraphOp]) {
        guard sourceStillMatches() else { return }
        let receipt: OfficeBackupHistoryService.BackupReceipt
        switch OfficeBackupHistoryService.beginBackup(for: fileURL) {
        case .failure(let error):
            errorText = error.rawValue
            return
        case .success(let value):
            receipt = value
        }
        switch DocxTextPatcher.editParagraphs(file: fileURL, ops: ops) {
        case .success(let applied):
            if applied > 0 {
                OfficeBackupHistoryService.commitBackup(receipt)
                load()
                errorText = nil
                onSaved()
            } else {
                OfficeBackupHistoryService.rollbackBackup(receipt)
            }
        case .failure(let error):
            OfficeBackupHistoryService.rollbackBackup(receipt)
            errorText = error.localizedDescription
        }
    }

    private func commitInsert() {
        guard let pending = pendingInsert else { return }
        let text = insertText
        pendingInsert = nil
        let op: DocxParagraphCore.ParagraphOp = pending.before
            ? .insertBefore(paragraph: pending.paragraph, text: text)
            : .insertAfter(paragraph: pending.paragraph, text: text)
        runParagraphOps([op])
    }

    private func commitDelete() {
        guard let index = pendingDelete else { return }
        pendingDelete = nil
        runParagraphOps([.delete(paragraph: index)])
    }

    private func cellKey(_ table: DocxTableCore.Table,
                         _ row: DocxTableCore.Row,
                         _ cell: DocxTableCore.Cell) -> String {
        "\(table.index)|\(row.index)|\(cell.column)"
    }

    private func key(_ part: DocxTextPatcher.PartParagraphs,
                     _ paragraph: DocxParagraphCore.Paragraph) -> String {
        "\(part.part)|\(paragraph.index)"
    }

    private func load() {
        sourceSnapshot = OfficeSourceSnapshot(sourceURL: fileURL)
        let readURL = sourceSnapshot?.originalURL ?? fileURL
        parts = DocxTextPatcher.parts(in: readURL) ?? []
        tables = DocxTextPatcher.tables(in: readURL)
        edits = [:]
        cellEdits = [:]
        conflictStamp = nil
        if sourceSnapshot == nil
            || (parts.allSatisfy({ $0.paragraphs.isEmpty }) && tables.isEmpty) {
            errorText = String(localized: "Could not read this .docx file.")
        } else {
            errorText = nil
        }
    }

    /// 当前文件仍等于打开快照？冲突时展示 Sheet，不继续写入。
    private func sourceStillMatches() -> Bool {
        guard let snapshot = sourceSnapshot else {
            errorText = String(localized: "Could not read this .docx file.")
            return false
        }
        switch snapshot.currentCheck() {
        case .match:
            return true
        case .changed(_, let current):
            conflictStamp = current
            showConflict = true
            return false
        case .missing:
            errorText = String(localized: "The source file no longer exists.")
            return false
        case .unreadable:
            errorText = String(localized: "The source file could not be read.")
            return false
        }
    }

    private func save() {
        let list = changed
        let cells = changedCells
        guard !list.isEmpty || !cells.isEmpty else { return }
        guard sourceStillMatches() else { return }
        let receipt: OfficeBackupHistoryService.BackupReceipt
        switch OfficeBackupHistoryService.beginBackup(for: fileURL) {
        case .failure(let error):
            errorText = error.rawValue
            return
        case .success(let value):
            receipt = value
        }
        guard sourceStillMatches() else {
            OfficeBackupHistoryService.rollbackBackup(receipt)
            return
        }
        guard let applied = DocxTextPatcher.update(file: fileURL, partEdits: list,
                                                    cellEdits: cells),
              applied > 0 else {
            OfficeBackupHistoryService.rollbackBackup(receipt)
            errorText = String(localized: "Could not update this .docx in place; nothing changed.")
            return
        }
        OfficeBackupHistoryService.commitBackup(receipt)
        onSaved()
        dismiss()
    }

    private func saveCopy() {
        guard let snapshot = sourceSnapshot else { return }
        let list = changed
        let cells = changedCells
        guard !list.isEmpty || !cells.isEmpty else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileURL.deletingPathExtension().lastPathComponent
            + "-copy." + fileURL.pathExtension
        panel.allowedContentTypes = [UTType(filenameExtension: fileURL.pathExtension) ?? .data]
        guard panel.runModal() == .OK, let output = panel.url else { return }
        let ok = snapshot.saveCopy(to: output) { work in
            (DocxTextPatcher.update(file: work, partEdits: list, cellEdits: cells) ?? 0) > 0
        }
        if ok {
            onSaved()
            dismiss()
        } else {
            errorText = String(localized: "Could not save a copy.")
        }
    }
}
