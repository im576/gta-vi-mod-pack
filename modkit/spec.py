"""Turns a design spec written as plain text into the styled PDF.

The text lives in design/specs/<mod id>.md. design/template/ holds the look: spec.css, spec.js
(titles and page breaks) and the fonts. design/template/README.md lists what a spec can contain.
"""

from __future__ import annotations

import base64
import html
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

FACES = [("Pricedown", 900, "normal", "Pricedown-Black.otf"),
         ("Barlow", 400, "normal", "Barlow-Regular.ttf"),
         ("Barlow", 500, "normal", "Barlow-Medium.ttf"),
         ("Barlow", 600, "normal", "Barlow-SemiBold.ttf"),
         ("Barlow", 400, "italic", "Barlow-Italic.ttf"),
         ("Barlow Condensed", 500, "normal", "BarlowCondensed-Medium.ttf"),
         ("Barlow Condensed", 600, "normal", "BarlowCondensed-SemiBold.ttf"),
         ("Barlow Condensed", 700, "normal", "BarlowCondensed-Bold.ttf")]

GLYPHS = {
    "circle": '<circle cx="12" cy="12" r="5"/>',
    "square": '<rect x="7.5" y="7.5" width="9" height="9"/>',
    "triangle": '<path d="M12 6.5 17.5 16h-11z"/>',
    "cross": '<path d="m8 8 8 8m0-8-8 8"/>',
    "up": '<path class="solid" d="M12 7l5 9H7z"/>',
    "down": '<path class="solid" d="M12 17l5-9H7z"/>',
    "left": '<path class="solid" d="M7 12l9-5v10z"/>',
    "right": '<path class="solid" d="M17 12L8 7v10z"/>',
}

IMAGE_RE = re.compile(r"^!\[(.*?)\]\((\S+?)(?: (\d+%))?\)$")
BLOCK_START_RE = re.compile(r"^(#{2,3} |!\[|\||- |:::)")


class SpecError(Exception):
    pass


def read(path: Path) -> tuple[dict[str, list[str]], list[str]]:
    """The settings at the top (each name can repeat) and the lines below them."""
    lines = path.read_text(encoding="utf-8").splitlines()
    if not lines or lines[0] != "---" or "---" not in lines[1:]:
        raise SpecError(f"{path.name} must start with settings between two --- lines.")
    end = lines.index("---", 1)
    settings: dict[str, list[str]] = {}
    for line in lines[1:end]:
        if line.strip():
            name, _, value = line.partition(":")
            settings.setdefault(name.strip(), []).append(value.strip())
    if "title" not in settings:
        raise SpecError(f"{path.name} has no title.")
    return settings, lines[end + 1:]


def sections(path: Path) -> list[tuple[str, list[str]]]:
    """Every section as its heading and its lines, for reading as plain text."""
    found: list[tuple[str, list[str]]] = []
    for line in read(path)[1]:
        if line.startswith("## "):
            found.append((line[3:].strip(), []))
        elif found and line.strip():
            found[-1][1].append(line)
    return found


def button(match: re.Match) -> str:
    kind, name = match.groups()
    if name in GLYPHS:
        inner = GLYPHS[name]
    else:
        size = 13 if len(name) == 1 else 9.5
        inner = f'<text x="12" y="{12 + size * 0.36:.1f}" font-size="{size}">{name}</text>'
    ring = '<circle class="ring" cx="12" cy="12" r="13.6"/>' if kind == "hold" else ""
    return (f'<svg class="button" role="img" aria-label="{kind} {name}" viewBox="-3 -3 30 30">'
            f'{ring}<circle class="face" cx="12" cy="12" r="10.5"/>{inner}</svg>')


def inline(text: str) -> str:
    text = re.sub(r'(^|[\s(])"', r"\1“", text).replace('"', "”").replace("'", "’")
    text = html.escape(text, quote=False)
    text = re.sub(r"`([^`]+)`", r"<code>\1</code>", text)
    text = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", text)
    text = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", r'<a href="\2">\1</a>', text)
    return re.sub(r"\{(tap|hold):(\w+)\}", button, text)


