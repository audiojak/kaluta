import AppKit
import SwiftUI
import WebKit

/// The locked-down web view that renders a thread (spec §14.4): the email
/// runs no JavaScript (only the app's own, in a separate world), no
/// persistent storage, no navigation, links opened in the user's browser
/// after a phishing check, images only through our schemes.
struct MessageWebView: NSViewRepresentable {
    let html: String
    let allowRemoteImages: Bool
    /// ⌘+ and ⌘−: the page's zoom.
    var textScale: CGFloat = 1
    /// The web view once made; the main window's Tab loop registers it.
    var onCreated: ((WKWebView) -> Void)?
    /// Inline images by content id; the page reloads when more arrive.
    var inlineImages: [String: InlineImage] = [:]
    /// Open on the last message (the composer's view of a thread) rather
    /// than the top. The page itself still runs no script: this is the
    /// app's own call, after each load.
    var scrollToLatest = false
    /// With `scrollToLatest`: the message to start at instead of the latest.
    var scrollToMessageID: String?
    /// The page's height once laid out (and again as images arrive), for a
    /// view that grows to fit the email instead of scrolling it: a
    /// workflow's item, where the workflow keeps the one scroll.
    var onContentHeight: ((CGFloat) -> Void)?
    /// An attachment's link on its message's card was clicked: its id.
    var onAttachment: ((String) -> Void)?
    /// A message's own Reply, Reply all or Forward, with its id.
    var onMessageAction: ((EmailDocument.MessageAction, String) -> Void)?
    /// The message the user clicked (marked on the page across reloads),
    /// and the call when they click one. Given when the view is made, a
    /// small script of the app's own, in its own world, reports the click;
    /// the email itself still runs no script.
    var currentMessageID: String?
    var onCurrentMessage: ((String) -> Void)?
    /// The reader's conversation. Given, the page opens on its first open
    /// message (the oldest unread, else the latest) when that would be
    /// off the window, and keeps its place and what was opened or shut
    /// when the page is built again (a body or an image arrived).
    var threadKey: String?
    /// N and P: the message after or before the one being read.
    var step: MessageStep?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.preferences.isElementFullscreenEnabled = false
        config.setURLSchemeHandler(context.coordinator.remoteImages, forURLScheme: RemoteImageSchemeHandler.scheme)
        config.setURLSchemeHandler(context.coordinator.remoteImages, forURLScheme: RemoteImageSchemeHandler.loadedScheme)
        config.setURLSchemeHandler(context.coordinator.inlineImages, forURLScheme: CidSchemeHandler.scheme)
        if onCurrentMessage != nil {
            let controller = config.userContentController
            controller.addUserScript(WKUserScript(source: Self.clickScript, injectionTime: .atDocumentEnd,
                                                  forMainFrameOnly: true, in: .defaultClient))
            controller.add(WeakScriptHandler(context.coordinator), contentWorld: .defaultClient,
                           name: Self.clickHandler)
        }
        if threadKey != nil {
            let controller = config.userContentController
            controller.addUserScript(WKUserScript(source: Self.placeScript, injectionTime: .atDocumentEnd,
                                                  forMainFrameOnly: true, in: .defaultClient))
            controller.add(WeakScriptHandler(context.coordinator), contentWorld: .defaultClient,
                           name: Self.placeHandler)
        }
        // A step asked of the last conversation is not this view's.
        context.coordinator.stepSerial = step?.serial
        if onContentHeight != nil {
            // Sized to its content: told when that changes (a quote opened).
            let controller = config.userContentController
            controller.addUserScript(WKUserScript(source: Self.resizeScript, injectionTime: .atDocumentEnd,
                                                  forMainFrameOnly: true, in: .defaultClient))
            controller.add(WeakScriptHandler(context.coordinator), contentWorld: .defaultClient,
                           name: Self.resizeHandler)
        }
        // Sized to its content, it hands the scroll wheel to the view around it.
        let webView: WKWebView
        if onContentHeight == nil {
            webView = WKWebView(frame: .zero, configuration: config)
        } else {
            let fitted = FittedWebView(frame: .zero, configuration: config)
            // A new width reflows the email: measured again.
            fitted.widthChanged = { [weak coordinator = context.coordinator, weak fitted] in
                if let fitted { coordinator?.measure(fitted, after: [0.05]) }
            }
            webView = fitted
        }
        onCreated?(webView)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsMagnification = true
        webView.underPageBackgroundColor = .textBackgroundColor
        #if DEBUG
        webView.isInspectable = true
        #else
        webView.isInspectable = false
        #endif
        webView.setAccessibilityLabel("Message")
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        if webView.pageZoom != textScale { webView.pageZoom = textScale }
        coordinator.onContentHeight = onContentHeight
        coordinator.onAttachment = onAttachment
        coordinator.onMessageAction = onMessageAction
        coordinator.onCurrentMessage = onCurrentMessage
        if coordinator.currentMessageID != currentMessageID {
            coordinator.currentMessageID = currentMessageID
            coordinator.markCurrent(webView)
        }
        if coordinator.threadKey != threadKey {
            coordinator.threadKey = threadKey
            coordinator.place = nil
        }
        if let step, step.serial != coordinator.stepSerial {
            coordinator.stepSerial = step.serial
            coordinator.stepMessage(webView, by: step.delta)
        }
        let remoteChanged = coordinator.remoteImages.allowRemote != allowRemoteImages
        coordinator.remoteImages.allowRemote = allowRemoteImages
        let images = inlineImages
        coordinator.inlineImages.provider = { cid in images[cid].map { ($0.data, $0.mimeType) } }
        let imagesChanged = coordinator.loadedInlineImages != Set(images.keys)
        coordinator.loadedInlineImages = Set(images.keys)
        guard html != coordinator.loadedHTML || remoteChanged || imagesChanged else { return }
        coordinator.scrollToLatest = scrollToLatest
        coordinator.scrollToMessageID = scrollToMessageID
        coordinator.loadedHTML = html
        coordinator.settled = false
        coordinator.suspiciousLinks = LinkSafety.mismatchedLinks(in: html)
        // A fixed, opaque base URL: nothing in the document can resolve
        // relative to a real origin.
        let shown = allowRemoteImages ? RemoteImageSchemeHandler.loading(html) : html
        webView.loadHTMLString(shown, baseURL: URL(string: "about:blank"))
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        let remoteImages = RemoteImageSchemeHandler()
        let inlineImages = CidSchemeHandler()
        var loadedHTML = ""
        var loadedInlineImages: Set<String> = []
        var suspiciousLinks: [String: String] = [:]
        var scrollToLatest = false
        var scrollToMessageID: String?
        var onContentHeight: ((CGFloat) -> Void)?
        var onAttachment: ((String) -> Void)?
        var onMessageAction: ((EmailDocument.MessageAction, String) -> Void)?
        var onCurrentMessage: ((String) -> Void)?
        var currentMessageID: String?
        var threadKey: String?
        var stepSerial: Int?
        /// Where the page was scrolled to and which messages and folds
        /// were open, as the page last reported them.
        var place: Place?
        /// The page has been put where it starts; its reports count.
        var settled = false

