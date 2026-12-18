import AppKit
import SwiftUI
import WebKit

/// Visar en lags HTML-fil ur bundlen och sköter ankare, länkar, sökning och textstorlek.
struct LawWebView: NSViewRepresentable {
    let law: Law
    let lawsDirectory: URL
    /// Byts när lagfilerna har uppdaterats, så att lagen laddas om.
    let contentVersion: UUID
    let scrollRequest: ScrollRequest?
    let findRequest: FindRequest?
    let fontSize: Double
    /// Färgschema, sätts som data-tema på sidan ("klassisk", "oxblod", "koppar").
    let tema: String
    let onLagbokLink: (URL) -> Void
    let onInternalAnchor: (String) -> Void
    let onFindResult: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = WKUserContentController()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsMagnification = false
        webView.allowsBackForwardNavigationGestures = false
        webView.setAccessibilityLabel("Lagtext")
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.update(webView, with: self)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        private var parent: LawWebView?
        private var loadedLawID: Law.ID?
        private var loadedVersion: UUID?
        private var loadedFileURL: URL?
        private var isLoaded = false
        private var pendingAnchor: String?
        private var handledScrollToken: UUID?
        private var handledFindToken: UUID?
        private var appliedFontSize: Double?
        private var appliedTema: String?

        func update(_ webView: WKWebView, with view: LawWebView) {
            parent = view
            installFontScript(in: webView, size: view.fontSize, tema: view.tema)

            if loadedLawID != view.law.id || loadedVersion != view.contentVersion {
                load(view.law, in: webView, request: view.scrollRequest)
            } else if let request = view.scrollRequest, request.token != handledScrollToken, request.lawID == view.law.id {
                handledScrollToken = request.token
                if isLoaded {
                    scroll(webView, to: request.anchor)
                } else {
                    pendingAnchor = request.anchor
                }
            }

            if isLoaded, appliedTema != view.tema {
                appliedTema = view.tema
                webView.evaluateJavaScript("document.documentElement.dataset.tema = '\(view.tema)'")
            }

            if isLoaded, appliedFontSize != view.fontSize {
                applyFontSize(view.fontSize, in: webView)
            }

            if isLoaded, let find = view.findRequest, find.token != handledFindToken {
                handledFindToken = find.token
                perform(find, in: webView)
            }
        }

        private func load(_ law: Law, in webView: WKWebView, request: ScrollRequest?) {
            guard let parent else { return }
            loadedLawID = law.id
            loadedVersion = parent.contentVersion
            isLoaded = false
            appliedFontSize = nil
            handledScrollToken = request?.token
            pendingAnchor = request?.lawID == law.id ? request?.anchor : nil
            let url = parent.lawsDirectory.appending(path: law.fil)
            loadedFileURL = url
            webView.loadFileURL(url, allowingReadAccessTo: parent.lawsDirectory)
        }

        // MARK: Textstorlek

        private var installedScriptKey: String?

        /// Sätter textstorleken redan innan sidan ritas, så att den inte hoppar vid laddning.
        private func installFontScript(in webView: WKWebView, size: Double, tema: String) {
            let key = "\(size)|\(tema)"
            guard installedScriptKey != key else { return }
            installedScriptKey = key
            let controller = webView.configuration.userContentController
            controller.removeAllUserScripts()
            // Dagens datum skickas med så att lagbok.js och kapitellistan alltid är överens
            // (och så att ett simulerat datum, se Validity.today, gäller även lagtexten).
            let source = """
            document.documentElement.style.setProperty('--base-size', '\(Int(size))px');
            document.documentElement.dataset.tema = '\(tema)';
            window.lagbokIdag = '\(Validity.today())';
            """
            controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }

        /// Ändrar textstorleken men behåller paragrafen överst i fönstret på samma plats.
        private func applyFontSize(_ size: Double, in webView: WKWebView) {
            appliedFontSize = size
            let js = """
            (function(px) {
              var root = document.documentElement;
              if (root.style.getPropertyValue('--base-size') === px) { return; }
              var anchor = null, offset = 0;
              var els = document.querySelectorAll('.paragraf, .kapitel, h3');
              for (var i = 0; i < els.length; i++) {
                var r = els[i].getBoundingClientRect();
                if (r.bottom > 0 && r.height > 0) { anchor = els[i]; offset = r.top; break; }
              }
              root.style.setProperty('--base-size', px);
              if (anchor) { window.scrollBy(0, anchor.getBoundingClientRect().top - offset); }
            })('\(Int(size))px')
            """
            webView.evaluateJavaScript(js)
        }

        // MARK: Skrollning

        private func scroll(_ webView: WKWebView, to anchor: String?) {
            guard let anchor, anchor.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil else {
                webView.evaluateJavaScript("window.scrollTo(0, 0)")
                return
            }
            let js = """
            (function(id) {
              if (window.lagbok) { return window.lagbok.scrollTo(id); }
              var el = document.getElementById(id);
              if (el) { el.scrollIntoView(); return true; }
              return false;
            })('\(anchor)')
            """
            webView.evaluateJavaScript(js)
        }

        // MARK: Sökning

        private func perform(_ find: FindRequest, in webView: WKWebView) {
            let configuration = WKFindConfiguration()
            configuration.backwards = find.backwards
            configuration.caseSensitive = false
            configuration.wraps = true
            webView.find(find.text, configuration: configuration) { [weak self] result in
                self?.parent?.onFindResult(result.matchFound)
            }
        }

        // MARK: WKNavigationDelegate

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            guard let parent else { return }
            appliedTema = parent.tema // satt av användarskriptet redan vid laddning
            applyFontSize(parent.fontSize, in: webView)
            scroll(webView, to: pendingAnchor)
            pendingAnchor = nil
            if let find = parent.findRequest, find.token != handledFindToken {
                handledFindToken = find.token
                perform(find, in: webView)
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            switch url.scheme?.lowercased() {
            case "lagbok":
                decisionHandler(.cancel)
                parent?.onLagbokLink(url)

            case "file":
                // Ankarlänk inom samma lag: låt WebKit skrolla (lagbok.js öppnar <details>).
                if navigationAction.navigationType == .linkActivated,
                   let fragment = url.fragment(percentEncoded: false),
                   let loaded = loadedFileURL,
                   url.standardizedFileURL.path == loaded.standardizedFileURL.path {
                    decisionHandler(.allow)
                    parent?.onInternalAnchor(fragment)
                } else if navigationAction.navigationType == .other || url.standardizedFileURL.path == loadedFileURL?.standardizedFileURL.path {
                    decisionHandler(.allow)
                } else {
                    decisionHandler(.cancel)
                }

            case "http", "https", "mailto":
                decisionHandler(.cancel)
                if navigationAction.navigationType == .linkActivated {
                    NSWorkspace.shared.open(url)
                }

            default:
                decisionHandler(.allow)
            }
        }
    }
}
