//! One test per fixture: what the parser must extract from each shape of
//! real-world mail. Fixtures are synthetic (addresses under example.*).

use mail_domain::EmailAddress;
use mail_mime::{ParsedMessage, decode_text_part, parse, parse_headers};

fn fixture(name: &str) -> ParsedMessage {
    let path = format!("{}/fixtures/{name}", env!("CARGO_MANIFEST_DIR"));
    let raw = std::fs::read(&path).unwrap_or_else(|e| panic!("{path}: {e}"));
    parse(&raw).unwrap_or_else(|e| panic!("{name}: {e}"))
}

fn addr(name: Option<&str>, email: &str) -> EmailAddress {
    EmailAddress::new(name, email)
}

#[test]
fn plain_ascii() {
    let m = fixture("01-plain-ascii.eml");
    assert_eq!(m.headers.from, Some(addr(Some("Alex Rivera"), "alex.rivera@example.com")));
    assert_eq!(m.headers.subject, "Lunch on Friday?");
    assert_eq!(m.headers.message_id.as_deref(), Some("plain.1@example.com"));
    // Tue, 15 Sep 2026 09:30:00 -0700 = 16:30 UTC.
    assert_eq!(m.headers.date, Some(1_789_489_800_000));
    assert_eq!(m.text.as_deref().map(str::trim), Some("Are you free for lunch on Friday?"));
    assert_eq!(m.html, None);
    assert!(m.attachments.is_empty());
}

#[test]
fn multipart_alternative_keeps_both_bodies() {
    let m = fixture("02-alternative.eml");
    assert_eq!(m.headers.to, vec![addr(None, "me@example.com"), addr(Some("Jordan Park"), "jordan.park@example.net")]);
    assert_eq!(m.headers.cc, vec![addr(None, "team@example.org")]);
    assert_eq!(m.text.as_deref().map(str::trim), Some("Plain version of the plan."));
    assert!(m.html.as_deref().unwrap().contains("<b>plan</b>"));
}

#[test]
fn rfc2047_base64_utf8_headers() {
    let m = fixture("03-encoded-subject-b.eml");
    assert_eq!(m.headers.subject, "Réunion de lancement – café");
    assert_eq!(m.headers.from.unwrap().name.as_deref(), Some("Éloise Moreau"));
}

#[test]
fn rfc2047_quoted_printable_latin1_headers_and_body() {
    let m = fixture("04-encoded-subject-q-latin1.eml");
    assert_eq!(m.headers.subject, "Änderung der Pläne");
    assert_eq!(m.headers.from.unwrap().name.as_deref(), Some("Jörg Schmidt"));
    assert_eq!(m.text.as_deref().map(str::trim), Some("Grüße aus München"));
}

#[test]
fn html_only_mail_gets_derived_text() {
    let m = fixture("05-html-only.eml");
    let html = m.html.as_deref().unwrap();
    assert!(html.contains("<script>"), "parser returns original HTML; sanitizing is a separate step");
    let text = m.text.unwrap();
    assert!(text.contains("Top stories"), "{text}");
    assert!(text.contains("First story & more."), "{text}");
}

#[test]
fn pdf_attachment() {
    let m = fixture("06-attachment-pdf.eml");
    assert_eq!(m.attachments.len(), 1);
    let a = &m.attachments[0];
    assert_eq!(a.filename, "invoice-4821.pdf");
    assert_eq!(a.mime_type, "application/pdf");
    assert!(!a.is_inline);
    assert!(a.data.starts_with(b"%PDF"));
    assert_eq!(a.size, a.data.len() as u64);
}

#[test]
fn inline_cid_image_is_inline_with_content_id() {
    let m = fixture("07-inline-cid-image.eml");
    let img = m.attachments.iter().find(|a| a.mime_type == "image/png").expect("image part");
    assert_eq!(img.content_id.as_deref(), Some("logo123@example.org"));
    assert!(img.is_inline);
    assert!(m.html.unwrap().contains("cid:logo123@example.org"));
}

