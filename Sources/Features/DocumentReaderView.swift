import SwiftUI

/// 审批要能读到在批什么。
/// 正文不进快照同步，点开时才通过一条签名指令按需取回；手机上只读、可批注，不做编辑与导出。
struct TaskDocumentSection: View {
    let documents: [TaskDocument]
    @Binding var opened: TaskDocument?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("交付产物 \(documents.count)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(RTTheme.ink2)
                .accessibilityAddTraits(.isHeader)
            TaskDocumentList(documents: documents, opened: $opened)
        }
    }
}

struct TaskDocumentList: View {
    let documents: [TaskDocument]
    @Binding var opened: TaskDocument?

    var body: some View {
        VStack(spacing: 2) {
            ForEach(documents) { document in
                Button {
                    opened = document
                } label: {
                    TaskDocumentRow(document: document)
                }
                .buttonStyle(.plain)
                .disabled(!document.readable)
            }
        }
    }
}

private struct TaskDocumentRow: View {
    let document: TaskDocument

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: document.readable ? "doc.text" : "shippingbox")
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(RTTheme.ink2)
                .frame(width: 38, height: 38)
                .background(RTTheme.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(document.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(RTTheme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(document.readable ? document.detailLabel : "\(document.detailLabel)，只能在电脑上打开")
                    .font(.caption)
                    .foregroundStyle(RTTheme.sub)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            Spacer(minLength: 8)
            if document.readable {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(RTTheme.faint)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

struct DocumentReaderView: View {
    let document: TaskDocument

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var content: MobileDocumentContent?
    @State private var loadError: String?
    @State private var loadingMore = false

    var body: some View {
        NavigationStack {
            Group {
                if let content {
                    loaded(content)
                } else if let loadError {
                    failure(loadError)
                } else {
                    ProgressView("正在从电脑取这份文档…")
                        .font(.system(size: 13))
                        .foregroundStyle(RTTheme.sub)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(RTTheme.canvas)
            .navigationTitle(document.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .task { await load() }
    }

    private func loaded(_ content: MobileDocumentContent) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(document.detailLabel)
                    .font(RTFont.mono(11))
                    .foregroundStyle(RTTheme.sub)

                if content.truncated, !content.message.isEmpty {
                    HStack(spacing: 7) {
                        Image(systemName: "exclamationmark.circle").font(.system(size: 12))
                        Text(content.message).font(.caption2)
                    }
                    .foregroundStyle(RTTheme.sub)
                    .padding(.top, 12)
                }

                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(MarkdownBlock.parse(content.content).enumerated()), id: \.offset) { item in
                        MarkdownBlockView(block: item.element)
                    }
                }
                .textSelection(.enabled)
                .padding(.top, 18)
                .frame(maxWidth: .infinity, alignment: .leading)

                if let offset = content.nextOffset {
                    Button(loadingMore ? "正在读取…" : "继续阅读") {
                        Task { await loadNext(after: content, offset: offset) }
                    }.disabled(loadingMore).padding(.top, 16)
                    if let loadError { Text(loadError).font(.footnote) }
                }

                HStack(spacing: 7) {
                    Image(systemName: "lock.shield").font(.system(size: 12))
                    Text("手机上只读。编辑和导出在电脑端。").font(.caption2)
                }
                .foregroundStyle(RTTheme.faint)
                .padding(.top, 22)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func failure(_ message: String) -> some View {
        RTLoadFailure(title: "文档暂时无法加载", size: .modal) { await load() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func loadNext(after previous: MobileDocumentContent, offset: Int) async {
        guard !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            var page = try await model.readDocument(document, offset: offset)
            page.content = previous.content + page.content
            content = page
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func load() async {
        do {
            content = try await model.readDocument(document)
            loadError = nil
        } catch {
            content = nil
            loadError = error.localizedDescription
        }
    }

}

/// 手机上的 Markdown 呈现：只覆盖报告里真正会出现的块——标题、列表、表格、引用、代码、段落。
/// 不引入渲染依赖，行内加粗/斜体/代码交给 AttributedString。
enum MarkdownBlock: Hashable {
    case heading(level: Int, text: String)
    case bullet(text: String)
    case numbered(index: String, text: String)
    case quote(text: String)
    case code(text: String)
    case table(rows: [[String]])
    case rule
    case paragraph(text: String)

    static func parse(_ raw: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var code: [String] = []
        var table: [[String]] = []
        var inCode = false

        func flushParagraph() {
            let text = paragraph.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { blocks.append(.paragraph(text: text)) }
            paragraph = []
        }
        func flushTable() {
            if !table.isEmpty { blocks.append(.table(rows: table)) }
            table = []
        }

        for rawLine in raw.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                if inCode {
                    blocks.append(.code(text: code.joined(separator: "\n")))
                    code = []
                }
                inCode.toggle()
                continue
            }
            if inCode { code.append(line); continue }

            if trimmed.hasPrefix("|") {
                flushParagraph()
                let cells = trimmed
                    .trimmingCharacters(in: CharacterSet(charactersIn: "|"))
                    .split(separator: "|", omittingEmptySubsequences: false)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                // 分隔行只是表格语法，不是内容
                if cells.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }) { continue }
                table.append(cells)
                continue
            }
            flushTable()

            if trimmed.isEmpty { flushParagraph(); continue }
            if trimmed.hasPrefix("#") {
                flushParagraph()
                let level = trimmed.prefix(while: { $0 == "#" }).count
                let text = trimmed.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                blocks.append(.heading(level: min(level, 3), text: text))
                continue
            }
            if trimmed == "---" || trimmed == "***" {
                flushParagraph()
                blocks.append(.rule)
                continue
            }
            if trimmed.hasPrefix("> ") {
                flushParagraph()
                blocks.append(.quote(text: String(trimmed.dropFirst(2))))
                continue
            }
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                flushParagraph()
                blocks.append(.bullet(text: String(trimmed.dropFirst(2))))
                continue
            }
            if let dot = trimmed.firstIndex(of: "."),
               trimmed[trimmed.startIndex..<dot].allSatisfy(\.isNumber),
               trimmed.index(after: dot) < trimmed.endIndex,
               trimmed[trimmed.index(after: dot)] == " " {
                flushParagraph()
                blocks.append(.numbered(
                    index: String(trimmed[trimmed.startIndex..<dot]),
                    text: String(trimmed[trimmed.index(dot, offsetBy: 2)...])
                ))
                continue
            }
            paragraph.append(trimmed)
        }
        if inCode, !code.isEmpty { blocks.append(.code(text: code.joined(separator: "\n"))) }
        flushTable()
        flushParagraph()
        return blocks
    }
}

private func inlineMarkdown(_ text: String) -> AttributedString {
    (try? AttributedString(
        markdown: text,
        options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    )) ?? AttributedString(text)
}

struct MarkdownBlockView: View {
    let block: MarkdownBlock

    var body: some View {
        switch block {
        case .heading(let level, let text):
            Text(inlineMarkdown(text))
                .font(.system(size: level == 1 ? 21 : level == 2 ? 17.5 : 15.5, weight: .semibold))
                .foregroundStyle(RTTheme.ink)
                .padding(.top, level == 1 ? 6 : 10)
                .fixedSize(horizontal: false, vertical: true)
        case .paragraph(let text):
            Text(inlineMarkdown(text))
                .font(.system(size: 15))
                .foregroundStyle(RTTheme.ink2)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        case .bullet(let text):
            HStack(alignment: .top, spacing: 8) {
                Text("•").font(.system(size: 15)).foregroundStyle(RTTheme.faint)
                Text(inlineMarkdown(text))
                    .font(.system(size: 15))
                    .foregroundStyle(RTTheme.ink2)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .numbered(let index, let text):
            HStack(alignment: .top, spacing: 8) {
                Text("\(index).")
                    .font(RTFont.mono(13))
                    .foregroundStyle(RTTheme.faint)
                Text(inlineMarkdown(text))
                    .font(.system(size: 15))
                    .foregroundStyle(RTTheme.ink2)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .quote(let text):
            HStack(alignment: .top, spacing: 10) {
                Rectangle().fill(RTTheme.line2).frame(width: 2)
                Text(inlineMarkdown(text))
                    .font(.system(size: 14.5))
                    .foregroundStyle(RTTheme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .code(let text):
            Text(text)
                .font(RTFont.mono(12.5, .regular))
                .foregroundStyle(RTTheme.ink2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(11)
                .background(RTTheme.field, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        case .rule:
            Rectangle().fill(RTTheme.line).frame(height: 1).padding(.vertical, 4)
        case .table(let rows):
            MarkdownTableView(rows: rows)
        }
    }
}

private struct MarkdownTableView: View {
    let rows: [[String]]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { row in
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(Array(row.element.enumerated()), id: \.offset) { cell in
                            Text(inlineMarkdown(cell.element))
                                .font(.system(size: 13, weight: row.offset == 0 ? .semibold : .regular))
                                .foregroundStyle(row.offset == 0 ? RTTheme.ink : RTTheme.ink2)
                                .frame(minWidth: 78, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                        }
                    }
                    .background(row.offset == 0 ? RTTheme.field : Color.clear)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(RTTheme.line).frame(height: 1)
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(RTTheme.line, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
    }
}
