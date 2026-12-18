import SwiftUI
import WebKit

/// Fönstret "Om Lagbok": en allmän beskrivning av appen (om-lagbok.html i bundlen),
/// i samma bokstil och färgschema som lagtexten.
struct OmLagbokView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        OmLagbokWebView(tema: model.färgschema.rawValue, version: Self.version, lagtextPer: model.lawsGenerated)
            .frame(minWidth: 480, idealWidth: 620, minHeight: 420, idealHeight: 720)
            .background(Theme.paper)
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let bygge = info?["CFBundleVersion"] as? String ?? "?"
        return "Version \(version) (\(bygge))"
    }
}

private struct OmLagbokWebView: NSViewRepresentable {
    let tema: String
    let version: String
    let lagtextPer: String?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        let katalog = LawStore.bundledDirectory
        webView.loadFileURL(katalog.appending(path: "om-lagbok.html"), allowingReadAccessTo: katalog)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.skript = skript
        if context.coordinator.laddad { webView.evaluateJavaScript(skript) }
    }

    private var skript: String {
        var rad = version
        if let lagtextPer { rad += " · uppdaterad \(lagtextPer)" }
        let text = rad.replacingOccurrences(of: "'", with: "\\'")
        return "document.documentElement.dataset.tema = '\(tema)';"
            + "document.getElementById('version').textContent = '\(text)';"
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var skript = ""
        var laddad = false

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            laddad = true
            webView.evaluateJavaScript(skript)
        }

        /// Sidan har inga länkar ut; allt annat än själva sidan öppnas i webbläsaren.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated, let url = action.request.url {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }
    }
}