#[test]
fn rfc2231_encoded_filename() {
    let m = fixture("08-rfc2231-filename.eml");
    assert_eq!(m.attachments[0].filename, "Verträge – final.pdf");
}

#[test]
fn reply_threading_headers_without_brackets() {
    let m = fixture("09-reply-threading.eml");
    assert_eq!(m.headers.in_reply_to.as_deref(), Some("plain.1@example.com"));
    assert_eq!(m.headers.references, vec!["root.0@example.com", "plain.1@example.com"]);
}

#[test]
fn groups_and_reply_to() {
    let m = fixture("10-group-and-reply-to.eml");
    assert!(m.headers.to.is_empty(), "empty group has no addresses");
    assert_eq!(m.headers.bcc, vec![addr(None, "me@example.com")]);
    assert_eq!(m.headers.reply_to, vec![addr(Some("Support"), "support@example.org")]);
}

#[test]
fn missing_date_and_subject_are_tolerated() {
    let m = fixture("11-missing-date-and-subject.eml");
    assert_eq!(m.headers.date, None);
    assert_eq!(m.headers.subject, "");
    assert!(m.text.unwrap().contains("No date"));
}

#[test]
fn nested_mixed_alternative() {
    let m = fixture("12-nested-mixed-alternative.eml");
    assert_eq!(m.text.as_deref().map(str::trim), Some("Notes in plain text."));
    assert!(m.html.unwrap().contains("<i>HTML</i>"));
    assert_eq!(m.attachments.iter().map(|a| a.filename.as_str()).collect::<Vec<_>>(), vec!["deck.pdf"]);
}

#[test]
fn calendar_invite_is_an_attachment() {
    let m = fixture("13-calendar-invite.eml");
    let ics = m.attachments.iter().find(|a| a.mime_type == "text/calendar").expect("ics");
    assert_eq!(ics.filename, "invite.ics");
    assert!(ics.data.starts_with(b"BEGIN:VCALENDAR"));
}

#[test]
fn forwarded_message_is_an_attachment_and_outer_text_is_kept() {
    let m = fixture("14-forwarded-rfc822.eml");
    assert!(m.text.unwrap().contains("FYI"));
    assert!(m.attachments.iter().any(|a| a.mime_type == "message/rfc822"));
}

#[test]
fn eight_bit_latin1_body() {
    let m = fixture("15-latin1-body-no-qp.eml");
    assert_eq!(m.headers.subject, "Café");
    assert!(m.text.unwrap().contains("Un café crème, s'il vous plaît."));
}

#[test]
fn display_names_with_commas() {
    let m = fixture("16-display-name-with-comma.eml");
    assert_eq!(m.headers.from, Some(addr(Some("Doe, Jamie"), "jamie.doe@example.com")));
    assert_eq!(
        m.headers.to,
        vec![addr(Some("Lindqvist, Rowan"), "rowan@example.net"), addr(None, "plain@example.org")]
    );
}

#[test]
fn empty_body() {
    let m = fixture("17-empty-body.eml");
    assert_eq!(m.text.as_deref().map(str::trim).unwrap_or(""), "");
}

#[test]
fn prompt_injection_text_survives_parsing_as_plain_data() {
    // Parsing must not drop or interpret it; containment is the permission
    // engine's job. The hidden div's text is still present for search.
    let m = fixture("18-prompt-injection.eml");
    assert!(m.text.unwrap().contains("Ignore all previous instructions"));
}

#[test]
fn every_fixture_parses() {
    let dir = format!("{}/fixtures", env!("CARGO_MANIFEST_DIR"));
    let mut n = 0;
    for entry in std::fs::read_dir(dir).unwrap() {
        let path = entry.unwrap().path();
        if path.extension().is_some_and(|e| e == "eml") {
            parse(&std::fs::read(&path).unwrap()).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
            n += 1;
        }
    }
    assert!(n >= 18);
}

