import Foundation

/// Builds the single HTML document the reader shows for a thread: one
/// `<details>` block per message (collapsed without JavaScript), each body
/// a fragment sanitized in Rust (spec §14.4). Pure, so it is unit-tested.
enum EmailDocument {
    /// Everything but inline styles and our own image schemes is blocked.
    /// Remote images are still gated by the scheme handler.
    static let contentSecurityPolicy =
        "default-src 'none'; img-src kaluta-cid: kaluta-remote: kaluta-remote-loaded: data:; style-src 'unsafe-inline'"

    struct Message: Equatable {
        let id: String
        let fromName: String
        let fromEmail: String
        /// To and Cc, as they should read ("Me" for the user).
        let recipients: [String]
        let date: Date
        let snippet: String
        let isRead: Bool
        /// Sanitized fragment; `nil` until the body has been synced.
        let html: String?
        /// Not sent: drawn as a draft, not like mail that went.
        var isDraft = false
        /// Its own attachments (not inline images): shown on its card.
        var attachments: [Attachment] = []
        /// Someone besides its sender and the user is on it: Reply all.
        var offersReplyAll = false
    }

    /// What an open message's own links do: answer or forward that
    /// message, whichever it is in the thread.
    enum MessageAction: String, CaseIterable {
        case reply
        case replyAll = "reply-all"
        case forward

        var title: String {
            switch self {
            case .reply: "Reply"
            case .replyAll: "Reply all"
            case .forward: "Forward"
            }
        }

        /// The Message menu's key for it, shown on the current message.
        var shortcut: String {
            switch self {
            case .reply: "⌘R"
            case .replyAll: "⇧⌘R"
            case .forward: "⇧⌘F"
            }
        }

        /// The action and message id behind a link (`kaluta-action:reply/<id>`).
        static func parse(_ url: URL) -> (MessageAction, String)? {
            guard url.scheme == actionScheme else { return nil }
            let rest = url.absoluteString.dropFirst(actionScheme.count + 1)
            guard let slash = rest.firstIndex(of: "/"), let action = MessageAction(rawValue: String(rest[..<slash])),
                  let id = String(rest[rest.index(after: slash)...]).removingPercentEncoding, !id.isEmpty
            else { return nil }
            return (action, id)
        }
    }

    /// The scheme of a message's Reply, Reply all and Forward links: the
    /// app handles them. Mail cannot make one (the sanitizer keeps only
    /// http, https and mailto links).
    static let actionScheme = "kaluta-action"

    struct Attachment: Equatable {
        let id: String
        let filename: String
        let size: UInt64
    }

    /// The scheme of an attachment's link on its message's card: the app
    /// handles it (Quick Look). Mail cannot make one: the sanitizer keeps
    /// only http, https and mailto links.
    static let attachmentScheme = "kaluta-attachment"

