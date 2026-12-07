#!/usr/bin/env python3
"""Zero-dependency document (EPUB/MD/TXT) & ad-free URL/web-text importer for KittenReader.

Security & ad-blocking model for URL import:
- Single plain HTTP GET via Python stdlib (zero JS engine, zero image downloads, zero sub-resources,
  zero cookies stored, zero third-party ad/tracker/CMP connections).
- Strict SSRF guard: only public http/https hosts; resolves DNS and blocks loopback/private/link-local/
  reserved IPs on initial URL AND every redirect hop (max 5 redirects).
- Blocks known ad/tracker redirect domains and strips utm_*/fbclid/gclid tracking parameters.
- Detects server-side cookie/paywalls cleanly instead of returning garbage.
"""
from __future__ import annotations

import html
import ipaddress
import json
import os
import posixpath
import re
import socket
import ssl
import sys
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
from html.parser import HTMLParser

sys.dont_write_bytecode = True
os.environ["PYTHONDONTWRITEBYTECODE"] = "1"

MAX_HTML_BYTES = 4 * 1024 * 1024
MAX_DOC_BYTES = 25 * 1024 * 1024
MAX_REDIRECTS = 5
FETCH_TIMEOUT_S = 10.0

USER_AGENT = "KittenReader/0.0.12 (macOS local text-to-speech reader; +https://github.com/33storion-collap/KittenReader)"

TRACKING_PARAMS = {
    "fbclid", "gclid", "dclid", "yclid", "msclkid", "mc_cid", "mc_eid",
    "wt_mc", "wt_cc1", "wt_cc2", "wt_zmc", "icid", "cmpid", "s_cid",
    "ref_src", "ref_url", "spm", "igshid", "_hsenc", "_hsmi", "vero_id",
}

BLOCKED_AD_DOMAINS = (
    "doubleclick.net", "googlesyndication.com", "googleadservices.com",
    "googletagmanager.com", "google-analytics.com", "outbrain.com",
    "taboola.com", "criteo.com", "adnxs.com", "amazon-adsystem.com",
    "pubmatic.com", "rubiconproject.com", "openx.net", "casalemedia.com",
    "smartadserver.com", "adform.net", "yieldlab.net", "stroeerdigitalgroup.de",
    "ioam.de", "ivwbox.de", "sourcepoint.com", "usercentrics.eu",
    "onetrust.com", "didomi.io", "consentmanager.net", "cookiebot.com", "quantcast.com",
    "scorecardresearch.com", "adsrvr.org", "moatads.com",
)

SKIP_TAGS = {
    "script", "style", "noscript", "template", "svg", "canvas", "iframe",
    "object", "embed", "audio", "video", "source", "picture", "img",
    "figure", "figcaption", "nav", "footer", "aside", "form", "button",
    "select", "option", "textarea", "input", "label", "dialog", "menu",
    "head", "title", "meta", "link",
}

BLOCK_TAGS = {
    "p", "h1", "h2", "h3", "h4", "h5", "h6", "li", "blockquote",
    "section", "article", "main", "div", "tr", "dt", "dd", "br", "hr",
}

NOISE_ATTR_RE = re.compile(
    r"(?:^|[\s_\-/])("
    r"ad|ads|adv|advert|advertisement|adbox|adslot|adunit|adserver|anzeige|werbung|"
    r"sponsored|sponsor|promo|promoted|outbrain|taboola|recommender|recommendation|"
    r"cookie|cookies|consent|gdpr|dsgvo|cmp|privacy-banner|paywall|pur-abo|abo-box|plus-wall|"
    r"newsletter|subscribe|subscription|signup|login|account|"
    r"share|sharing|social|bookmark|toolbar|breadcrumb|breadcrumbs|pagination|pager|"
    r"sidebar|rail|widget|related|teaser|more-stories|read-more|also-read|weiterlesen|mehr-zum-thema|"
    r"comment|comments|discussion|forum|meta-info|byline|author-bio|author-box|"
    r"caption|figcaption|image-credit|photo-credit|copyright|imprint|impressum|footer|navbar|menu|masthead|"
    r"toc|mw-editsection|mw-jump-link|navbox|infobox|reflist|references|hatnote|ambox|mbox|noprint|sistersitebox|catlinks"
    r")(?:$|[\s_\-/0-9])",
    re.IGNORECASE,
)

