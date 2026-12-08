import SwiftUI
import ImageIO
import PDFKit
import QuickLook
import UniformTypeIdentifiers

private extension TaskDocument {
    var fileType: UTType? {
        let ext = fileExtension ?? (name as NSString).pathExtension
        return ext.isEmpty ? nil : UTType(filenameExtension: ext)
    }

    var fileIcon: String {
        if fileType?.conforms(to: .image) == true { return "photo" }
        if fileType?.conforms(to: .pdf) == true || readable { return "doc.text" }
        if fileType?.conforms(to: .archive) == true { return "archivebox" }
        return "doc"
    }
}

struct TaskDocumentList: View {
    @EnvironmentObject private var model: AppModel
    let documents: [TaskDocument]
    let count: Int
    let workflow: String
    @Binding var opened: TaskDocument?
    @State private var additional: [TaskDocument] = []
    @State private var hasMore: Bool?
    @State private var catalogGeneration = UUID()
    @State private var showingAllLoaded = false
    @State private var loading = false
    @State private var loadError: Error?

    var body: some View {
        let all = documents + additional
        let hasPreview = !showingAllLoaded && all.count > 3
        let visible = hasPreview ? Array(all.prefix(3)) : all
        let canLoadMore = documents.first?.downloadable != nil && (hasMore ?? (all.count < count))
        VStack(alignment: .leading, spacing: 7) {
            VStack(spacing: 0) {
                ForEach(visible) { document in
                    if document.id != visible.first?.id {
                        Divider()
                            .overlay(RTTheme.line)
                            .padding(.leading, 60)
                            .padding(.trailing, 10)
                    }
                    Button {
                        opened = document
                    } label: {
                        TaskDocumentRow(document: document)
                    }
                    .buttonStyle(.plain)
                    .disabled(!document.readable && document.downloadable != true)
                }
            }
            .background(RTTheme.card, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(RTTheme.line))
            if hasPreview || canLoadMore {
                Button {
                    showingAllLoaded = true
                    if canLoadMore { Task { await loadMore(before: all.last?.id) } }
                } label: {
                    if loading {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(hasPreview ? MobileLocalization.text("document.preview.l067", "查看全部") : MobileLocalization.text("document.preview.l068", "加载更多"))
                    }
                }
                .font(.footnote.weight(.medium))
                .tint(RTTheme.ink2)
                .disabled(loading)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            if let loadError {
                Text(loadError.localizedDescription).font(.footnote).foregroundStyle(RTTheme.sub)
            }
        }
        .onChange(of: documents.map(\.id)) {
            additional = []
            hasMore = nil
            catalogGeneration = UUID()
            loadError = nil
        }
    }

    private func loadMore(before: String?) async {
        let generation = catalogGeneration
        loading = true
        defer { loading = false }
        do {
            let page = try await model.listTaskFiles(workflow: workflow, before: before)
            guard generation == catalogGeneration else { return }
            let seen = Set((documents + additional).map(\.id))
            additional.append(contentsOf: page.items.filter { !seen.contains($0.id) })
            hasMore = page.hasMore
            loadError = nil
        } catch {
            guard generation == catalogGeneration else { return }
            loadError = error
        }
    }
}

private struct TaskDocumentRow: View {
    let document: TaskDocument

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: document.fileIcon)
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(RTTheme.ink2)
                .frame(width: 38, height: 38)
                .background(RTTheme.sectionHeader, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(document.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(RTTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if !document.readable && document.downloadable != true {
                    Text(MobileLocalization.text("document.preview.l069", "在电脑上打开"))
                        .font(.caption)
                        .foregroundStyle(RTTheme.ink2)
                } else if document.isTaskReport {
                    Text(MobileLocalization.text("document.preview.l070", "任务报告"))
                        .font(.caption2)
                        .foregroundStyle(RTTheme.ink2)
                } else if document.downloadable == true && document.size > 0 {
                    Text(document.sizeLabel)
                        .font(.caption2)
                        .foregroundStyle(RTTheme.ink2)
                }
            }
            Spacer(minLength: 8)
            if document.readable || document.downloadable == true {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(RTTheme.sub)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

struct DocumentReaderView: View {
    let document: TaskDocument

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var content: MobileDocumentContent?
    @State private var loadError: Error?
    @State private var loadingMore = false
    @State private var download: Task<Void, Never>?
    @State private var downloaded: DownloadedTaskFile?
    @State private var downloadError: Error?
    @State private var bytesReceived = 0
    @State private var transferSize: Int?
    @State private var paused = false
    @State private var preparingShare = false
    @State private var showsShare = false
    @State private var shareError: Error?

    private var automaticallyPreviews: Bool {
        document.fileType?.conforms(to: .image) == true || document.fileType?.conforms(to: .pdf) == true
    }

    var body: some View {
        NavigationStack {
            Group {
                if !document.readable {
                    fileContent
                } else if let content {
                    loaded(content)
                } else if loadError != nil {
                    failureView
                } else {
                    loadingView
                }
            }
            .background(RTTheme.page)
            .navigationTitle(downloaded?.name ?? document.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if document.readable && document.downloadable == true {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(action: shareOriginal) {
                            Label(MobileLocalization.text("document.preview.l071", "分享"), systemImage: "square.and.arrow.up")
                                .labelStyle(.iconOnly)
                                .opacity(preparingShare ? 0 : 1)
                                .overlay {
                                    if preparingShare { ProgressView().controlSize(.small) }
                                }
                        }
                        .accessibilityLabel(preparingShare ? MobileLocalization.text("document.preview.l072", "正在准备分享") : MobileLocalization.text("document.preview.l073", "分享"))
                        .disabled(preparingShare)
                    }
                } else if let downloaded, automaticallyPreviews {
                    ToolbarItem(placement: .topBarLeading) {
                        ShareLink(item: downloaded.url) {
                            Label(MobileLocalization.text("document.preview.l074", "分享"), systemImage: "square.and.arrow.up")
                                .labelStyle(.iconOnly)
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(MobileLocalization.text("document.preview.l075", "完成")) { dismiss() }
                }
            }
            .alert(MobileLocalization.text("document.preview.l076", "无法分享文件"), isPresented: Binding(
                get: { shareError != nil },
                set: { if !$0 { shareError = nil } }
            )) {
                Button(MobileLocalization.text("document.preview.l077", "好"), role: .cancel) {}
            } message: {
                Text(shareError?.localizedDescription ?? "")
            }
            .sheet(isPresented: $showsShare) {
                if let downloaded {
                    OriginalFileShare(url: downloaded.url) { showsShare = false }
                        .presentationDetents([.medium, .large])
                }
            }
        }
        .task {
            if document.readable {
                await load()
            } else if document.downloadable == true && automaticallyPreviews {
                startDownload()
            }
        }
        .onDisappear { download?.cancel() }
    }

    @ViewBuilder
    private var fileContent: some View {
        if let downloaded, document.fileType?.conforms(to: .pdf) == true, let pdf = PDFDocument(url: downloaded.url) {
            TaskPDFPreview(document: pdf)
        } else if let downloaded, document.fileType?.conforms(to: .image) == true,
                  let image = taskPreviewImage(downloaded.url) {
            TaskImagePreview(image: image)
        } else if let downloaded, document.fileType?.conforms(to: .image) == true,
                  QLPreviewController.canPreview(downloaded.url as NSURL) {
            TaskFilePreview(url: downloaded.url)
        } else {
            RTCenteredState {
                VStack(spacing: 14) {
                    Image(systemName: document.fileIcon)
                        .font(.system(size: 38, weight: .regular))
                        .foregroundStyle(RTTheme.ink2)
                    if let downloaded {
                        ShareLink(item: downloaded.url) {
                            Label(MobileLocalization.text("document.download.l078", "分享或存储文件"), systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(RTActionStyle(kind: .primary))
                    } else if download != nil {
                        downloadProgress
                        Button(MobileLocalization.text("document.download.l079", "暂停下载")) { download?.cancel() }.foregroundStyle(RTTheme.ink2)
                    } else {
                        if let downloadError {
                            Text(downloadError.localizedDescription).font(.footnote).foregroundStyle(RTTheme.sub)
                                .multilineTextAlignment(.center)
                        }
                        Button(paused || bytesReceived > 0 ? MobileLocalization.text("document.download.l080", "继续下载") : MobileLocalization.text("document.download.l081", "下载原件")) { startDownload() }
                            .buttonStyle(RTActionStyle(kind: .primary))
                    }
                }
                .frame(maxWidth: 300)
                .padding(.horizontal, 18)
            }
        }
    }

    @ViewBuilder
    private var downloadProgress: some View {
        if let size = transferSize, size > 0 {
            ProgressView(value: Double(bytesReceived), total: Double(size)) {
                Text(MobileLocalization.text("document.download.l082", "正在下载")).font(.footnote)
            } currentValueLabel: {
                Text(MobileLocalization.text("document.download.progress", "%@ / %@",
                    Int64(bytesReceived).formatted(.byteCount(style: .file).locale(MobileLocalization.locale)),
                    Int64(size).formatted(.byteCount(style: .file).locale(MobileLocalization.locale))))
                    .font(.caption.monospacedDigit()).foregroundStyle(RTTheme.sub)
            }
            .tint(RTTheme.ink)
        } else {
            ProgressView(MobileLocalization.text("document.download.l083", "正在连接电脑")).font(.footnote).foregroundStyle(RTTheme.sub)
        }
    }

    private func shareOriginal() {
        if let downloaded, FileManager.default.fileExists(atPath: downloaded.url.path) {
            showsShare = true
        } else {
            startDownload(forSharing: true)
        }
    }

    private func startDownload(forSharing: Bool = false) {
        guard download == nil else { return }
        preparingShare = forSharing
        paused = false
        downloadError = nil
        download = Task {
            defer {
                download = nil
                preparingShare = false
            }
            do {
                let file = try await model.downloadTaskFile(document) { received, total in
                    await MainActor.run {
                        bytesReceived = received
                        transferSize = total
                    }
                }
                try Task.checkCancellation()
                downloaded = file
                if forSharing { showsShare = true }
            } catch {
                if Task.isCancelled {
                    paused = true
                } else if forSharing {
                    shareError = error
                } else {
                    downloadError = error
                }
            }
        }
    }

    private func loaded(_ content: MobileDocumentContent) -> some View {
        GeometryReader { viewport in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if content.truncated, !content.message.isEmpty {
                        Label(content.message, systemImage: "exclamationmark.circle")
                            .font(.caption2)
                            .foregroundStyle(RTTheme.sub)
                    }

                    ForEach(Array(MarkdownBlock.parse(content.content).enumerated()), id: \.offset) { item in
                        MarkdownBlockView(block: item.element)
                    }

                    if let offset = content.nextOffset {
                        readingFooter(offset: offset, viewportHeight: viewport.size.height)
                    }
                }
                .textSelection(.enabled)
                .padding(.horizontal, 20)
                .padding(.top, 38)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .coordinateSpace(name: "documentReader")
        }
    }

    @ViewBuilder
    private func readingFooter(offset: Int, viewportHeight: CGFloat) -> some View {
        if let loadError {
            VStack(alignment: .leading, spacing: 6) {
                Text(loadError.localizedDescription).font(.footnote).foregroundStyle(RTTheme.sub)
                Button(MobileLocalization.text("document.preview.l084", "重试")) { self.loadError = nil }.font(.footnote)
            }
        } else {
            GeometryReader { marker in
                let position = marker.frame(in: .named("documentReader")).minY
                let next = position <= viewportHeight + 160 ? offset : nil
                HStack {
                    Spacer()
                    if loadingMore {
                        ProgressView().controlSize(.small)
                            .accessibilityLabel(MobileLocalization.text("document.preview.l085", "正在读取后续内容"))
                    }
                    Spacer()
                }
                .task(id: next) {
                    if let next { await loadNext(offset: next) }
                }
            }
            .frame(height: 24)
        }
    }

    private var loadingView: some View {
        ProgressView(MobileLocalization.text("document.preview.l086", "正在读取文档"))
            .font(.footnote)
            .foregroundStyle(RTTheme.sub)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var failureView: some View {
        RTCenteredState {
            RTLoadFailure(title: MobileLocalization.text("document.preview.l087", "无法读取文档")) { await load() }
        }
    }

    private func loadNext(offset: Int) async {
        guard !loadingMore, let previous = content, previous.nextOffset == offset else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            var page = try await model.readDocument(document, offset: offset)
            try Task.checkCancellation()
            if let next = page.nextOffset, next <= offset { throw RunTeamsServiceError.invalidResponse }
            page.content = previous.content + page.content
            content = page
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error }
        }
    }

    private func load() async {
        do {
            content = try await model.readDocument(document)
            loadError = nil
        } catch {
            content = nil
            loadError = error
        }
    }

}

private struct OriginalFileShare: UIViewControllerRepresentable {
    let url: URL
    let onFinish: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let share = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        share.completionWithItemsHandler = { _, _, _, _ in onFinish() }
        return share
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct TaskPDFPreview: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.accessibilityIdentifier = "task-pdf-preview"
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = UIColor(RTTheme.page)
        view.document = document
        view.autoScales = true
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
}

private func taskPreviewImage(_ url: URL) -> UIImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let options = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: 4096,
    ] as CFDictionary
    guard let preview = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
    return UIImage(cgImage: preview)
}

private struct TaskImagePreview: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> PreviewScrollView {
        PreviewScrollView(image: image)
    }

    func updateUIView(_ view: PreviewScrollView, context: Context) {}

    final class PreviewScrollView: UIScrollView, UIScrollViewDelegate {
        private let imageView: UIImageView

        init(image: UIImage) {
            imageView = UIImageView(image: image)
            super.init(frame: .zero)
            backgroundColor = UIColor(RTTheme.page)
            imageView.contentMode = .scaleAspectFit
            imageView.isAccessibilityElement = true
            imageView.accessibilityIdentifier = "task-image-preview"
            imageView.accessibilityLabel = MobileLocalization.text("document.preview.l088", "图片预览")
            addSubview(imageView)
            maximumZoomScale = 4
            delegate = self
        }

        required init?(coder: NSCoder) { return nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            if zoomScale == 1 && imageView.frame.size != bounds.size {
                imageView.frame = CGRect(origin: .zero, size: bounds.size)
                contentSize = bounds.size
            }
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
    }
}

private struct TaskFilePreview: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
            url as NSURL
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