def cells(line: str) -> list[str]:
    return [cell.strip() for cell in line.strip().strip("|").split("|")]


def figure(line: str, folder: Path) -> str:
    caption, source, width = IMAGE_RE.match(line).groups()
    image = (folder / source).resolve()
    if not image.is_file():
        raise SpecError(f"Image not found: {source}")
    tag, _, rest = caption.partition(" ")
    # A narrower picture has its caption beside it.
    beside = f' class="beside" style="grid-template-columns:{width} 1fr"' if width else ""
    return (f'<figure{beside}><img src="{image.as_uri()}" alt="{html.escape(caption)}">'
            f'<figcaption><b>{html.escape(tag)}</b> {inline(rest)}</figcaption></figure>')


def special(kind: str, title: str, body: list[str]) -> str:
    rows = [cells(line) for line in body if line.strip()]
    if kind in ("note", "hold"):
        text = "".join(f"<p>{inline(line)}</p>" for line in body if line.strip())
        return f'<aside class="{kind}"><h4>{inline(title)}</h4>{text}</aside>'
    if kind == "stats":
        return '<div class="stats">' + "".join(
            f"<div><strong>{inline(n)}</strong><span>{inline(label)}</span></div>"
            for n, label in rows) + "</div>"
    if kind == "timeline":
        return '<ol class="timeline">' + "".join(
            f"<li><b>{inline(when)}</b><h4>{inline(what)}</h4><p>{inline(text)}</p></li>"
            for when, what, text in rows) + "</ol>"
    if kind == "status":
        for state, *_ in rows:
            if state not in ("done", "check", "hold"):
                raise SpecError(f"Status must be done, check or hold, not '{state}'.")
        names = {"done": "Built", "check": "Check in game", "hold": "On hold"}
        return '<div class="status">' + "".join(
            f'<div class="{state}"><i>{names[state]}</i><b>{inline(what)}</b>'
            f"<span>{inline(text)}</span></div>" for state, what, text in rows) + "</div>"
    if kind == "contents":
        return '<nav class="contents"></nav>'
    raise SpecError(f"Unknown block '::: {kind}'.")


def body_html(lines: list[str], folder: Path) -> str:
    out: list[str] = []
    fresh = False  # the first paragraph of a section is its introduction
    i = 0
    while i < len(lines):
        line = lines[i].rstrip()
        i += 1
        if not line:
            continue
        if line.startswith("## "):
            if out:
                out.append("</section>")
            title = html.escape(line[3:].strip())
            out.append(f'<section data-title="{title}"><h1 data-title="{title}"></h1>')
            fresh = True
            continue
        if not out:
            raise SpecError(f"Text before the first ## heading: {line}")
        if line.startswith("### "):
            out.append(f"<h2>{inline(line[4:])}</h2>")
        elif line.startswith(":::"):
            kind, _, title = line[3:].strip().partition(" ")
            block = []
            while i < len(lines) and lines[i].strip() != ":::":
                block.append(lines[i])
                i += 1
            if i == len(lines):
                raise SpecError(f"'::: {kind}' is never closed with ':::'.")
            i += 1
            try:
                out.append(special(kind, title, block))
            except ValueError as error:
                raise SpecError(f"A row in '::: {kind}' has the wrong number of parts.") from error
        elif IMAGE_RE.match(line):
            figures = [figure(line, folder)]
            while i < len(lines) and IMAGE_RE.match(lines[i].rstrip()):
                figures.append(figure(lines[i].rstrip(), folder))
                i += 1
            out.append(f'<div class="figures n{len(figures)}">{"".join(figures)}</div>')
        elif line.startswith("|"):
            rows = [cells(line)]
            while i < len(lines) and lines[i].startswith("|"):
                rows.append(cells(lines[i]))
                i += 1
            rows = [row for row in rows if not all(re.fullmatch(r":?-+:?", c) for c in row)]
            head = "".join(f"<th>{inline(c)}</th>" for c in rows[0])
            rest = "".join("<tr>" + "".join(f"<td>{inline(c)}</td>" for c in row) + "</tr>"
                           for row in rows[1:])
            out.append(f'<table class="c{len(rows[0])}"><thead><tr>{head}</tr></thead>'
                       f"<tbody>{rest}</tbody></table>")
        elif line.startswith("- "):
            items = [line[2:]]
            while i < len(lines) and lines[i].startswith("- "):
                items.append(lines[i][2:].rstrip())
                i += 1
            out.append("<ul>" + "".join(f"<li>{inline(item)}</li>" for item in items) + "</ul>")
        else:
            text = [line]
            while i < len(lines) and lines[i].strip() and not BLOCK_START_RE.match(lines[i]):
                text.append(lines[i].strip())
                i += 1
            out.append(f'<p{" class=lead" if fresh else ""}>{inline(" ".join(text))}</p>')
        fresh = False
    out.append("</section>")
    return "\n".join(out)


