//! Parsing with `mail-parser` (RFC 5322, 2045–2049, 2047, 2231, 6532).
//!
//! Two entry points: [`parse`] for a complete RFC 822 message (raw fetches,
//! drafts, fixtures), and the header/part helpers a provider uses when it
//! receives a message already split into parts (Gmail `format=full`). The
//! helpers feed small synthetic snippets through the same parser so there is
//! one decoder for encoded words, address lists, dates and charsets.

use mail_domain::{Automatic, EmailAddress, ListHeaders, Millis, SenderAuth};
use mail_parser::{Address, Encoding, HeaderValue, MessageParser, MessagePart, MimeHeaders, PartType};

/// A message as parsed from MIME. `html` is the original, unsanitized HTML.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ParsedMessage {
    pub headers: ParsedHeaders,
    pub text: Option<String>,
    pub html: Option<String>,
    pub attachments: Vec<ParsedAttachment>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ParsedHeaders {
    /// Without angle brackets.
    pub message_id: Option<String>,
    pub in_reply_to: Option<String>,
    pub references: Vec<String>,
    pub from: Option<EmailAddress>,
    pub to: Vec<EmailAddress>,
    pub cc: Vec<EmailAddress>,
    pub bcc: Vec<EmailAddress>,
    pub reply_to: Vec<EmailAddress>,
    pub subject: String,
    pub date: Option<Millis>,
    pub list: ListHeaders,
    /// The topmost `Authentication-Results` header, unfolded: the one the
    /// last server to handle the message added. Any below it may have been
    /// written by the sender.
    pub authentication_results: Option<String>,
    /// What the headers say of a machine having sent it (`automatic`).
    pub automatic: Automatic,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ParsedAttachment {
    pub filename: String,
    pub mime_type: String,
    pub size: u64,
    /// Without angle brackets.
    pub content_id: Option<String>,
    pub is_inline: bool,
    pub data: Vec<u8>,
}

#[derive(Debug, thiserror::Error, PartialEq, Eq)]
pub enum ParseError {
    #[error("not a parseable MIME message")]
    Unparseable,
}

/// Parse a complete RFC 822 message.
pub fn parse(raw: &[u8]) -> Result<ParsedMessage, ParseError> {
    let raw = repair_8bit_headers(raw);
    let msg = MessageParser::default().parse(raw.as_ref()).ok_or(ParseError::Unparseable)?;

    let mut texts = Vec::new();
    let mut htmls = Vec::new();
    for &id in &msg.text_body {
        if let Some(part) = msg.parts.get(id as usize) {
            match &part.body {
                PartType::Text(t) => texts.push(repair_text(part, t, raw.as_ref())),
                PartType::Html(h) => htmls.push(repair_text(part, h, raw.as_ref())),
                _ => {}
            }
        }
    }
    // An HTML body counts only if a real text/html part exists; mail-parser
    // otherwise synthesizes HTML from the text part.
    let mut real_html = Vec::new();
    for &id in &msg.html_body {
        if let Some(part) = msg.parts.get(id as usize)
            && let PartType::Html(h) = &part.body
        {
            real_html.push(repair_text(part, h, raw.as_ref()));
        }
    }
    let html = if real_html.is_empty() { None } else { Some(real_html.join("\n<hr>\n")) };
    let text = if texts.is_empty() {
        // HTML-only mail: derive text for search and agents.
        msg.body_text(0).map(|t| t.into_owned()).or_else(|| htmls.first().map(|h| html_to_text(h)))
    } else {
        Some(texts.join("\n\n"))
    };

    let attachments = msg
        .attachments()
        .map(|part| {
            let data = part.contents().to_vec();
            let mime_type = part
                .content_type()
                .map(|ct| match &ct.c_subtype {
                    Some(sub) => format!("{}/{}", ct.c_type, sub).to_lowercase(),
                    None => ct.c_type.to_lowercase(),
                })
                .unwrap_or_else(|| "application/octet-stream".into());
            let content_id = part.content_id().map(strip_brackets);
            let is_inline = part.content_disposition().is_some_and(|d| d.is_inline())
                || (content_id.is_some() && part.content_disposition().is_none_or(|d| !d.is_attachment()));
            ParsedAttachment {
                filename: part.attachment_name().map(str::to_owned).unwrap_or_else(|| default_filename(&mime_type)),
                mime_type,
                size: data.len() as u64,
                content_id,
                is_inline,
                data,
            }
        })
        .collect();

    Ok(ParsedMessage { headers: headers_of(&msg), text, html, attachments })
}

/// Decode a provider's raw header list (names and undecoded values, as
/// Gmail's `payload.headers` gives them).
pub fn parse_headers<'a>(headers: impl IntoIterator<Item = (&'a str, &'a str)>) -> ParsedHeaders {
    let mut raw = Vec::new();
    for (name, value) in headers {
        // Header names are tokens; drop anything that could break framing.
        if name.is_empty() || name.bytes().any(|b| b <= b' ' || b == b':' || b >= 127) {
            continue;
        }
        raw.extend_from_slice(name.as_bytes());
        raw.extend_from_slice(b": ");
        raw.extend(value.bytes().filter(|&b| b != b'\r' && b != b'\n'));
        raw.extend_from_slice(b"\r\n");
    }
    raw.extend_from_slice(b"\r\n");
    MessageParser::default().parse(&raw).map(|m| headers_of(&m)).unwrap_or_default()
}