RAW_URL_RE = re.compile(r"\b(?:https?://|www\.)[^\s<>\"')\]}]+", re.IGNORECASE)
IMG_FILENAME_RE = re.compile(
    r"\b[\w\-./]{2,80}\.(?:jpe?g|png|gif|webp|avif|svg|bmp|tiff?|ico|heic)(?:\?[^\s]*)?\b",
    re.IGNORECASE,
)
PHOTO_CREDIT_RE = re.compile(
    r"(?:\(\s*)?(?:Foto|Bild|Bilder|Grafik|Illustration|Quelle|Credit|Image|Photo|Copyright|©)\s*[:/]\s*[^.!?\n]{2,110}(?:\))?",
    re.IGNORECASE,
)
STANDALONE_NOISE_LINE_RE = re.compile(
    r"^\s*(?:"
    r"(?:anzeige|werbung|advertisement|sponsored|gesponsert|empfohlener inhalt)(?:\s*[:–—-].*)?|"
    r"weiterlesen|mehr zum thema|das könnte sie auch interessieren|ähnliche artikel|verwandte artikel|"
    r"artikel teilen|teilen|merkzettel|merken|drucken|kommentare?(?:\s*\(\d+\))?|zur startseite|"
    r"cookies?\s+(?:akzeptieren|ablehnen|verwalten|einstellungen?)(?:\s*[·|•–—-].*)?|alle\s+(?:akzeptieren|ablehnen)|"
    r"datenschutz(?:einstellungen|hinweis)?|einwilligung\s+widerrufen|privatsphäre(?:-einstellungen)?|"
    r"newsletter\s+abonnieren|jetzt\s+abonnieren|anmelden|registrieren|einloggen|"
    r"lesedauer\s*:?\s*\d+\s*min\.?|stand\s*:\s*[\d.:,\s]+(?:uhr)?|"
    r"bild\s+\d+\s*(?:von|/)\s*\d+|zurück|weiter|schließen|menü|suche|"
    r"aus\s+wikipedia,\s+der\s+freien\s+enzyklopädie|\(weitergeleitet\s+von\s+[^)]+\)"
    r")\s*$",
    re.IGNORECASE,
)
CONSENT_WALL_RE = re.compile(
    r"(?:pur-?abo|mit\s+werbung\s+und\s+tracking|cookies?\s+zustimmen|nutzung\s+aller\s+cookies|"
    r"cookies?\s+und\s+tracking|einwilligung\s+erforderlich|details\s+zum\s+tracking|"
    r"javascript\s+(?:aktivieren|erforderlich|must\s+be\s+enabled)|enable\s+javascript|"
    r"please\s+verify\s+you\s+are\s+(?:a\s+)?human|access\s+denied|just\s+a\s+moment|"
    r"abo\s+abschließen|bereits\s+abonnent|jetzt\s+weiterlesen\s+mit)",
    re.IGNORECASE,
)


def _strip_tracking_params(url: str) -> str:
    p = urllib.parse.urlsplit(url)
    if not p.query:
        return url
    pairs = urllib.parse.parse_qsl(p.query, keep_blank_values=True)
    clean = [
        (k, v)
        for k, v in pairs
        if not k.lower().startswith("utm_") and k.lower() not in TRACKING_PARAMS
    ]
    return urllib.parse.urlunsplit((p.scheme, p.netloc, p.path, urllib.parse.urlencode(clean), ""))


def _is_blocked_ad_host(host: str) -> bool:
    h = (host or "").strip().lower().rstrip(".")
    return any(h == d or h.endswith("." + d) for d in BLOCKED_AD_DOMAINS)


def _validate_public_url(url: str) -> str:
    p = urllib.parse.urlsplit(url)
    if p.scheme.lower() not in ("http", "https"):
        raise ValueError("Nur http:// und https:// Links werden unterstützt.")
    host = (p.hostname or "").strip().lower()
    if not host:
        raise ValueError("Ungültiger Link ohne Hostnamen.")
    if host in ("localhost", "localhost.localdomain") or host.endswith(".local") or host.endswith(".internal"):
        raise ValueError("Lokale Netzwerk-Adressen sind aus Sicherheitsgründen gesperrt.")
    if _is_blocked_ad_host(host):
        raise ValueError(f"Werbe-/Tracker-Domain blockiert: {host}")

    try:
        infos = socket.getaddrinfo(host, p.port or (443 if p.scheme == "https" else 80), type=socket.SOCK_STREAM)
    except socket.gaierror as exc:
        raise ValueError(f"Domain nicht erreichbar: {host}") from exc

    if not infos:
        raise ValueError(f"Keine IP-Adresse gefunden für: {host}")

    for _, _, _, _, sockaddr in infos:
        ip_str = sockaddr[0]
        ip = ipaddress.ip_address(ip_str)
        if ip.is_private or ip.is_loopback or ip.is_link_local or ip.is_multicast or ip.is_reserved or ip.is_unspecified:
            raise ValueError("Interne oder private Zieladressen sind gesperrt.")
    return _strip_tracking_params(url)


class _SafeRedirectHandler(urllib.request.HTTPRedirectHandler):
    def __init__(self) -> None:
        self._hops = 0

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        self._hops += 1
        if self._hops > MAX_REDIRECTS:
            raise ValueError("Zu viele Weiterleitungen.")
        joined = urllib.parse.urljoin(req.full_url, newurl)
        safe_url = _validate_public_url(joined)
        return super().redirect_request(req, fp, code, msg, headers, safe_url)