def panels_html(settings: dict[str, list[str]], folder: Path) -> str:
    """The cover pictures, or a drawn sunset for a spec that has none."""
    panels = []
    for value in settings.get("cover", []):
        source, _, framing = value.partition("|")
        image = (folder / source.strip()).resolve()
        if not image.is_file():
            raise SpecError(f"Cover image not found: {source.strip()}")
        panels.append(f'<div style="background:url({image.as_uri()}) '
                      f'{framing.strip() or "center / cover"} no-repeat"></div>')
    if len(panels) not in (0, 1, 5):
        raise SpecError(f"A cover has 0, 1 or 5 pictures, not {len(panels)}.")
    if not panels:
        roads = "".join(f'<path d="M408 430 {x} 690"/>' for x in range(-1200, 2017, 201))
        lines = "".join(f'<path d="M0 {430 + n * n * 5}H816"/>' for n in range(1, 8))
        panels = ['<svg viewBox="0 0 816 690" preserveAspectRatio="xMidYMax slice"><defs>'
                  '<linearGradient id="sky" x2="0" y2="1"><stop stop-color="#0C0D1B"/>'
                  '<stop offset=".45" stop-color="#4b2378"/><stop offset=".8" stop-color="#CC46A0"/>'
                  '<stop offset="1" stop-color="#FF885F"/></linearGradient>'
                  '<linearGradient id="sun" x2="0" y2="1"><stop stop-color="#FFA948"/>'
                  '<stop offset="1" stop-color="#F76685"/></linearGradient></defs>'
                  '<path fill="url(#sky)" d="M0 0h816v430H0z"/><circle cx="408" cy="330" r="150" fill="url(#sun)"/>'
                  '<path fill="#0C0D1B" d="M0 430h816v260H0z"/>'
                  f'<g stroke="#CC46A0" stroke-width="1.5" fill="none">{roads}{lines}'
                  '<path d="M0 430H816"/></g></svg>']
        return f'<div class="panels n0">{panels[0]}</div>'
    return f'<div class="panels n{len(panels)}">{"".join(panels)}</div>'


def cover_html(settings: dict[str, list[str]], folder: Path) -> str:
    def one(name: str) -> str:
        return inline(settings.get(name, [""])[0])

    facts = "".join(f"<div><span>{inline(name)}</span><b>{inline(value)}</b></div>"
                    for name, value in (cells(fact) for fact in settings.get("fact", [])))
    return (f'<div class="page cover">{panels_html(settings, folder)}'
            f'<div class="fade"></div><div class="cover-text"><p class="kicker">{one("kicker")}</p>'
            f'<h1 class="cover-title" data-title="{html.escape(settings["title"][0])}"></h1>'
            f'<p class="tagline">{one("tagline")}</p><div class="facts">{facts}</div></div></div>')