        struct Place: Equatable {
            var y: Double
            var open: [String: Bool]
        }

        /// Open the message `delta` on from the one being read (the one
        /// clicked, else the first open one), out of its fold if it is in
        /// one, bring it to the top and make it the current one.
        func stepMessage(_ webView: WKWebView, by delta: Int) {
            webView.evaluateJavaScript("""
                var m = Array.prototype.slice.call(document.querySelectorAll('details.msg'));
                var i = m.findIndex(function (x) { return x.classList.contains('clicked'); });
                if (i < 0) { i = m.findIndex(function (x) { return x.open; }); }
                var t = m[Math.max(i, 0) + (\(delta))];
                if (t) {
                  if (t.parentElement.classList.contains('fold')) { t.parentElement.open = true; }
                  t.open = true;
                  if (!t.classList.contains('draft')) {
                    m.forEach(function (x) { x.classList.remove('current', 'clicked'); });
                    t.classList.add('current', 'clicked');
                    window.webkit.messageHandlers.\(MessageWebView.clickHandler).postMessage(t.id.slice(2));
                  }
                  t.scrollIntoView(true);
                }
                """, in: nil, in: .defaultClient)
        }

        /// A new conversation starts at its first open message, moved
        /// only as far as shows it; the same one built again goes back to
        /// where it was, with what was opened still open.
        func settle(_ webView: WKWebView) {
            var script = """
                var e = document.querySelector('details.msg[open]');
                if (e) {
                  var r = e.getBoundingClientRect(), top = r.top + window.scrollY, end = r.bottom + window.scrollY;
                  if (r.bottom > window.innerHeight) { window.scrollTo(0, Math.min(top, end + 24 - window.innerHeight)); }
                }
                """
            if let place, let data = try? JSONSerialization.data(withJSONObject: ["y": place.y, "open": place.open]),
               let json = String(data: data, encoding: .utf8) {
                script = """
                    var p = \(json);
                    document.querySelectorAll('details.msg, details.fold').forEach(function (d) {
                      if (p.open.hasOwnProperty(d.id)) { d.open = p.open[d.id]; }
                    });
                    window.scrollTo(0, p.y);
                    """
            }
            webView.evaluateJavaScript(script, in: nil, in: .defaultClient) { [weak self] _ in
                Task { @MainActor in self?.settled = true }
            }
        }