/// Decode one body part's bytes (already transfer-decoded, as Gmail's
/// `body.data` is) using the charset in its `Content-Type` header value.
pub fn decode_text_part(data: &[u8], content_type: &str) -> String {
    let content_type: String = content_type.chars().filter(|c| *c != '\r' && *c != '\n').collect();
    let mut raw = format!("Content-Type: {content_type}\r\nContent-Transfer-Encoding: 8bit\r\n\r\n").into_bytes();
    raw.extend_from_slice(data);
    let Some(msg) = MessageParser::default().parse(&raw) else {
        return String::from_utf8_lossy(data).into_owned();
    };
    match msg.parts.first().map(|p| &p.body) {
        Some(PartType::Text(t)) | Some(PartType::Html(t)) if t.contains('\u{FFFD}') && claims_utf8(&msg.parts[0]) => {
            utf8_or_cp1252(data)
        }
        Some(PartType::Text(t)) | Some(PartType::Html(t)) => t.to_string(),
        _ => utf8_or_cp1252(data),
    }
}

/// A part labelled UTF-8 (or with no charset, which mail-parser reads as
/// UTF-8) whose bytes are not valid UTF-8 comes out with U+FFFD for every
/// bad byte. In practice those bytes are Windows-1252 from a mailer that
/// mislabels its output (oagc-u40): decode them as such, keeping the valid
/// UTF-8 around them. Other declared charsets are left to mail-parser.
fn repair_text(part: &MessagePart<'_>, decoded: &str, raw: &[u8]) -> String {
    if !decoded.contains('\u{FFFD}') || !claims_utf8(part) {
        return decoded.to_owned();
    }
    let body = raw.get(part.raw_body_offset() as usize..part.raw_end_offset() as usize).unwrap_or_default();
    let bytes = match part.encoding {
        Encoding::None => Some(body.to_vec()),
        Encoding::QuotedPrintable => mail_parser::decoders::quoted_printable::quoted_printable_decode(body),
        Encoding::Base64 => mail_parser::decoders::base64::base64_decode(body),
    };
    bytes.map(|b| utf8_or_cp1252(&b)).unwrap_or_else(|| decoded.to_owned())
}

fn claims_utf8(part: &MessagePart<'_>) -> bool {
    match part.content_type().and_then(|ct| ct.attribute("charset")) {
        None => true,
        Some(c) => {
            let c = c.trim().to_ascii_lowercase();
            c == "utf-8" || c == "utf8"
        }
    }
}

/// UTF-8 where the bytes are valid; each invalid byte as Windows-1252.
fn utf8_or_cp1252(bytes: &[u8]) -> String {
    let cp1252 = mail_parser::decoders::charsets::map::charset_decoder(b"windows-1252");
    let mut out = String::with_capacity(bytes.len());
    let mut rest = bytes;
    while !rest.is_empty() {
        match std::str::from_utf8(rest) {
            Ok(valid) => {
                out.push_str(valid);
                break;
            }
            Err(e) => {
                let (good, bad) = rest.split_at(e.valid_up_to());
                out.push_str(std::str::from_utf8(good).unwrap_or_default());
                let n = e.error_len().unwrap_or(bad.len());
                match cp1252 {
                    Some(decode) => out.push_str(&decode(&bad[..n])),
                    None => out.extend(bad[..n].iter().map(|&b| char::from(b))),
                }
                rest = &bad[n..];
            }
        }
    }
    out
}