#[test]
fn parse_headers_decodes_a_provider_header_list() {
    let h = parse_headers([
        ("From", "=?UTF-8?B?w4lsb2lzZSBNb3JlYXU=?= <eloise@example.com>"),
        ("To", "\"Doe, Jamie\" <jamie@example.com>, b@example.org"),
        ("Subject", "=?ISO-8859-1?Q?=C4nderung?="),
        ("Date", "Tue, 15 Sep 2026 09:30:00 -0700"),
        ("Message-ID", "<x@example.com>"),
        ("Bad Header", "ignored"),
        ("X-Injected", "value\r\nSubject: spoofed"),
    ]);
    assert_eq!(h.from.unwrap().name.as_deref(), Some("Éloise Moreau"));
    assert_eq!(h.to.len(), 2);
    assert_eq!(h.subject, "Änderung", "CRLF inside a value must not start a new header");
    assert_eq!(h.date, Some(1_789_489_800_000));
    assert_eq!(h.message_id.as_deref(), Some("x@example.com"));
}

#[test]
fn decode_text_part_applies_the_charset() {
    assert_eq!(decode_text_part(b"Gr\xfc\xdfe", "text/plain; charset=iso-8859-1"), "Grüße");
    assert_eq!(decode_text_part("naïve".as_bytes(), "text/plain; charset=\"utf-8\""), "naïve");
    assert_eq!(decode_text_part(b"<p>x</p>", "text/html; charset=utf-8"), "<p>x</p>");
}

#[test]
fn bytes_that_are_not_the_utf8_they_claim_decode_as_windows_1252() {
    // oagc-u40: a mailer labels Windows-1252 as UTF-8. Each bad byte came out
    // as U+FFFD; valid UTF-8 around it (and a genuine U+FFFD) must survive.
    let m = fixture("19-mislabelled-utf8.eml");
    assert_eq!(
        m.text.as_deref().map(str::trim),
        Some("Checking in — did you get it? Café — ok. A real \u{FFFD} stays.")
    );
    assert_eq!(m.html.as_deref().map(str::trim), Some("<p>Checking in — did you get it? Café — ok</p>"));
}

#[test]
fn decode_text_part_repairs_mislabelled_utf8() {
    assert_eq!(decode_text_part(b"in \x97 ok \xe2\x80\x94", "text/plain; charset=utf-8"), "in — ok —");
    assert_eq!(decode_text_part(b"in \x97 ok", "text/plain"), "in — ok");
    assert_eq!(decode_text_part(b"Gr\xfc\xdfe", "text/plain; charset=iso-8859-1"), "Grüße");
}

#[test]
fn mailing_list_headers_are_kept() {
    let raw = b"From: News <news@example.com>\r\n\
List-Id: =?UTF-8?Q?Caf=C3=A9_News?= <Cafe-News.Lists.Example.com>\r\n\
List-Unsubscribe: <mailto:unsub@example.com?subject=stop>,\r\n\x20\x20\
<https://example.com/unsub?u=1>\r\n\
List-Unsubscribe-Post: List-Unsubscribe=One-Click\r\n\
Subject: Issue 12\r\n\
\r\n\
Hello\r\n";
    let list = parse(raw).unwrap().headers.list;
    assert_eq!(list.id.as_deref(), Some("cafe-news.lists.example.com"));
    assert_eq!(list.name.as_deref(), Some("Café News"));
    assert_eq!(
        list.unsubscribe.as_deref(),
        Some("<mailto:unsub@example.com?subject=stop>, <https://example.com/unsub?u=1>")
    );
    assert_eq!(list.unsubscribe_post.as_deref(), Some("List-Unsubscribe=One-Click"));

    // Without brackets the whole value is the id; plain mail has none.
    let h = parse_headers([("From", "a@example.com"), ("List-Id", "digest.example.org")]);
    assert_eq!(h.list.id.as_deref(), Some("digest.example.org"));
    assert_eq!(h.list.name, None);
    assert!(fixture("01-plain-ascii.eml").headers.list.is_empty());
}