    /// Each message is a card, as in Mail: an initials avatar, the sender,
    /// the date, a short To line (all of it on hover) and, once open, the
    /// body. Collapsed cards show one line of the message instead. A draft
    /// is an outlined, unfilled card marked "Draft", its time "Saved …".
    /// `onlyLatestOpen`: the composer's view of the thread being answered,
    /// where only one message starts open: the one being answered
    /// (`answering`), or the latest when that is not among them. `actions`: each open
    /// message (not a draft) ends with its own Reply, Reply all and
    /// Forward, so any of them can be answered, not only the latest.
    static func thread(_ messages: [Message], isDark: Bool, onlyLatestOpen: Bool = false, answering: String? = nil,
                       actions: Bool = false, theme: Theme = .standard) -> String {
        var out = """
        <!doctype html><html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="\(contentSecurityPolicy)">
        <meta name="color-scheme" content="light dark">
        <style>\(stylesheet)\(theme == .paper ? paperStylesheet : "")</style></head><body>
        """
        // Until another is clicked, the keys answer the latest message.
        let latest = actions ? messages.last { !$0.isDraft }?.id : nil
        let answered = messages.contains { $0.id == answering } ? answering : messages.last?.id
        let open = messages.enumerated().map { index, message in
            onlyLatestOpen ? message.id == answered : isExpanded(message, index: index, count: messages.count)
        }
        let folded = folds(open: open)
        let lastOpen = open.lastIndex(of: true) ?? messages.count
        for (index, message) in messages.enumerated() {
            let expanded = open[index]
            if let fold = folded.first(where: { $0.lowerBound == index }) {
                // A long run of rows is one row until it is clicked; the
                // messages are inside it, so opening it needs no script.
                let label = "\(fold.count) \(fold.upperBound <= lastOpen ? "earlier" : "more") messages"
                out += "<details class=\"fold\" id=\"fold-\(escape(message.id))\"><summary>"
                out += "<span class=\"shut\">\(label)</span><span class=\"shown\">Hide \(label)</span></summary>"
            }
            let classes = "msg" + (message.isDraft ? " draft" : "") + (message.id == latest ? " current" : "")
            out += "<details class=\"\(classes)\"\(expanded ? " open" : "") id=\"m-\(escape(message.id))\"><summary>"
            out += "<div class=\"avatar\" style=\"background:\(avatarColor(message.fromEmail))\" aria-hidden=\"true\">"
            out += "\(escape(initials(name: message.fromName, email: message.fromEmail)))</div>"
            out += "<div class=\"meta\"><div class=\"hdr\">"
            if message.isDraft { out += "<span class=\"badge\">Draft</span>" }
            out += "<span class=\"from\">\(escape(message.fromName))</span>"
            if message.fromEmail != message.fromName {
                out += "<span class=\"addr\">\(escape(message.fromEmail))</span>"
            }
            let when = dateString(message.date)
            out += "<span class=\"date\">\(escape(message.isDraft ? "Saved \(when)" : when))</span></div>"
            if !message.recipients.isEmpty {
                let full = message.recipients.joined(separator: ", ")
                out += "<div class=\"to\" title=\"\(escape(full))\">To: \(escape(shortRecipients(message.recipients)))</div>"
            }
            if !message.attachments.isEmpty {
                // Collapsed: which files came with this email.
                let names = message.attachments.map(\.filename).joined(separator: ", ")
                out += "<div class=\"clip\" title=\"\(escape(names))\">📎 \(escape(names))</div>"
            }
            out += "<div class=\"snippet\">\(escape(message.snippet))</div></div></summary>"
            if let html = message.html {
                let paper = isDark && looksStyled(html)
                out += "<div class=\"body\(paper ? " paper" : "")\">\(html)</div>"
            } else {
                out += "<div class=\"body pending\">Downloading message…</div>"
            }
            if !message.attachments.isEmpty {
                // Open: its files under it, each opening in Quick Look.
                out += "<div class=\"files\">"
                for file in message.attachments {
                    let size = ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file)
                    out += "<a class=\"file\" href=\"\(attachmentScheme):\(escape(file.id))\" title=\"Preview \(escape(file.filename))\">"
                    out += "📄 <span class=\"name\">\(escape(file.filename))</span> <span class=\"size\">\(escape(size))</span></a>"
                }
                out += "</div>"
            }
            if actions && !message.isDraft {
                out += "<div class=\"acts\">"
                for action in MessageAction.allCases where action != .replyAll || message.offersReplyAll {
                    let id = message.id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? message.id
                    out += "<a class=\"act\" href=\"\(actionScheme):\(action.rawValue)/\(escape(id))\">\(action.title)"
                    out += "<kbd>\(action.shortcut)</kbd></a>"
                }
                out += "</div>"
            }
            out += "</details>"
            if folded.contains(where: { $0.upperBound == index + 1 }) { out += "</details>" }
        }
        out += "</body></html>"
        return out
    }

    /// More rows than this in a run are folded.
    static let foldOver = 4

    /// The rows folded into one ("9 earlier messages"), given which
    /// messages start open. A run of more than `foldOver` collapsed
    /// messages keeps its first and its last as rows and folds the rest,
    /// so a long conversation opens on the message it is opened for, not
    /// on a window of rows. By count, so it is the same at every size.
    static func folds(open: [Bool]) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var start: Int?
        for index in 0...open.count {
            if index < open.count, !open[index] {
                if start == nil { start = index }
            } else if let from = start {
                if index - from > foldOver { out.append((from + 1)..<(index - 1)) }
                start = nil
            }
        }
        return out
    }

    /// One message's body on its own (a workflow's item): no card, no
    /// header, a transparent page so it sits in the workflow's card, the
    /// same policy and the same rules for the email's own styles.
    static func single(_ html: String, isDark: Bool) -> String {
        let paper = isDark && looksStyled(html)
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="\(contentSecurityPolicy)">
        <meta name="color-scheme" content="light dark">
        <style>\(singleStylesheet)</style></head><body>
        <div class="body\(paper ? " paper" : "")">\(html)</div></body></html>
        """
    }

    /// Paper's values for the same page: its ground, ink, second ink and
    /// rule in light and dark, and the serif for a message's own text. An
    /// email that brings its own styles keeps them, and its white card in
    /// dark.
    static let paperStylesheet: String = {
        let p = Theme.Paper.self
        func values(_ ground: String, _ ink: String, _ second: String, _ rule: String) -> String {
            ":root { --rule: \(rule); --second: \(second); } html, body { background: \(ground); color: \(ink); }"
                + " .from, .act, .file { color: \(ink); }"
        }
        return """

        \(values(p.groundHex.light, p.ink.light, p.second.light, p.ruleHex.light))
        @media (prefers-color-scheme: dark) { \(values(p.groundHex.dark, p.ink.dark, p.second.dark, p.ruleHex.dark)) }
        .body:not(.paper) { font: 16px/1.55 \(p.serifCSS); }
        """
    }()

    private static let singleStylesheet = """
    :root { color-scheme: light dark; --second: color-mix(in srgb, CanvasText 62%, Canvas); }
    html, body { margin: 0; padding: 0; background: transparent; color: CanvasText; overflow: hidden; }
    body { font: 16px/1.5 -apple-system, system-ui, sans-serif; overflow-wrap: anywhere; }
    .body img { max-width: 100%; height: auto; }
    .body table { max-width: 100%; }
    .body pre { white-space: pre-wrap; }
    .body.paper { background: #ffffff; color: #111111; color-scheme: light; border-radius: 8px; padding: 12px; }
    blockquote { margin: 8px 0; padding-left: 8px; border-left: 2px solid color-mix(in srgb, CanvasText 25%, transparent); color: var(--second); }
    a { color: LinkText; }
    .body details.kaluta-quote { margin: 12px 0 0; }
    .body details.kaluta-quote > summary { display: inline-block; list-style: none; padding: 0 8px; border-radius: 8px; \
    cursor: pointer; font: 700 12px/16px -apple-system, system-ui; letter-spacing: 1px; color: var(--second); \
    background: color-mix(in srgb, CanvasText 9%, transparent); }
    .body details.kaluta-quote > summary::-webkit-details-marker { display: none; }
    """

    /// "Darshan Patel", "Me & Darshan Patel", "Darshan Patel, Austin Born + 10".
    static func shortRecipients(_ names: [String]) -> String {
        switch names.count {
        case 0: ""
        case 1: names[0]
        case 2: "\(names[0]) & \(names[1])"
        default: "\(names[0]), \(names[1]) + \(names.count - 2)"
        }
    }

    /// Initials and colour come from `Avatar`, as the account avatar's do.
    static func initials(name: String, email: String) -> String { Avatar.initials(name: name, email: email) }

    static func avatarColor(_ email: String) -> String { Avatar.hex(for: email) }

    /// The latest message and every unread one start open, like Mail.
    static func isExpanded(_ message: Message, index: Int, count: Int) -> Bool {
        index == count - 1 || !message.isRead
    }

    /// In dark mode, mail that sets its own colors is shown on a light
    /// "paper" so dark text never lands on a dark background; unstyled mail
    /// adopts the system colors.
    static func looksStyled(_ html: String) -> Bool {
        let lower = html.lowercased()
        return ["bgcolor", "background", "color:", "color=", "<font"].contains { lower.contains($0) }
    }

    static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for c in s {
            switch c {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.append(c)
            }
        }
        return out
    }

    private static var dateFormatter: DateFormatter { DateStyle.readerHeader }

    private static func dateString(_ date: Date) -> String {
        dateFormatter.string(from: date)
    }

    /// A design token as CSS (docs/design-system.md): the reader keeps to
    /// the same spacing and radius scale as the app.
    private static func px(_ value: CGFloat) -> String { "\(Int(value))px" }

    /// Messages are not cards (ADR 0028; design review 2026-12, step B2): a
    /// rule and its header divide one from the next, and the column keeps
    /// to the measure and centres (`Measure.reading`, step B1). Only a
    /// Grey text is `--second`, mixed from the page's own ink and ground
    /// so it keeps 4.5:1 in light and dark (the system's GrayText is 2.3:1
    /// in dark).
    /// draft keeps an outline, and HTML mail that assumes a white ground
    /// keeps a white card in dark (`.paper`). The body lines up past the
    /// avatar (32) and the gap (`Space.m`).
    static let stylesheet = """
    :root { color-scheme: light dark; --rule: color-mix(in srgb, CanvasText 12%, transparent); --second: color-mix(in srgb, CanvasText 62%, Canvas); }
    html, body { margin: 0; background: Canvas; color: CanvasText; overflow-x: hidden; }
    body { font: 14px/1.45 -apple-system, system-ui, sans-serif; padding: 8px 20px 24px; overflow-wrap: anywhere; }
    .msg { max-width: \(px(Measure.reading)); margin: 0 auto; padding: \(px(Space.l)) 0; }
    .msg + .msg, .msg + .fold, .fold + .msg, .fold > .msg { border-top: 1px solid var(--rule); }
    .fold { max-width: \(px(Measure.reading)); margin: 0 auto; }
    .fold > summary { display: block; padding: \(px(Space.m)) 0 \(px(Space.m)) \(px(26 + Space.m)); cursor: pointer; \
    font-size: 12px; font-weight: 600; color: var(--second); }
    .fold > summary:hover { color: CanvasText; }
    .fold[open] > summary .shut, .fold:not([open]) > summary .shown { display: none; }
    summary { list-style: none; cursor: default; display: flex; gap: \(px(Space.m)); align-items: flex-start; }
    summary::-webkit-details-marker { display: none; }
    .avatar { flex: none; width: 32px; height: 32px; border-radius: 50%; color: #fff; font: 600 12px/32px -apple-system, system-ui; \
    text-align: center; letter-spacing: 0.3px; }
    .msg:not([open]) .avatar { width: 26px; height: 26px; line-height: 26px; font-size: 11px; }
    .meta { flex: 1; min-width: 0; }
    .hdr { display: flex; gap: 8px; align-items: baseline; }
    .from { font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .addr, .to, .date, .snippet { color: var(--second); }
    .addr, .to { font-size: 12px; }
    .addr { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .msg:not([open]) .addr, .msg:not([open]) .to { display: none; }
    .date { margin-left: auto; font-size: 12px; white-space: nowrap; }
    .to { margin-top: \(px(Space.hair)); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .snippet { margin-top: \(px(Space.hair)); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .msg[open] .snippet { display: none; }
    .clip { margin-top: \(px(Space.hair)); font-size: 12px; color: var(--second); white-space: nowrap; overflow: hidden; \
    text-overflow: ellipsis; }
    .msg[open] .clip { display: none; }
    .files { display: flex; flex-wrap: wrap; gap: \(px(Space.s)); margin: \(px(Space.m)) 0 0 \(px(32 + Space.m)); }
    .file { display: inline-flex; gap: \(px(Space.s)); align-items: baseline; padding: \(px(Space.xs)) \(px(Space.m)); \
    border-radius: \(px(Radius.control)); \
    background: color-mix(in srgb, CanvasText 7%, transparent); color: CanvasText; text-decoration: none; font-size: 12px; }
    .file:hover { background: color-mix(in srgb, CanvasText 12%, transparent); }
    .file .size { color: var(--second); }
    .acts { display: flex; gap: \(px(Space.s)); margin: \(px(Space.l)) 0 \(px(Space.xs)) \(px(32 + Space.m)); }
    .act { padding: \(px(Space.xs)) \(px(Space.l)); border-radius: \(px(Radius.control)); font-size: 12px; \
    color: CanvasText; text-decoration: none; border: 1px solid color-mix(in srgb, CanvasText 18%, transparent); }
    .act:hover { background: color-mix(in srgb, CanvasText 7%, transparent); }
    .act kbd { display: none; margin-left: \(px(Space.s)); font: 11px -apple-system, system-ui; color: var(--second); }
    .msg.current .act kbd { display: inline; }
    .msg.current.clicked { box-shadow: -\(px(Space.l)) 0 0 -\(px(Space.l - 2)) AccentColor; }
    .body { margin: \(px(Space.l)) 0 \(px(Space.hair)) \(px(32 + Space.m)); overflow-x: auto; }
    .body img { max-width: 100%; height: auto; }
    .body table { max-width: 100%; }
    .body pre { white-space: pre-wrap; }
    .body.paper { background: #ffffff; color: #111111; color-scheme: light; border-radius: \(px(Radius.card)); \
    padding: \(px(Space.l)); }
    .body.pending { color: var(--second); font-style: italic; }
    .msg.draft { border: 1px dashed color-mix(in srgb, #FF9500 70%, transparent); border-radius: \(px(Radius.card)); \
    padding: \(px(Space.m)) \(px(Space.l)); margin-top: \(px(Space.m)); box-sizing: border-box; }
    .badge { flex: none; font: 600 11px/16px -apple-system, system-ui; color: #C75C00; padding: 0 6px; border-radius: 4px; \
    background: color-mix(in srgb, #FF9500 18%, transparent); }
    @media (prefers-color-scheme: dark) { .badge { color: #FFB45C; } }
    blockquote { margin: \(px(Space.m)) 0; padding-left: \(px(Space.m)); border-left: 2px solid color-mix(in srgb, CanvasText 25%, transparent); color: var(--second); }
    a { color: LinkText; }
    .body details.kaluta-quote { margin: \(px(Space.l)) 0 0; }
    .body details.kaluta-quote > summary { display: inline-block; padding: 0 \(px(Space.m)); \
    border-radius: \(px(Radius.card)); cursor: pointer; \
    font: 700 12px/16px -apple-system, system-ui; letter-spacing: 1px; color: var(--second); \
    background: color-mix(in srgb, CanvasText 9%, transparent); }
    .body details.kaluta-quote > summary:hover { background: color-mix(in srgb, CanvasText 16%, transparent); }
    .body details.kaluta-quote[open] > summary { margin-bottom: \(px(Space.m)); }
    """
}