def _clean_article_text(text: str, aggressive: bool = True, strip_credits: bool | None = None) -> str:
    """Remove raw URLs, image filenames, photo credits, ad/cookie lines, and tidy whitespace."""
    if not text:
        return ""
    s = html.unescape(text)
    s = s.replace("\r\n", "\n").replace("\r", "\n").replace("\u00a0", " ").replace("\u200b", "").replace("\xad", "")
    # Markdown images & links (safe even on copied web/markdown text)
    s = re.sub(r"!\[[^\]]*\]\([^)]*\)", "", s)
    s = re.sub(r"\[([^\]]+)\]\((?:https?://|www\.|/|#)[^)]*\)", r"\1", s)
    # Strip raw URLs and image filenames
    s = RAW_URL_RE.sub("", s)
    s = IMG_FILENAME_RE.sub("", s)
    if aggressive if strip_credits is None else strip_credits:
        s = PHOTO_CREDIT_RE.sub("", s)

    out_lines: list[str] = []
    seen_short: set[str] = set()
    for raw_line in s.split("\n"):
        line = re.sub(r"[ \t]+", " ", raw_line).strip()
        line = re.sub(r"\(\s*\)|\[\s*\]", "", line).strip()
        line = re.sub(r"\s+([,.;:!?])", r"\1", line)
        if not line:
            if out_lines and out_lines[-1] != "":
                out_lines.append("")
            continue
        if STANDALONE_NOISE_LINE_RE.match(line):
            continue
        # Drop isolated symbolic/separator lines without letters or digits (e.g. "· · ·", "|", "»").
        if re.fullmatch(r"[\W_]+", line):
            continue
        # Drop isolated web pagination counters like "1 / 12" only during aggressive web cleaning.
        if aggressive and re.fullmatch(r"\d+\s*/\s*\d+", line):
            continue
        if aggressive:
            # Drop short pure UI/navigation fragments without punctuation if repeated
            low = line.lower()
            if len(line) <= 36 and not re.search(r"[.!?]$", line):
                if low in seen_short:
                    continue
                seen_short.add(low)
        out_lines.append(line)

    cleaned = "\n".join(out_lines)
    cleaned = re.sub(r"\n{3,}", "\n\n", cleaned).strip()
    return cleaned