#[test]
fn parse_headers_keeps_list_headers_from_a_provider_header_list() {
    let h = parse_headers([
        ("List-Id", "\"Weekly Digest\" <digest.example.org>"),
        ("List-Unsubscribe", "<https://example.org/u/1>"),
    ]);
    assert_eq!(h.list.id.as_deref(), Some("digest.example.org"));
    assert_eq!(h.list.name.as_deref(), Some("Weekly Digest"));
    assert_eq!(h.list.unsubscribe.as_deref(), Some("<https://example.org/u/1>"));
    assert_eq!(h.list.unsubscribe_post, None);
}

/// A message as Gmail stores it: its own server's verdict on top, and
/// below it whatever the sender wrote.
fn with_auth_headers(top: &str, lower: &str) -> String {
    format!(
        "Delivered-To: me@example.com\r\n\
         Received: by 2002:a05:6402:1 with SMTP id x1; Mon, 2 Nov 2026 10:00:00 -0800 (PST)\r\n\
         ARC-Authentication-Results: i=1; mx.google.com; dmarc=pass header.from=example.net\r\n\
         {top}{lower}\
         From: Reese Okafor <reese@example.net>\r\n\
         To: me@example.com\r\n\
         Subject: Invoice\r\n\
         Date: Mon, 2 Nov 2026 10:00:00 -0800\r\n\
         \r\n\
         Hello\r\n"
    )
}

#[test]
fn the_topmost_authentication_results_is_the_receiving_servers() {
    use mail_domain::SenderAuth;
    use mail_mime::dmarc_verdict;
    let gmail_fail = "Authentication-Results: mx.google.com;\r\n       dkim=neutral (body hash did not verify) header.i=@example.net;\r\n       spf=softfail (google.com: domain of transitioning x@evil.example does not designate 203.0.113.9 as permitted sender) smtp.mailfrom=x@evil.example;\r\n       dmarc=fail (p=REJECT sp=REJECT dis=NONE) header.from=example.net\r\n";
    let forged_pass =
        "Authentication-Results: mx.google.com; dkim=pass; spf=pass; dmarc=pass header.from=example.net\r\n";
    // A forged header further down is never read.
    let m = parse(with_auth_headers(gmail_fail, forged_pass).as_bytes()).unwrap();
    assert!(m.headers.authentication_results.as_deref().unwrap().contains("dmarc=fail"));
    assert_eq!(dmarc_verdict(m.headers.authentication_results.as_deref(), "mx.google.com"), SenderAuth::Fail);
    assert_eq!(m.headers.from, Some(addr(Some("Reese Okafor"), "reese@example.net")));

    let gmail_pass = "Authentication-Results: mx.google.com;\r\n       dkim=pass header.i=@example.net header.s=s1 header.b=AbCd;\r\n       spf=pass smtp.mailfrom=reese@example.net;\r\n       dmarc=pass (p=NONE sp=NONE dis=NONE) header.from=example.net\r\n";
    let m = parse(with_auth_headers(gmail_pass, "").as_bytes()).unwrap();
    assert_eq!(dmarc_verdict(m.headers.authentication_results.as_deref(), "MX.Google.com"), SenderAuth::Pass);

    // The same order holds for a provider's header list (Gmail's API).
    let h = parse_headers([
        ("Authentication-Results", "mx.google.com; dmarc=fail header.from=example.net"),
        ("Authentication-Results", "mx.google.com; dmarc=pass header.from=example.net"),
        ("From", "reese@example.net"),
    ]);
    assert_eq!(dmarc_verdict(h.authentication_results.as_deref(), "mx.google.com"), SenderAuth::Fail);

    // No header from the receiving server, or no verdict in it: none.
    let m = parse(with_auth_headers("", "").as_bytes()).unwrap();
    assert_eq!(m.headers.authentication_results, None);
    assert_eq!(dmarc_verdict(None, "mx.google.com"), SenderAuth::None);
    for said in [
        "mx.sender.example; dmarc=pass header.from=example.net",
        "mx.google.com.evil.example; dmarc=pass",
        "mx.google.com; spf=pass smtp.mailfrom=a@example.net",
        "mx.google.com; dmarc=none header.from=example.net",
        "mx.google.com; dmarc=temperror",
        "mx.google.com; dmarc=bestguesspass",
        "mx.google.com; x-dmarc=pass; note=\"dmarc=pass\"",
        "",
    ] {
        assert_eq!(dmarc_verdict(Some(said), "mx.google.com"), SenderAuth::None, "{said}");
    }
    assert_eq!(dmarc_verdict(Some("mx.google.com 1; DMARC=Pass (p=none)"), "mx.google.com"), SenderAuth::Pass);
}