        /// The clicked message, outlined and carrying the key hints; the
        /// page is rebuilt as bodies arrive, so this runs after each load.
        func markCurrent(_ webView: WKWebView) {
            guard let id = currentMessageID,
                  let data = try? JSONSerialization.data(withJSONObject: ["m-" + id], options: .fragmentsAllowed),
                  let quoted = String(data: data, encoding: .utf8) else { return }
            webView.evaluateJavaScript("""
                var id = \(quoted)[0], m = document.getElementById(id);
                if (m) {
                  document.querySelectorAll('details.msg.current').forEach(function (x) { x.classList.remove('current', 'clicked'); });
                  m.classList.add('current', 'clicked');
                }
                """, in: nil, in: .defaultClient)
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == MessageWebView.resizeHandler {
                if let height = message.body as? Double { onContentHeight?(CGFloat(height)) }
                return
            }
            if message.name == MessageWebView.placeHandler {
                // Before the page is put where it starts, it is at the top
                // with everything as built: not where the reader was.
                guard settled, let body = message.body as? [String: Any], let y = body["y"] as? Double,
                      let open = body["open"] as? [String: Bool] else { return }
                place = Place(y: y, open: open)
                return
            }
            guard let id = message.body as? String, !id.isEmpty else { return }
            currentMessageID = id
            onCurrentMessage?(id)
        }

        func measure(_ webView: WKWebView, after delays: [Double]) {
            guard onContentHeight != nil else { return }
            for delay in delays {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak webView] in
                    webView?.evaluateJavaScript("document.documentElement.scrollHeight") { value, _ in
                        if let height = value as? Double { self?.onContentHeight?(CGFloat(height)) }
                    }
                }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            markCurrent(webView)
            // Measured by the app (the page runs no script), now and as its
            // images arrive.
            measure(webView, after: [0.0, 0.3, 1.0, 2.5, 5.0])
            if threadKey != nil { settle(webView) }
            // Each load (bodies and images arriving reload the page) starts
            // at the top again.
            guard scrollToLatest else { return }
            // The message being answered, or the latest. A short latest
            // message sits at the bottom with the earlier rows above it; a
            // long one, or one with later messages below it, starts at its top.
            let target = scrollToMessageID.flatMap { id in
                (try? JSONSerialization.data(withJSONObject: ["m-" + id])).flatMap { String(data: $0, encoding: .utf8) }
            } ?? "[null]"
            webView.evaluateJavaScript("""
                var m = document.querySelectorAll('details.msg'), id = \(target)[0];
                var e = (id && document.getElementById(id)) || m[m.length - 1];
                if (e && e.parentElement.classList.contains('fold')) { e.parentElement.open = true; }
                if (e) { e.scrollIntoView(e !== m[m.length - 1] || e.offsetHeight + 24 > window.innerHeight); }
                """)
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            // Our own loadHTMLString is the only navigation allowed.
            if action.navigationType == .other, action.request.url?.absoluteString == "about:blank" {
                return .allow
            }
            if action.navigationType == .linkActivated, let url = action.request.url {
                if url.scheme == EmailDocument.attachmentScheme {
                    onAttachment?(String(url.absoluteString.dropFirst(EmailDocument.attachmentScheme.count + 1)))
                } else if url.scheme == EmailDocument.actionScheme {
                    if let (action, id) = EmailDocument.MessageAction.parse(url) { onMessageAction?(action, id) }
                } else {
                    open(url)
                }
            }
            return .cancel
        }

        /// `target=_blank` links arrive here; open them externally too.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url { open(url) }
            return nil
        }

        private func open(_ url: URL) {
            guard let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else { return }
            if let shown = suspiciousLinks[url.absoluteString] {
                let alert = NSAlert()
                alert.messageText = "This link may not go where it says"
                alert.informativeText = "The link text shows “\(shown)”, but it opens \(url.host() ?? url.absoluteString)."
                alert.alertStyle = .warning
                alert.addButton(withTitle: "Don’t Open")
                alert.addButton(withTitle: "Open Anyway")
                guard alert.runModal() == .alertSecondButtonReturn else { return }
            }
            NSWorkspace.shared.open(url)
        }
    }
}