class _ArticleDOMParser(HTMLParser):
    """Lightweight Readability-style HTML tree extractor (zero external deps, ignores ads/images/nav)."""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.title = ""
        self._in_title = False
        self._in_jsonld = False
        self._jsonld_buf: list[str] = []
        self.jsonld_docs: list[str] = []

        self._skip_depth = 0
        self._in_a = 0
        # Stack of candidate container dicts: {tag, bonus, text_parts, link_chars, total_chars, p_count}
        self._containers: list[dict] = [
            {"tag": "root", "bonus": 0.0, "parts": [], "link_chars": 0, "total_chars": 0, "p_count": 0}
        ]
        self.candidates: list[dict] = []
        self._tag_stack: list[tuple[str, bool]] = []  # (tag, pushed_container)

    def _is_noise_attrs(self, tag: str, attrs: dict[str, str]) -> bool:
        if tag in ("html", "body"):
            return False
        if attrs.get("aria-hidden") == "true" or "hidden" in attrs:
            return True
        style = (attrs.get("style") or "").replace(" ", "").lower()
        if "display:none" in style or "visibility:hidden" in style:
            return True
        role = (attrs.get("role") or "").lower()
        if role in ("navigation", "banner", "complementary", "contentinfo", "search", "dialog", "alertdialog", "menubar", "menu"):
            return True
        blob = " ".join(
            attrs.get(k, "") for k in ("class", "id", "aria-label", "data-component", "data-testid", "data-module")
        )
        if not blob.strip():
            return False
        # Do not drop an explicit main/article container just because its class mentions "article-share" or similar
        if tag in ("article", "main"):
            return False
        return bool(NOISE_ATTR_RE.search(blob))

    def handle_starttag(self, tag: str, attrs_list: list[tuple[str, str | None]]) -> None:
        t = tag.lower()
        attrs = {k.lower(): (v or "") for k, v in attrs_list}

        if t == "script" and attrs.get("type", "").lower().startswith("application/ld+json"):
            self._in_jsonld = True
            self._jsonld_buf = []
            self._skip_depth += 1
            return
        if t == "title" and not self.title:
            self._in_title = True
            self._skip_depth += 1
            return
        if t == "meta":
            prop = (attrs.get("property") or attrs.get("name") or "").lower()
            if prop in ("og:title", "twitter:title") and attrs.get("content") and not self.title:
                self.title = attrs["content"].strip()
            return

        if self._skip_depth > 0:
            if t not in ("br", "hr", "img", "meta", "link", "input", "source", "area", "col", "wbr"):
                self._skip_depth += 1
            return

        if t in SKIP_TAGS or self._is_noise_attrs(t, attrs):
            if t not in ("br", "hr", "img", "meta", "link", "input", "source", "area", "col", "wbr"):
                self._skip_depth = 1
            return

        if t == "a":
            self._in_a += 1

        pushed = False
        if t in ("article", "main", "section", "div"):
            cls_id = f"{attrs.get('class', '')} {attrs.get('id', '')}".lower()
            bonus = 0.0
            if t == "article":
                bonus += 40.0
            elif t == "main":
                bonus += 25.0
            if re.search(r"article|story|content|entry|post|body|mw-parser-output|text", cls_id):
                bonus += 15.0
            self._containers.append(
                {"tag": t, "bonus": bonus, "parts": [], "link_chars": 0, "total_chars": 0, "p_count": 0}
            )
            pushed = True

        if t in BLOCK_TAGS:
            self._append_text("\n")
            if t == "p":
                for c in self._containers:
                    c["p_count"] += 1
        self._tag_stack.append((t, pushed))

    def handle_endtag(self, tag: str) -> None:
        t = tag.lower()
        if t == "script" and self._in_jsonld:
            self._in_jsonld = False
            raw = "".join(self._jsonld_buf).strip()
            if raw:
                self.jsonld_docs.append(raw)
            self._skip_depth = max(0, self._skip_depth - 1)
            return
        if t == "title" and self._in_title:
            self._in_title = False
            self._skip_depth = max(0, self._skip_depth - 1)
            return

        if self._skip_depth > 0:
            self._skip_depth -= 1
            return

        if t == "a" and self._in_a > 0:
            self._in_a -= 1
        if t in BLOCK_TAGS:
            self._append_text("\n")

        # Unwind matching tag stack cleanly
        for i in range(len(self._tag_stack) - 1, -1, -1):
            st_tag, pushed = self._tag_stack[i]
            if st_tag == t:
                popped = self._tag_stack[i:]
                del self._tag_stack[i:]
                for _, was_pushed in reversed(popped):
                    if was_pushed and len(self._containers) > 1:
                        finished = self._containers.pop()
                        if finished["total_chars"] >= 180:
                            self.candidates.append(finished)
                break

    def _append_text(self, chunk: str) -> None:
        for c in self._containers:
            c["parts"].append(chunk)

    def handle_data(self, data: str) -> None:
        if self._in_jsonld:
            self._jsonld_buf.append(data)
            return
        if self._in_title:
            self.title += data
            return
        if self._skip_depth > 0:
            return
        txt = re.sub(r"\s+", " ", data)
        if not txt.strip():
            if txt:
                self._append_text(" ")
            return
        n = len(txt.strip())
        for c in self._containers:
            c["parts"].append(txt)
            c["total_chars"] += n
            if self._in_a > 0:
                c["link_chars"] += n

    def extract_best(self) -> tuple[str, str]:
        title = re.sub(r"\s+", " ", html.unescape(self.title)).strip()
        # Score DOM candidates by readable prose density (reward paragraphs & sentences, penalize link walls)
        best_text = ""
        best_score = -1.0
        pool = list(self.candidates) + [self._containers[0]]
        for c in pool:
            raw = "".join(c["parts"])
            clean = _clean_article_text(raw, aggressive=True)
            words = clean.split()
            if len(words) < 25:
                continue
            link_ratio = c["link_chars"] / max(1, c["total_chars"])
            if link_ratio > 0.62 and c["tag"] != "article":
                continue
            sent_cnt = len(re.findall(r"[.!?](?:\s|$)", clean))
            # Prefer dense article container over giant root wrapper with sidebar/nav leftovers
            score = (
                len(words) * (1.0 - min(0.85, link_ratio))
                + sent_cnt * 6.0
                + min(30, c["p_count"]) * 4.0
                + c["bonus"] * 4.0
            )
            if c["tag"] == "root":
                score *= 0.65
            if score > best_score:
                best_score = score
                best_text = clean

        # Cross-check JSON-LD articleBody (often cleaner than ad-riddled HTML!)
        jsonld_text = ""
        jsonld_title = ""
        for raw_doc in self.jsonld_docs:
            try:
                obj = json.loads(raw_doc)
            except Exception:
                continue
            nodes = obj if isinstance(obj, list) else ([obj] if isinstance(obj, dict) else [])
            expanded = []
            for n in nodes:
                if isinstance(n, dict) and isinstance(n.get("@graph"), list):
                    expanded.extend(x for x in n["@graph"] if isinstance(x, dict))
                elif isinstance(n, dict):
                    expanded.append(n)
            for node in expanded:
                body = node.get("articleBody")
                if isinstance(body, str) and len(body.split()) > len(jsonld_text.split()):
                    jsonld_text = _clean_article_text(body, aggressive=True)
                    hl = node.get("headline") or node.get("name")
                    if isinstance(hl, str) and hl.strip():
                        jsonld_title = html.unescape(hl.strip())

        if jsonld_text and (len(jsonld_text.split()) >= max(60, int(len(best_text.split()) * 0.78))):
            best_text = jsonld_text
            if jsonld_title:
                title = jsonld_title

        return title, best_text


