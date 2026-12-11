import SwiftUI
import WebKit
import Network
import UIKit

private enum SafeerAppKind {
    static var isArabic: Bool { Locale.current.language.languageCode?.identifier == "ar" }
    #if DRIVER_APP
    static let startPath = "/driver"
    #else
    static let startPath = "/marketplace"
    #endif
    static var title: String {
        #if DRIVER_APP
        return isArabic ? "سفير للسائق" : "Safeer Driver"
        #else
        return isArabic ? "سفير للحجز" : "Safeer Booking"
        #endif
    }
    static let origin = URL(string: "https://safeer.mohbaba.online")!

    static func text(_ english: String, _ arabic: String) -> String {
        isArabic ? arabic : english
    }
}

@main
struct SafeerApp: App {
    var body: some Scene { WindowGroup { SafeerHome() } }
}

@MainActor
final class NetworkState: ObservableObject {
    @Published private(set) var connected = false
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "sd.safeer.network")
    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in self?.connected = path.status == .satisfied }
        }
        monitor.start(queue: queue)
    }
    deinit { monitor.cancel() }
}

struct SafeerHome: View {
    @StateObject private var network = NetworkState()
    @State private var webView: WKWebView?
    @State private var loading = true
    @State private var failed = false
    @State private var canGoBack = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image("SafeerMark").resizable().scaledToFit().frame(width: 40, height: 40)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(SafeerAppKind.title).font(.headline)
                    Text(network.connected ? SafeerAppKind.text("Network available", "الشبكة متاحة") :
                         SafeerAppKind.text("No network connection", "لا يوجد اتصال بالشبكة"))
                        .font(.caption).foregroundStyle(network.connected ? .secondary : .orange)
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
            }.padding(.horizontal, 16).padding(.vertical, 12).background(.regularMaterial)

            ZStack {
                if let webView {
                    SafeerWebView(webView: webView, loading: $loading, failed: $failed,
                                  canGoBack: $canGoBack)
                } else { ProgressView(SafeerAppKind.text("Loading Safeer...", "جارٍ تحميل سفير...")) }
                if failed {
                    VStack(spacing: 14) {
                        Image(systemName: "wifi.exclamationmark").font(.system(size: 34))
                        Text(SafeerAppKind.text("Safeer could not connect", "تعذّر الاتصال بسفير"))
                            .font(.headline)
                        Text(network.connected
                             ? SafeerAppKind.text("Check your connection and try again.", "تحقق من اتصالك وحاول مرة أخرى.")
                             : SafeerAppKind.text("Reconnect to the internet, then try again.", "أعد الاتصال بالإنترنت ثم حاول مرة أخرى."))
                            .multilineTextAlignment(.center).foregroundStyle(.secondary)
                        Button(SafeerAppKind.text("Try again", "حاول مرة أخرى")) { retry() }
                            .buttonStyle(.borderedProminent)
                    }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(uiColor: .systemBackground))
                }
            }

            HStack {
                Button { webView?.goBack() } label: { Image(systemName: "chevron.left") }
                    .disabled(!canGoBack)
                Spacer()
                Button { retry() } label: { Image(systemName: "arrow.clockwise") }
                Spacer()
                Button { shareCurrentPage() } label: { Image(systemName: "square.and.arrow.up") }
            }.font(.system(size: 17, weight: .medium)).padding(.horizontal, 28).padding(.vertical, 13)
                .background(.regularMaterial)
        }.background(Color(uiColor: .systemBackground)).task { createWebViewIfNeeded() }
    }

    private func createWebViewIfNeeded() {
        guard webView == nil else { return }
        let view = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        view.allowsBackForwardNavigationGestures = true
        view.scrollView.contentInsetAdjustmentBehavior = .automatic
        webView = view
        view.load(URLRequest(url: SafeerAppKind.origin.appending(path: SafeerAppKind.startPath)))
    }
    private func retry() {
        failed = false
        if let webView, webView.url != nil { webView.reload() } else { createWebViewIfNeeded() }
    }
    private func shareCurrentPage() {
        guard let url = webView?.url,
              let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = scene.keyWindow?.rootViewController else { return }
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        var presenter = root
        while let presented = presenter.presentedViewController { presenter = presented }
        controller.popoverPresentationController?.sourceView = presenter.view
        controller.popoverPresentationController?.sourceRect = CGRect(x: presenter.view.bounds.midX,
                                                                       y: presenter.view.bounds.maxY - 1,
                                                                       width: 1, height: 1)
        presenter.present(controller, animated: true)
    }
}

struct SafeerWebView: UIViewRepresentable {
    let webView: WKWebView
    @Binding var loading: Bool
    @Binding var failed: Bool
    @Binding var canGoBack: Bool
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> WKWebView {
        webView.navigationDelegate = context.coordinator
        return webView
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let parent: SafeerWebView
        init(_ parent: SafeerWebView) { self.parent = parent }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { decisionHandler(.cancel); return }
            if url.scheme == "https", url.host == SafeerAppKind.origin.host,
               (url.port == nil || url.port == 443), url.user == nil, url.password == nil {
                decisionHandler(.allow)
            } else {
                if ["https", "http", "mailto", "tel"].contains(url.scheme?.lowercased() ?? "") {
                    UIApplication.shared.open(url)
                }
                decisionHandler(.cancel)
            }
        }
        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            parent.loading = true; parent.failed = false; parent.canGoBack = webView.canGoBack
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.loading = false; parent.failed = false; parent.canGoBack = webView.canGoBack
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.loading = false; parent.failed = true; parent.canGoBack = webView.canGoBack
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            parent.loading = false; parent.failed = true; parent.canGoBack = webView.canGoBack
        }
    }
}

private extension UIWindowScene {
    var keyWindow: UIWindow? { windows.first(where: \.isKeyWindow) }
}