/// Plain text from HTML, for search, agents and the text/plain alternative.
pub fn html_to_text(html: &str) -> String {
    mail_parser::decoders::html::html_to_text(html)
}

/// Headers must be ASCII (or RFC 2047 / RFC 6532 UTF-8), but old mailers
/// send raw 8-bit Latin-1. Bytes in the header block that are not valid
/// UTF-8 are decoded as Latin-1; valid UTF-8 and the body are untouched.
fn repair_8bit_headers(raw: &[u8]) -> std::borrow::Cow<'_, [u8]> {
    let end = raw
        .windows(4)
        .position(|w| w == b"\r\n\r\n")
        .or_else(|| raw.windows(2).position(|w| w == b"\n\n"))
        .unwrap_or(raw.len());
    let (head, body) = raw.split_at(end);
    if std::str::from_utf8(head).is_ok() {
        return std::borrow::Cow::Borrowed(raw);
    }
    let mut fixed = String::with_capacity(head.len() + 16);
    let mut rest = head;
    while !rest.is_empty() {
        match std::str::from_utf8(rest) {
            Ok(valid) => {
                fixed.push_str(valid);
                break;
            }
            Err(e) => {
                let (good, bad) = rest.split_at(e.valid_up_to());
                fixed.push_str(std::str::from_utf8(good).unwrap_or_default());
                let n = e.error_len().unwrap_or(bad.len());
                fixed.extend(bad[..n].iter().map(|&b| char::from(b)));
                rest = &bad[n..];
            }
        }
    }
    let mut out = fixed.into_bytes();
    out.extend_from_slice(body);
    std::borrow::Cow::Owned(out)
}

fn headers_of(msg: &mail_parser::Message<'_>) -> ParsedHeaders {
    ParsedHeaders {
        message_id: msg.message_id().map(strip_brackets),
        in_reply_to: text_list(msg.in_reply_to()).into_iter().next(),
        references: text_list(msg.references()),
        from: msg.from().and_then(|a| addresses(a).into_iter().next()),
        to: msg.to().map(addresses).unwrap_or_default(),
        cc: msg.cc().map(addresses).unwrap_or_default(),
        bcc: msg.bcc().map(addresses).unwrap_or_default(),
        reply_to: msg.reply_to().map(addresses).unwrap_or_default(),
        subject: msg.subject().unwrap_or_default().trim().to_owned(),
        date: msg.date().map(|d| d.to_timestamp() * 1000),
        list: list_headers(msg),
        authentication_results: msg
            .headers_raw()
            .find(|(name, _)| name.eq_ignore_ascii_case("Authentication-Results"))
            .map(|(_, value)| unfold(value))
            .filter(|v| !v.is_empty()),
        automatic: automatic(msg),
    }
}

/// A delivery failure or an automatic reply, told from the headers that
/// mail systems and responders add for the purpose:
///
/// - a delivery status report (`multipart/report; report-type=delivery-status`,
///   RFC 3464) or `X-Failed-Recipients` is a bounce;
/// - `Auto-Submitted: auto-replied` (RFC 3834), `X-Autoreply`, `X-Autorespond`
///   or `Precedence: auto_reply` is an automatic reply.
///
/// `Auto-Submitted: auto-generated` alone says only that no person wrote
/// it (a receipt, a notification), which is neither.
fn automatic(msg: &mail_parser::Message<'_>) -> Automatic {
    let header = |wanted: &str| {
        msg.headers_raw()
            .find(|(name, _)| name.eq_ignore_ascii_case(wanted))
            .map(|(_, value)| unfold(value).to_ascii_lowercase())
    };
    let report = msg.content_type().is_some_and(|c| {
        c.ctype().eq_ignore_ascii_case("multipart")
            && c.subtype().is_some_and(|s| s.eq_ignore_ascii_case("report"))
            && c.attribute("report-type").is_some_and(|t| t.eq_ignore_ascii_case("delivery-status"))
    });
    if report || header("X-Failed-Recipients").is_some() {
        return Automatic::Bounce;
    }
    let replied = header("Auto-Submitted").is_some_and(|v| v.starts_with("auto-replied"))
        || header("X-Autoreply").is_some_and(|v| v != "no")
        || header("X-Autorespond").is_some()
        || header("Precedence").is_some_and(|v| v == "auto_reply");
    if replied { Automatic::Reply } else { Automatic::No }
}