def fetch_article_url(url: str) -> dict:
    """Fetch a public web article via 1 zero-JS, zero-cookie, zero-ad-connection GET and extract clean prose."""
    safe_url = _validate_public_url(url)
    ctx = ssl.create_default_context()
    opener = urllib.request.build_opener(
        urllib.request.HTTPSHandler(context=ctx),
        urllib.request.HTTPHandler(),
        _SafeRedirectHandler(),
    )
    req = urllib.request.Request(
        safe_url,
        headers={
            "User-Agent": USER_AGENT,
            "Accept": "text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.5",
            "Accept-Language": "de-DE,de;q=0.9,en;q=0.6",
            "DNT": "1",
            "Sec-GPC": "1",
            "Cache-Control": "no-cache",
        },
    )
    try:
        with opener.open(req, timeout=FETCH_TIMEOUT_S) as resp:
            ctype = (resp.headers.get("Content-Type") or "").lower()
            raw = resp.read(MAX_HTML_BYTES + 1)
            if len(raw) > MAX_HTML_BYTES:
                raw = raw[:MAX_HTML_BYTES]
            charset = resp.headers.get_content_charset() or "utf-8"
            final_url = resp.geturl()
    except urllib.error.HTTPError as exc:
        if exc.code in (401, 402, 403, 429, 451):
            raise ValueError(
                f"Seite blockiert direkten Abruf (HTTP {exc.code}) - bitte Text direkt im Browser markieren und hier reinziehen."
            ) from exc
        raise ValueError(f"Abruf fehlgeschlagen (HTTP {exc.code}).") from exc
    except urllib.error.URLError as exc:
        raise ValueError(f"Verbindung fehlgeschlagen: {exc.reason}") from exc

    text_raw = raw.decode(charset, errors="replace")
    if "text/plain" in ctype or "text/markdown" in ctype:
        body = _clean_article_text(text_raw, aggressive=False)
        title = posixpath.basename(urllib.parse.urlsplit(final_url).path) or urllib.parse.urlsplit(final_url).netloc
        if len(body.split()) < 10:
            raise ValueError("Kein lesbarer Text unter diesem Link gefunden.")
        return {
            "ok": True,
            "sourceType": "url",
            "title": title,
            "url": final_url,
            "chapters": [{"title": title, "text": body}],
        }

    if ctype and not any(k in ctype for k in ("html", "xml", "text")):
        raise ValueError(f"Nicht unterstützter Inhaltstyp ({ctype.split(';')[0]}).")

    parser = _ArticleDOMParser()
    parser.feed(text_raw)
    parser.close()
    title, body = parser.extract_best()

    words = body.split()
    if len(words) < 40:
        if CONSENT_WALL_RE.search(text_raw[:25000]) or CONSENT_WALL_RE.search(body):
            raise ValueError(
                "Seite zeigt eine Cookie- oder Paywall ohne Artikeltext - Text bitte im Browser markieren und hier reinziehen."
            )
        raise ValueError(
            "Kein Artikeltext extrahierbar (Seite lädt Inhalt vermutlich erst per JavaScript) - Text bitte direkt kopieren und einfügen."
        )

    # Check if opening of body itself is a server-side consent/cookie/paywall notice (e.g. Golem Pur)
    lead_hits = len(CONSENT_WALL_RE.findall(body[:1200]))
    if lead_hits >= 2 or (len(words) < 120 and lead_hits >= 1):
        raise ValueError(
            "Seite liefert nur einen Cookie- oder Abo-Hinweis - Text bitte im Browser markieren und hier reinziehen."
        )

    # Prepend clean article title as heading line if not already starting with it
    clean_title = re.sub(r"\s*[|–—-]\s*[^|–—-]{2,40}$", "", title).strip() or title
    if clean_title and not body.lower().startswith(clean_title[:24].lower()):
        full_text = f"{clean_title}\n\n{body}"
    else:
        full_text = body

    return {
        "ok": True,
        "sourceType": "url",
        "title": clean_title or urllib.parse.urlsplit(final_url).netloc,
        "url": final_url,
        "chapters": [{"title": clean_title or "Artikel", "text": full_text}],
    }


def _strip_html_simple(raw_html: str) -> str:
    parser = _ArticleDOMParser()
    parser.feed(raw_html)
    parser.close()
    _, body = parser.extract_best()
    if body:
        return body
    # Fallback for short HTML snippets (e.g. a few copied sentences from Safari)
    cleaned = re.sub(r"<(script|style|noscript|svg|figure|figcaption|nav|aside)[^>]*>.*?</\1>", " ", raw_html, flags=re.I | re.S)
    cleaned = re.sub(r"<(?:br|p|div|li|h[1-6]|tr)[^>]*>", "\n", cleaned, flags=re.I)
    cleaned = re.sub(r"<[^>]+>", " ", cleaned)
    return _clean_article_text(cleaned, aggressive=False, strip_credits=True)