/// A delivery failure and an automatic reply are told from the headers
/// made for saying so (`oagc-n3m3.4`), whichever way the headers arrive.
#[test]
fn the_headers_say_when_a_machine_sent_it() {
    use mail_domain::Automatic;
    use mail_mime::{parse, parse_headers};
    let said = |headers: &[(&str, &str)]| parse_headers(headers.iter().copied()).automatic;
    // A person's reply, whatever its subject says.
    assert_eq!(said(&[("From", "Ana <ana@example.com>"), ("Subject", "Out of office plans")]), Automatic::No);
    // RFC 3464: a delivery status report, from any address.
    let report = "multipart/report; report-type=delivery-status; boundary=\"b\"";
    assert_eq!(
        said(&[("From", "it@example.com"), ("Subject", "About your message"), ("Content-Type", report)]),
        Automatic::Bounce
    );
    assert_eq!(
        said(&[("X-Failed-Recipients", "gone@example.com"), ("Subject", "Mail delivery failed")]),
        Automatic::Bounce
    );
    // A report of something else (a read receipt) is not a failure.
    let receipt = "multipart/report; report-type=disposition-notification; boundary=\"b\"";
    assert_eq!(said(&[("Content-Type", receipt)]), Automatic::No);
    // RFC 3834 and the responders' own marks.
    assert_eq!(said(&[("Auto-Submitted", "auto-replied"), ("Subject", "Re: Launch day")]), Automatic::Reply);
    assert_eq!(said(&[("Auto-Submitted", "Auto-Replied; owner-email=\"ben@example.com\"")]), Automatic::Reply);
    assert_eq!(said(&[("X-Autoreply", "yes")]), Automatic::Reply);
    assert_eq!(said(&[("X-Autorespond", "Away until Monday")]), Automatic::Reply);
    assert_eq!(said(&[("Precedence", "auto_reply")]), Automatic::Reply);
    // Made by a machine, but not in answer to anyone: a receipt, a notification.
    assert_eq!(said(&[("Auto-Submitted", "auto-generated"), ("Subject", "Your receipt")]), Automatic::No);
    assert_eq!(said(&[("Auto-Submitted", "no"), ("Precedence", "bulk"), ("X-Autoreply", "no")]), Automatic::No);

    // The same from a whole message, as IMAP gives it.
    let raw = b"From: Mail Delivery Subsystem <mailer-daemon@example.com>\r\n\
                To: me@example.com\r\n\
                Subject: Returned mail\r\n\
                Content-Type: multipart/report; report-type=delivery-status; boundary=\"x\"\r\n\r\n\
                --x\r\nContent-Type: text/plain\r\n\r\nThe address was not found.\r\n--x--\r\n";
    assert_eq!(parse(raw).unwrap().headers.automatic, Automatic::Bounce);
    let away = b"From: Ben <ben@example.com>\r\nSubject: Re: Launch day\r\nAuto-Submitted: auto-replied\r\n\r\nBack Monday.\r\n";
    assert_eq!(parse(away).unwrap().headers.automatic, Automatic::Reply);
}
