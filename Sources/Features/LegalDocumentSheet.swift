import Combine
import SwiftUI
import WebKit

enum LegalDocument: String, Identifiable {
    case privacy
    case terms

    var id: Self { self }
    var url: URL { URL(string: "https://runteams.ai/\(rawValue)")! }

    var title: String {
        switch self {
        case .privacy: MobileLocalization.text("settings.legal.l040", "隐私政策")
        case .terms: MobileLocalization.text("settings.legal.l041", "服务条款")
        }
    }
}

struct LegalDocumentSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var page: LegalDocumentPage

    init(document: LegalDocument) {
        _page = StateObject(wrappedValue: LegalDocumentPage(document: document))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                LegalDocumentWebView(webView: page.webView)
                    .opacity(page.state == .loaded ? 1 : 0)
                    .accessibilityHidden(page.state != .loaded)
                switch page.state {
                case .loading:
                    ProgressView(MobileLocalization.text("settings.legal.l042", "正在加载"))
                case .loaded:
                    EmptyView()
                case .failed:
                    ContentUnavailableView {
                        Label(MobileLocalization.text("settings.legal.l043", "网页无法加载"), systemImage: "exclamationmark.circle")
                    } actions: {
                        Button(MobileLocalization.text("settings.legal.l044", "重新加载")) { page.load() }
                            .buttonStyle(.bordered)
                    }
                }
            }
            .background(RTTheme.page)
            .navigationTitle(page.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if page.canGoBack {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(MobileLocalization.text("settings.legal.l045", "返回上一页"), systemImage: "chevron.left") { page.webView.goBack() }
                            .labelStyle(.iconOnly)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(MobileLocalization.text("settings.legal.l046", "关闭"), systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                }
            }
        }
    }
}

private struct LegalDocumentWebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ webView: WKWebView, context: Context) {}
}

@MainActor
private final class LegalDocumentPage: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    enum State { case loading, loaded, failed }

    @Published private(set) var state = State.loading
    @Published private(set) var title: String
    @Published private(set) var canGoBack = false
    let webView: WKWebView
    private let document: LegalDocument
    private var request: URLRequest
    private var navigationObserver: AnyCancellable?

    init(document: LegalDocument) {
        self.document = document
        title = document.title
        request = URLRequest(url: document.url)
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        navigationObserver = webView.publisher(for: \.url)
            .combineLatest(webView.publisher(for: \.canGoBack))
            .sink { [weak self] url, canGoBack in
                self?.updateNavigation(url: url, canGoBack: canGoBack)
            }
        load()
    }

    func load() {
        state = .loading
        webView.load(request)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url, url.scheme == "https" || url.scheme == "http" else {
            if action.navigationType == .linkActivated, let url = action.request.url, url.scheme == "mailto" {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
            return .cancel
        }
        if action.targetFrame?.isMainFrame == true {
            request = action.request
        }
        return .allow
    }

    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if action.targetFrame == nil {
            webView.load(action.request)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation?) {
        state = .loading
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
        state = .loaded
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: Error) {
        handleNavigationFailure(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: Error) {
        handleNavigationFailure(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        state = .failed
    }

    private func updateNavigation(url: URL?, canGoBack: Bool) {
        if let url {
            let legalDocument = url.host == document.url.host ? LegalDocument(rawValue: url.lastPathComponent) : nil
            title = legalDocument?.title ?? url.host ?? document.title
        }
        self.canGoBack = canGoBack
    }

    private func handleNavigationFailure(_ error: Error) {
        let error = error as NSError
        guard error.domain != NSURLErrorDomain || error.code != NSURLErrorCancelled else { return }
        state = .failed
    }
}