/// The DMARC verdict in an `Authentication-Results` value (RFC 8601), if
/// the header was added by `authserv_id` (the receiving provider's own
/// server, `mx.google.com` for Gmail). A header naming another server is
/// not that server's word and gives `None`, as does one with no DMARC
/// result. Only `pass` and `fail` are verdicts; `none`, `temperror`,
/// `permerror` and `bestguesspass` say nothing either way.
pub fn dmarc_verdict(authentication_results: Option<&str>, authserv_id: &str) -> SenderAuth {
    let Some(value) = authentication_results else { return SenderAuth::None };
    let mut parts = value.split(';');
    // The id may be followed by a version ("mx.example.com 1").
    let named = parts.next().and_then(|id| id.split_whitespace().next()).unwrap_or("");
    if !named.eq_ignore_ascii_case(authserv_id) {
        return SenderAuth::None;
    }
    for part in parts {
        let part = part.trim_start();
        let Some(rest) = part.get(..6).filter(|p| p.eq_ignore_ascii_case("dmarc=")).map(|_| &part[6..]) else {
            continue;
        };
        let result: String = rest.chars().take_while(|c| c.is_ascii_alphabetic()).collect();
        return match result.to_ascii_lowercase().as_str() {
            "pass" => SenderAuth::Pass,
            "fail" => SenderAuth::Fail,
            _ => SenderAuth::None,
        };
    }
    SenderAuth::None
}

/// `List-Id`, `List-Unsubscribe` and `List-Unsubscribe-Post`. The id is
/// what sits in `List-Id`'s angle brackets (the whole value when a sender
/// leaves them out), lower-cased; its phrase is decoded like any other.
fn list_headers(msg: &mail_parser::Message<'_>) -> ListHeaders {
    let raw = |name: &str| msg.header_raw(name).map(unfold).filter(|v| !v.is_empty());
    let (id, name) = match raw("List-Id") {
        Some(value) => match (value.rfind('<'), value.rfind('>')) {
            (Some(open), Some(close)) if open < close => {
                let id = value[open + 1..close].trim().to_lowercase();
                let decoded = match msg.header("List-Id") {
                    Some(HeaderValue::Address(a)) => a.first().and_then(|a| a.name.as_deref()).map(str::to_owned),
                    _ => None,
                };
                let phrase = decoded.unwrap_or_else(|| value[..open].trim().trim_matches('"').to_owned());
                let phrase = phrase.trim().to_owned();
                ((!id.is_empty()).then_some(id), (!phrase.is_empty()).then_some(phrase))
            }
            _ if !value.contains(char::is_whitespace) => (Some(value.to_lowercase()), None),
            _ => (None, None),
        },
        None => (None, None),
    };
    ListHeaders { id, name, unsubscribe: raw("List-Unsubscribe"), unsubscribe_post: raw("List-Unsubscribe-Post") }
}

/// A raw header value on one line: folding and runs of white space become
/// one space.
fn unfold(value: &str) -> String {
    value.split_whitespace().collect::<Vec<_>>().join(" ")
}

fn addresses(a: &Address<'_>) -> Vec<EmailAddress> {
    a.iter()
        .filter_map(|addr| {
            let email = addr.address.as_deref()?.trim();
            (!email.is_empty()).then(|| EmailAddress::new(addr.name.as_deref(), email))
        })
        .collect()
}

fn text_list(v: &HeaderValue<'_>) -> Vec<String> {
    let items: Vec<String> = match v {
        HeaderValue::Text(t) => vec![t.to_string()],
        HeaderValue::TextList(list) => list.iter().map(|t| t.to_string()).collect(),
        _ => vec![],
    };
    items.iter().map(|s| strip_brackets(s)).filter(|s| !s.is_empty()).collect()
}

fn strip_brackets(s: &str) -> String {
    s.trim().trim_start_matches('<').trim_end_matches('>').to_owned()
}

fn default_filename(mime_type: &str) -> String {
    let ext = match mime_type {
        "application/pdf" => "pdf",
        "image/png" => "png",
        "image/jpeg" => "jpg",
        "image/gif" => "gif",
        "text/calendar" => "ics",
        "text/plain" => "txt",
        "message/rfc822" => "eml",
        _ => "bin",
    };
    format!("attachment.{ext}")
}