def clean_pasted_web_text(text: str, html_snippet: str = "") -> str:
    """Clean copied/dropped web text or HTML without harming normal user prose."""
    if html_snippet and len(html_snippet.strip()) > 20:
        cand = _strip_html_simple(html_snippet)
        if len(cand.split()) >= 5:
            return cand
        # Fallback for very short HTML snippets (< 25 words)
        no_tags = re.sub(r"<(script|style|noscript|svg|picture|figure|figcaption|aside|nav|footer|button|form)[^>]*>.*?</\1>", " ", html_snippet, flags=re.I | re.S)
        no_tags = re.sub(r"<img\b[^>]*>", " ", no_tags, flags=re.I)
        no_tags = re.sub(r"<(?:br|p|div|li|h[1-6]|tr|blockquote)[^>]*>", "\n", no_tags, flags=re.I)
        no_tags = re.sub(r"<[^>]+>", " ", no_tags)
        cand = _clean_article_text(no_tags, aggressive=True, strip_credits=True)
        if len(cand.split()) >= 5:
            return cand
    return _clean_article_text(text, aggressive=False, strip_credits=True)


def _repair_line_wraps(text: str) -> str:
    """Repair PDF/TXT hyphenation and hard line wraps while preserving real paragraph breaks."""
    s = text.replace("\r\n", "\n").replace("\r", "\n")
    # Fix soft hyphenation across line breaks ("Entwick-\nlung" -> "Entwicklung")
    s = re.sub(r"([A-Za-zÄÖÜäöüß])-\n([a-zäöüß])", r"\1\2", s)
    # Preserve blank-line paragraph breaks, unwrap single hard line breaks inside sentences
    paras = re.split(r"\n{2,}", s)
    fixed = []
    for p in paras:
        lines = [ln.strip() for ln in p.split("\n") if ln.strip()]
        if not lines:
            continue
        merged = lines[0]
        for ln in lines[1:]:
            if re.search(r"[.!?:…]$", merged) and len(ln) <= 70 and re.match(r"^[A-ZÄÖÜ0-9]", ln):
                merged += "\n" + ln
            else:
                merged += " " + ln
        fixed.append(merged)
    return "\n\n".join(fixed).strip()


def _decode_text_bytes(raw: bytes) -> str:
    """Decode TXT/MD bytes with BOM detection (UTF-8/16/32) and NUL-byte rejection."""
    if raw.startswith((b"\xff\xfe\x00\x00", b"\x00\x00\xfe\xff")):
        try:
            txt = raw.decode("utf-32")
        except UnicodeDecodeError as exc:
            raise ValueError("Textdatei hat eine ungültige UTF-32-Kodierung.") from exc
    elif raw.startswith((b"\xff\xfe", b"\xfe\xff")):
        try:
            txt = raw.decode("utf-16")
        except UnicodeDecodeError as exc:
            raise ValueError("Textdatei hat eine ungültige UTF-16-Kodierung.") from exc
    elif raw.startswith(b"\xef\xbb\xbf"):
        try:
            txt = raw.decode("utf-8-sig")
        except UnicodeDecodeError:
            txt = raw[3:].decode("latin-1", errors="replace")
    else:
        try:
            txt = raw.decode("utf-8")
        except UnicodeDecodeError:
            txt = raw.decode("latin-1", errors="replace")
    if "\x00" in txt:
        raise ValueError("Datei enthält ungültige Binär- oder Nullbytes (keine lesbare Textdatei).")
    return txt