/// N or P in an open conversation: `delta` messages on. `serial` tells one
/// press from the next.
struct MessageStep: Equatable {
    var delta: Int
    var serial: Int
}

/// A web view that is as tall as its page: the scroll wheel goes to the
/// scroll view it sits in.
final class FittedWebView: WKWebView {
    var widthChanged: (() -> Void)?
    private var lastWidth: CGFloat = 0

    override func scrollWheel(with event: NSEvent) {
        nextResponder?.scrollWheel(with: event)
    }

    /// ↑ ↓, Space, Page Up and Down, Home and End scroll what it sits in;
    /// with nothing of its own to scroll, it would swallow them.
    override func keyDown(with event: NSEvent) {
        let reading: Set<UInt16> = [123, 124, 125, 126, 49, 116, 121, 115, 119]
        if reading.contains(event.keyCode), event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
            nextResponder?.keyDown(with: event)
        } else {
            super.keyDown(with: event)
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if abs(newSize.width - lastWidth) > 1 {
            lastWidth = newSize.width
            widthChanged?()
        }
    }
}

extension MessageWebView {
    static let clickHandler = "kalutaCurrent"
    static let resizeHandler = "kalutaResized"
    static let placeHandler = "kalutaPlace"

    /// Where the page is scrolled to and which messages and folds are
    /// open, a moment after either changes: the app puts them back when it
    /// builds the page again. The app's own script; the email runs none.
    static let placeScript = """
    (function () {
      var timer = null;
      var post = function () {
        timer = null;
        var open = {};
        document.querySelectorAll('details.msg, details.fold').forEach(function (d) { open[d.id] = d.open; });
        window.webkit.messageHandlers.\(placeHandler).postMessage({ y: window.scrollY, open: open });
      };
      var soon = function () { if (!timer) { timer = setTimeout(post, 120); } };
      window.addEventListener('scroll', soon, true);
      document.addEventListener('toggle', soon, true);
    })();
    """

    /// The page's height, each time it changes: a quote (•••) opened, an
    /// image arrived. The page runs no script of its own; this is the app's.
    static let resizeScript = """
    (function () {
      var post = function () {
        window.webkit.messageHandlers.\(resizeHandler).postMessage(document.documentElement.scrollHeight);
      };
      if (window.ResizeObserver) { new ResizeObserver(post).observe(document.documentElement); }
      document.addEventListener('toggle', post, true);
    })();
    """

    /// A click inside a message (not a draft) makes it the current one.
    static let clickScript = """
    document.addEventListener('click', function (e) {
      var m = e.target && e.target.closest ? e.target.closest('details.msg') : null;
      if (!m || m.classList.contains('draft')) return;
      document.querySelectorAll('details.msg.current').forEach(function (x) { x.classList.remove('current', 'clicked'); });
      m.classList.add('current', 'clicked');
      window.webkit.messageHandlers.\(clickHandler).postMessage(m.id.slice(2));
    }, true);
    """
}

/// The content controller keeps its handlers: this one holds the
/// coordinator weakly, so the web view can go.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?

    init(_ target: any WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