def find_browser() -> Path:
    shells = sorted(Path.home().glob("Library/Caches/ms-playwright/chromium_headless_shell-*/*/"
                                     "chrome-headless-shell"))
    chrome = Path("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
    for browser in [*reversed(shells), chrome]:
        if browser.is_file():
            return browser
    raise SpecError("Making the PDF needs Google Chrome or Playwright's Chromium.")


def document(template: Path, title: str, attributes: str, body: str) -> str:
    faces = []
    for family, weight, style, name in FACES:
        font = template / "fonts" / name
        if not font.is_file():
            raise SpecError(f"Font missing: {font}. See {template / 'README.md'}.")
        data = base64.b64encode(font.read_bytes()).decode()
        faces.append(f'@font-face{{font-family:"{family}";font-weight:{weight};'
                     f"font-style:{style};src:url(data:font/otf;base64,{data})}}")
    return (f'<!doctype html><html lang="en"><head><meta charset="utf-8"><title>{html.escape(title)}</title>'
            f"<style>{''.join(faces)}{(template / 'spec.css').read_text()}</style></head>"
            f"<body {attributes}>{body}<script>{(template / 'spec.js').read_text()}</script></body></html>")


def render(page: str, output: Path, *flags: str) -> str:
    """Lets the browser write one PDF or PNG. Returns what the page says about its layout."""
    with tempfile.TemporaryDirectory() as folder:
        file = Path(folder) / "page.html"
        file.write_text(page, encoding="utf-8")
        made = Path(folder) / output.name
        browser = [str(find_browser()), "--headless", "--disable-gpu", "--allow-file-access-from-files",
                   f"--user-data-dir={folder}/profile", "--virtual-time-budget=20000"]
        # The page reports its own layout problems, so look at it before saving it.
        dom = subprocess.run([*browser, "--dump-dom", file.as_uri()], capture_output=True,
                             text=True, timeout=120).stdout
        result = re.search(r'<body[^>]* data-result="([^"]*)"', dom)
        if not result or not result.group(1).startswith("ok "):
            raise SpecError("The layout failed: "
                            + (html.unescape(result.group(1)) if result else "the page never finished."))
        kind = "print-to-pdf" if output.suffix == ".pdf" else "screenshot"
        subprocess.run([*browser, *flags, f"--{kind}={made}", file.as_uri()],
                       capture_output=True, timeout=120)
        if not made.is_file():
            raise SpecError(f"The browser did not write {output.name}.")
        output.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(made, output)
    return result.group(1)


def pdf_path(source: Path) -> Path:
    """docs/clothing-handcuffs/spec.md becomes docs/clothing-handcuffs/Clothing-and-Handcuffs-Spec.pdf."""
    title = read(source)[0]["title"][0].replace("&", "and")
    return source.parent / f"{'-'.join(re.findall(r'[A-Za-z0-9]+', title))}-Spec.pdf"


def build(source: Path, template: Path) -> tuple[Path, int]:
    """Writes the PDF and the card for the README. Returns the PDF and its number of pages."""
    settings, lines = read(source)
    folder = source.parent
    title = settings["title"][0]
    footer = html.escape(settings.get("footer", [title])[0])
    output = pdf_path(source)
    page = document(template, title, f'data-footer="{footer}"',
                    f'{cover_html(settings, folder)}<div id="source">{body_html(lines, folder)}</div>')
    result = render(page, output, "--no-pdf-header-footer", "--generate-pdf-document-outline")
    picture(template, folder / "card.png", title, panels_html(settings, folder), "card", 816, 459)
    return output, int(result.split()[1])


def picture(template: Path, output: Path, title: str, panels: str, kind: str,
            width: int, height: int) -> None:
    """A PNG with one title: a card or banner over pictures, or a plain heading strip."""
    fade = '<div class="fade"></div>' if panels else ""
    page = document(template, title, f'class="{kind}"',
                    f'{panels}{fade}<h1 class="art-title" data-title="{html.escape(title)}"></h1>')
    render(page, output, "--hide-scrollbars", "--force-device-scale-factor=2",
           f"--window-size={width},{height}")


def art(listing: Path, template: Path) -> list[Path]:
    """Draws the README pictures named in docs/art/titles.md."""
    settings, lines = read(listing)
    made = [listing.parent / "banner.png"]
    picture(template, made[0], settings["title"][0], panels_html(settings, listing.parent),
            "banner", 1280, 440)
    for line in lines:
        if line.startswith("- "):
            name, title = (part.strip() for part in line[2:].split("|"))
            made.append(listing.parent / f"{name}.png")
            picture(template, made[-1], title, "", "strip", 1280, 104)
    return made