def _read_bounded_doc_bytes(path: str, label: str) -> bytes:
    limit_mb = max(1, MAX_DOC_BYTES // (1024 * 1024))
    if os.path.getsize(path) > MAX_DOC_BYTES:
        raise ValueError(f"{label} ist zu groß (> {limit_mb} MB).")
    with open(path, "rb") as f:
        raw = f.read(MAX_DOC_BYTES + 1)
    if len(raw) > MAX_DOC_BYTES:
        raise ValueError(f"{label} ist zu groß (> {limit_mb} MB).")
    return raw


def _import_markdown(path: str) -> dict:
    raw = _read_bounded_doc_bytes(path, "Markdown-Datei")
    txt = _decode_text_bytes(raw)

    # Strip YAML frontmatter
    txt = re.sub(r"\A---\s*\n.*?\n---\s*\n", "", txt, flags=re.S)
    # Remove fenced code blocks' fence markers, keep concise prose, strip images/links/formatting
    def _clean_md_block(block: str) -> str:
        b = re.sub(r"```[^\n]*\n(.*?)```", "", block, flags=re.S)
        b = re.sub(r"!\[[^\]]*\]\([^)]*\)", "", b)
        b = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", b)
        b = re.sub(r"<[^>]+>", " ", b)
        b = re.sub(r"^[>\s]*[-*+]\s+", "", b, flags=re.M)
        b = re.sub(r"`([^`]+)`", r"\1", b)
        b = re.sub(r"(\*\*|__|\*|_)(.+?)\1", r"\2", b)
        b = re.sub(r"^\s*#{1,6}\s+", "", b, flags=re.M)
        b = re.sub(r"^\s*[-*_]{3,}\s*$", "", b, flags=re.M)
        return _clean_article_text(b, aggressive=False)

    doc_title = os.path.splitext(os.path.basename(path))[0]
    sections: list[tuple[str, list[str], bool]] = []
    cur_title = doc_title
    cur_lines: list[str] = []
    cur_has_heading = False
    for line in txt.splitlines():
        m = re.match(r"^\s*(#{1,2})\s+(.+?)\s*#*\s*$", line)
        if m:
            if cur_lines:
                sections.append((cur_title, cur_lines, cur_has_heading))
            cur_title = re.sub(r"[*_`]", "", m.group(2)).strip() or doc_title
            cur_lines = [cur_title]
            cur_has_heading = True
        else:
            cur_lines.append(line)
    if cur_lines:
        sections.append((cur_title, cur_lines, cur_has_heading))

    chapters = []
    for stitle, slines, has_heading in sections:
        body = _clean_md_block("\n".join(slines))
        if not body:
            continue
        # Keep every section with real body text (even 1-word short chapters like "Epilog\nEnde."),
        # while skipping empty wrapper headings (e.g. a lone "# Book Title" directly before "## Chapter 1").
        inner = _clean_md_block("\n".join(slines[1:])) if has_heading else body
        if inner:
            chapters.append({"title": stitle, "text": body})
    if not chapters:
        body = _clean_md_block(txt)
        if not body:
            raise ValueError("Markdown-Datei enthält keinen lesbaren Text.")
        chapters = [{"title": doc_title, "text": body}]
    return {"ok": True, "sourceType": "md", "title": doc_title, "chapters": chapters}


def _import_txt(path: str) -> dict:
    raw = _read_bounded_doc_bytes(path, "Textdatei")
    txt = _decode_text_bytes(raw)
    body = _clean_article_text(_repair_line_wraps(txt), aggressive=False)
    if not body:
        raise ValueError("Textdatei ist leer.")
    title = os.path.splitext(os.path.basename(path))[0]
    return {"ok": True, "sourceType": "txt", "title": title, "chapters": [{"title": title, "text": body}]}


def _import_epub(path: str) -> dict:
    if os.path.getsize(path) > MAX_DOC_BYTES * 2:
        raise ValueError("EPUB-Datei ist zu groß (> 50 MB).")
    with zipfile.ZipFile(path, "r") as zf:
        # 1) Locate OPF path via META-INF/container.xml
        opf_path = ""
        try:
            cxml = ET.fromstring(zf.read("META-INF/container.xml"))
            for elem in cxml.iter():
                if elem.tag.endswith("rootfile") and elem.attrib.get("full-path"):
                    opf_path = elem.attrib["full-path"]
                    break
        except Exception:
            for name in zf.namelist():
                if name.lower().endswith(".opf"):
                    opf_path = name
                    break
        if not opf_path:
            raise ValueError("Ungültige EPUB-Datei (OPF nicht gefunden).")

        opf_dir = posixpath.dirname(opf_path)
        opf = ET.fromstring(zf.read(opf_path))

        book_title = os.path.splitext(os.path.basename(path))[0]
        manifest: dict[str, tuple[str, str]] = {}  # id -> (href, media_type)
        spine_ids: list[str] = []
        nav_href = ""
        ncx_href = ""

        for elem in opf.iter():
            tag = elem.tag.split("}")[-1].lower()
            if tag == "title" and elem.text and elem.text.strip():
                book_title = elem.text.strip()
            elif tag == "item":
                iid = elem.attrib.get("id", "")
                href = urllib.parse.unquote(elem.attrib.get("href", ""))
                mtype = elem.attrib.get("media-type", "")
                props = elem.attrib.get("properties", "")
                if iid and href:
                    manifest[iid] = (href, mtype)
                if "nav" in props.split():
                    nav_href = href
                if mtype == "application/x-dtbncx+xml" or href.lower().endswith(".ncx"):
                    ncx_href = href
            elif tag == "itemref":
                idref = elem.attrib.get("idref", "")
                if idref and elem.attrib.get("linear", "yes").lower() != "no":
                    spine_ids.append(idref)

        def _resolve(base_dir: str, rel: str) -> str:
            rel_clean = rel.split("#", 1)[0]
            return posixpath.normpath(posixpath.join(base_dir, rel_clean)) if base_dir else posixpath.normpath(rel_clean)

        # 2) Extract chapter titles from EPUB3 nav.xhtml or EPUB2 toc.ncx
        toc_titles: dict[str, str] = {}
        nav_full = ""
        if nav_href:
            try:
                nav_full = _resolve(opf_dir, nav_href)
                nav_dir = posixpath.dirname(nav_full)
                nav_raw = zf.read(nav_full).decode("utf-8", errors="replace")
                for m in re.finditer(r'<a[^>]+href="([^"]+)"[^>]*>(.*?)</a>', nav_raw, flags=re.I | re.S):
                    target = _resolve(nav_dir, urllib.parse.unquote(m.group(1)))
                    lbl = re.sub(r"<[^>]+>", "", html.unescape(m.group(2))).strip()
                    if lbl and target not in toc_titles:
                        toc_titles[target] = re.sub(r"\s+", " ", lbl)
            except Exception:
                pass
        if not toc_titles and ncx_href:
            try:
                ncx_full = _resolve(opf_dir, ncx_href)
                ncx_dir = posixpath.dirname(ncx_full)
                ncx = ET.fromstring(zf.read(ncx_full))
                for np_elem in ncx.iter():
                    if np_elem.tag.split("}")[-1].lower() == "navpoint":
                        lbl = ""
                        src = ""
                        for ch in np_elem.iter():
                            ct = ch.tag.split("}")[-1].lower()
                            if ct == "text" and ch.text and not lbl:
                                lbl = ch.text.strip()
                            elif ct == "content" and ch.attrib.get("src") and not src:
                                src = urllib.parse.unquote(ch.attrib["src"])
                        if lbl and src:
                            target = _resolve(ncx_dir, src)
                            if target not in toc_titles:
                                toc_titles[target] = lbl
            except Exception:
                pass

        # 3) Extract clean prose per spine document
        stub_name_re = re.compile(
            r"(?:^|[/_\-.])(cover|titlepage|title|halftitle|toc|nav|contents|imprint|colophon|copyright)(?:[/_\-.]|$)",
            re.I,
        )
        chapters = []
        fallback_chapters = []
        has_toc = bool(toc_titles)
        norm_book_title = re.sub(r"\s+", " ", book_title).strip().lower()
        for idx, sid in enumerate(spine_ids):
            if sid not in manifest:
                continue
            href, mtype = manifest[sid]
            if mtype and "html" not in mtype and "xml" not in mtype:
                continue
            full_path = _resolve(opf_dir, href)
            try:
                raw_xhtml = zf.read(full_path).decode("utf-8", errors="replace")
            except KeyError:
                continue
            body_m = re.search(r"<body[^>]*>(.*)</body>", raw_xhtml, flags=re.I | re.S)
            snippet = body_m.group(1) if body_m else raw_xhtml
            # Strip nav/toc elements inside XHTML chapters cleanly
            snippet = re.sub(r"<(script|style|svg|figure|figcaption|nav)[^>]*>.*?</\1>", " ", snippet, flags=re.I | re.S)
            snippet = re.sub(r"<(?:br|p|div|li|h[1-6]|tr|blockquote)[^>]*>", "\n", snippet, flags=re.I)
            snippet = re.sub(r"<[^>]+>", " ", snippet)
            clean = _clean_article_text(snippet, aggressive=False)
            word_count = len(clean.split())
            if word_count == 0:
                continue
            ch_title = toc_titles.get(full_path, "")
            if not ch_title:
                first_line = clean.splitlines()[0].strip()
                ch_title = first_line[:60] if 3 <= len(first_line) <= 70 else f"Kapitel {len(chapters) + 1}"
            entry = {"title": ch_title, "text": clean}
            fallback_chapters.append(entry)

            # Filter short front-matter/boilerplate stubs (cover, titlepage, nav/toc, unlabeled dividers)
            # while keeping genuine short chapters (TOC chapters, poems, dedications, TOC-less short books).
            is_stub_file = (bool(nav_full) and full_path == nav_full) or bool(stub_name_re.search(href) or stub_name_re.search(sid))
            if is_stub_file and word_count < 15:
                continue
            if full_path in toc_titles:
                if word_count < 2:
                    continue
            elif has_toc:
                if word_count < 15:
                    continue
            else:
                if word_count < 3 or clean.strip().lower() == norm_book_title:
                    continue
            chapters.append(entry)

    if not chapters:
        chapters = fallback_chapters
    if not chapters:
        raise ValueError("EPUB enthält keinen extrahierbaren Text.")
    return {"ok": True, "sourceType": "epub", "title": book_title, "chapters": chapters}


def import_file(path: str) -> dict:
    if not os.path.isfile(path):
        raise ValueError("Datei nicht gefunden.")
    ext = os.path.splitext(path)[1].lower()
    if ext == ".epub":
        return _import_epub(path)
    if ext in (".md", ".markdown"):
        return _import_markdown(path)
    if ext in (".txt", ".text"):
        return _import_txt(path)
    raise ValueError(f"Nicht unterstütztes Format: {ext}")


def main() -> None:
    if len(sys.argv) < 2:
        print(json.dumps({"ok": False, "error": "missing command"}))
        sys.exit(1)
    cmd = sys.argv[1]
    try:
        if cmd == "--url" and len(sys.argv) >= 3:
            res = fetch_article_url(sys.argv[2])
        elif cmd == "--file" and len(sys.argv) >= 3:
            res = import_file(sys.argv[2])
        elif cmd == "--clean-text":
            payload = json.loads(sys.stdin.read() or "{}")
            cleaned = clean_pasted_web_text(payload.get("text", ""), payload.get("html", ""))
            res = {"ok": True, "text": cleaned}
        else:
            res = {"ok": False, "error": f"unknown command: {cmd}"}
        print(json.dumps(res, ensure_ascii=False))
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False))
        sys.exit(1)


if __name__ == "__main__":
    main()
