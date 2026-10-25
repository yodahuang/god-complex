#!/usr/bin/env python3
# /// script
# requires-python = ">=3.11"
# dependencies = [
#   "pymupdf>=1.24",
#   "PyYAML>=6.0",
# ]
# ///
"""
Extract figures from a paper PDF and embed them into an Obsidian note.

Usage:
    uv run extract_figures.py <note.md>

Scans the note for self-contained extract markers of the form:
    %%extract fig=5 file="training-pipeline.png"%%

Resolves the PDF from the note's frontmatter `pdf:` field, renders each
named figure (trimmed to content bounds), saves it to imgs/, and removes
the marker from the note.
"""

import re
import shlex
import sys
from pathlib import Path

import fitz  # pymupdf
import yaml


# ── Constants ─────────────────────────────────────────────────────────────────

# Anything above this y-threshold is considered part of a running page header
# and excluded when searching for figure content. We compute it dynamically.
_HEADER_SCAN_LIMIT = 100.0  # only look for header blocks this high up
# Minimum image area (pt²) to count as a real figure vs. an inline icon
MIN_IMAGE_AREA = 5000.0
# Padding around content when trimming margins
CONTENT_PADDING = 6.0
# Extra space below caption bottom
CAPTION_PADDING = 6.0
# Render resolution
DPI = 200


# ── Marker parsing ────────────────────────────────────────────────────────────

def parse_markers(text: str) -> list[dict]:
    """
    Find all %%extract key=value ...%% markers in the note text.
    Returns list of dicts with at minimum 'fig' (int) and 'file' (str),
    plus '_raw' (the original marker line for replacement).
    """
    markers = []
    for line in text.splitlines():
        stripped = line.strip()
        if not (stripped.startswith("%%extract ") and stripped.endswith("%%")):
            continue
        inner = stripped[2:-2].strip()          # drop %%...%%
        tokens = shlex.split(inner)             # handles quoted values
        kv: dict = {"_raw": stripped}
        for token in tokens[1:]:               # skip "extract" keyword
            if "=" in token:
                k, v = token.split("=", 1)
                kv[k] = v
        if "fig" in kv and "file" in kv:
            kv["fig"] = int(kv["fig"])
            markers.append(kv)
        else:
            print(f"  ⚠ Skipping malformed marker: {stripped}")
    return markers


# ── Frontmatter & PDF resolution ─────────────────────────────────────────────

FRONTMATTER_RE = re.compile(r"^---\n(.*?)\n---", re.DOTALL)


def parse_frontmatter(note_path: Path) -> tuple[dict, str]:
    text = note_path.read_text()
    m = FRONTMATTER_RE.match(text)
    if not m:
        raise ValueError(f"No YAML frontmatter in {note_path}")
    return yaml.safe_load(m.group(1)), text


def resolve_pdf(fm: dict, note_path: Path) -> Path:
    raw = fm.get("pdf", "")
    if not raw:
        raise ValueError("No 'pdf:' key in frontmatter")
    raw = str(raw).strip().strip('"\'')
    raw = re.sub(r"^\[\[(.+)\]\]$", r"\1", raw)   # strip wikilink
    if Path(raw).is_absolute() and Path(raw).exists():
        return Path(raw)
    for parent in [note_path.parent, *note_path.parents]:
        hit = next(parent.rglob(raw), None)
        if hit:
            return hit
    raise FileNotFoundError(f"Could not locate '{raw}' relative to {note_path}")


# ── Figure location on the page ───────────────────────────────────────────────

def header_bottom(page: fitz.Page) -> float:
    """
    Return the y-coordinate where the running page header ends.

    A block qualifies as a header only if:
      - its top is within _HEADER_SCAN_LIMIT of the page top, AND
      - it spans at least 40% of the page width
        (running titles are wide; figure-content boxes are not)

    Falls back to 0 if no header block is found.
    """
    page_width = page.rect.width
    header_blocks = [
        b for b in page.get_text("blocks")
        if b[1] < _HEADER_SCAN_LIMIT
        and (b[2] - b[0]) > 0.4 * page_width
    ]
    return max((b[3] for b in header_blocks), default=0.0)


def find_caption(doc: fitz.Document, fig: int) -> tuple[int, fitz.Rect] | None:
    """
    Page index and label-line rect of the caption for figure `fig`.

    Only lines that *start* with "Figure N" / "Fig. N" qualify. Body text also
    says "see Figure 3 for…" and sometimes starts a line with "Figure 4 breaks
    down…", so candidates are ranked: a bold label and a following ':' '.' '|'
    are what real captions look like. Ties go to the earliest occurrence.
    """
    label = re.compile(rf"^(?:Figure|Fig\.)\s*{fig}(?!\d)\s*([:.|])?")
    best: tuple[int, int, fitz.Rect] | None = None   # (score, page, line rect)

    for idx, page in enumerate(doc):
        for block in page.get_text("dict")["blocks"]:
            for line in block.get("lines", []):
                spans = line["spans"]
                m = label.match("".join(s["text"] for s in spans).lstrip())
                if not m:
                    continue
                first = next(s for s in spans if s["text"].strip())
                bold = bool(first["flags"] & 16) or "bold" in first["font"].lower()
                score = 2 * bold + bool(m.group(1))
                if best is None or score > best[0]:
                    best = (score, idx, fitz.Rect(line["bbox"]))

    return None if best is None else (best[1], best[2])


def caption_rect(page: fitz.Page, label_hit: fitz.Rect) -> fitz.Rect:
    """Bounding rect of the full multi-line caption starting at `label_hit`."""
    blocks = sorted(page.get_text("blocks"), key=lambda b: b[1])
    cap_y0 = cap_y1 = label_hit.y0
    cap_x0 = label_hit.x0
    cap_x1 = page.rect.x1
    found = False

    for bx0, by0, bx1, by1, *_ in blocks:
        if not found:
            if by0 <= label_hit.y0 + 2 and by1 >= label_hit.y0:
                found = True
                cap_y0, cap_y1 = by0, by1
                cap_x0 = min(cap_x0, bx0)
                cap_x1 = max(cap_x1, bx1)
        else:
            if by0 - cap_y1 < 15 and abs(bx0 - cap_x0) < 30:
                cap_y1 = by1
            else:
                break

    return fitz.Rect(cap_x0, cap_y0, cap_x1, cap_y1 + CAPTION_PADDING)


def content_rects(page: fitz.Page) -> list[fitz.Rect]:
    """
    Everything on the page that can be part of a figure: horizontal text lines,
    significant images, and drawings.

    Rotated text is skipped (e.g. the vertical "arXiv:XXXX.XXXXXvN [cs.LG] date"
    watermark on arXiv first pages), as are drawings wider than 70% of the page,
    which are decorative (horizontal rules, background fills) rather than
    diagram elements.
    """
    rects: list[fitz.Rect] = []
    page_width = page.rect.width

    for block in page.get_text("dict")["blocks"]:
        for line in block.get("lines", []):
            dx, dy = line["dir"]
            if abs(dy) > 0.1 * abs(dx) + 1e-6:
                continue
            rects.append(fitz.Rect(line["bbox"]))

    for img in page.get_images(full=True):
        for r in page.get_image_rects(img[0]):
            if r.width * r.height >= MIN_IMAGE_AREA:
                rects.append(r)

    for d in page.get_drawings():
        r = d["rect"]
        if r.width < 0.7 * page_width:
            rects.append(r)

    return rects


def content_top(page: fitz.Page, y0: float, y1: float) -> float | None:
    """Top edge of the highest content that starts inside the band [y0, y1]."""
    tops = [r.y0 for r in content_rects(page) if y0 <= r.y0 < y1]
    return min(tops, default=None)


def figure_top(page: fitz.Page, cap: fitz.Rect) -> float:
    """
    Y-coordinate of the figure's top edge.
    Prefers the top of a raster image sitting above the caption. Otherwise
    (vector/mixed figures) finds where the body text above the caption ends,
    then tightens to the first content below it.
    """
    hdr = header_bottom(page)
    best = None
    for img in page.get_images(full=True):
        for r in page.get_image_rects(img[0]):
            if r.width * r.height < MIN_IMAGE_AREA:
                continue
            if r.y1 <= cap.y0 and r.y0 >= hdr:
                if best is None or r.y0 < best:
                    best = r.y0
    if best is not None:
        return best

    # Vector figure: grow upward from the caption through the connected cluster
    # of drawings. Body text has no drawings, so the cluster stops at the figure
    # top even when the figure has text labels far above the caption.
    top = drawing_cluster_top(page, cap, hdr)
    if top is not None:
        return max(hdr, top - CONTENT_PADDING)

    blocks_above = [
        b for b in page.get_text("blocks")
        if b[3] < cap.y0 - 5 and b[1] > hdr
    ]
    if blocks_above:
        first_y0 = min(b[1] for b in blocks_above)
        last_y1  = max(b[3] for b in blocks_above)
        if cap.y0 - last_y1 > 30:
            # Body text ends well above the caption; figure lives in that gap.
            return last_y1 + 4
        else:
            # All text above the caption is figure content (labels, annotations).
            # Start just above the first content block, but never above hdr.
            return max(hdr, first_y0 - CONTENT_PADDING)
    return hdr


def drawing_cluster_top(page: fitz.Page, cap: fitz.Rect, hdr: float, gap: float = 20.0) -> float | None:
    """
    Top of the drawings connected (vertically, within `gap`) to the caption and
    horizontally overlapping it. None if nothing is drawn just above the caption.
    """
    rects = [
        d["rect"] for d in page.get_drawings()
        if d["rect"].width < 0.7 * page.rect.width
        and d["rect"].y0 >= hdr and d["rect"].y1 <= cap.y0 + 2
        and d["rect"].x1 > cap.x0 and d["rect"].x0 < cap.x1
    ]
    top = cap.y0
    grew = True
    while grew:
        grew = False
        for r in rects:
            if r.y0 < top and r.y1 >= top - gap:
                top, grew = r.y0, True
    return None if top >= cap.y0 else top


def content_x_bounds(page: fitz.Page, y0: float, y1: float) -> tuple[float, float]:
    """Tightest horizontal extent of content within the vertical band [y0, y1]."""
    band = [r for r in content_rects(page) if r.y1 > y0 and r.y0 < y1]
    if not band:
        return page.rect.x0, page.rect.x1

    return (
        max(page.rect.x0, min(r.x0 for r in band) - CONTENT_PADDING),
        min(page.rect.x1, max(r.x1 for r in band) + CONTENT_PADDING),
    )


# ── Extraction ────────────────────────────────────────────────────────────────

def extract_figure(
    page: fitz.Page,
    label: fitz.Rect,
    y0_frac: float | None = None,
    y1_frac: float | None = None,
) -> fitz.Pixmap:
    """
    Render the figure region.

    If y0_frac / y1_frac are provided (normalized 0–1 fractions of page height,
    as written by the skill), use them directly — no heuristics needed.

    Otherwise fall back to heuristic caption + figure-top detection.
    """
    h = page.rect.height

    if y0_frac is not None and y1_frac is not None:
        # ── Coordinate path: hints define a search window ──────────────────
        # Both y0 and y1 are treated as loose bounds; content-aware snapping
        # tightens them to the actual figure top and caption bottom.
        top    = h * y0_frac
        bottom = h * y1_frac

        cap = caption_rect(page, label)
        if top < cap.y1 <= bottom + 30:
            # Snap y1 → actual caption bottom
            if cap.y1 < bottom:
                print(f"  ↕ y1 snapped {bottom / h:.3f} → {cap.y1 / h:.3f} (caption end)")
                bottom = cap.y1

            # Snap y0 → first content inside the hint window. This only trims
            # leading whitespace: it never widens past the hint, and never skips
            # content inside it (the hint is the caller's judgment of the figure).
            first = content_top(page, top, cap.y0)
            if first is not None and first - CONTENT_PADDING > top + 2:
                snapped = first - CONTENT_PADDING
                print(f"  ↕ y0 snapped {top / h:.3f} → {snapped / h:.3f} (first content)")
                top = snapped

        x0, x1 = content_x_bounds(page, top, bottom)
        region = fitz.Rect(x0, top, x1, bottom) & page.rect

    else:
        # ── Heuristic fallback ─────────────────────────────────────────────
        cap = caption_rect(page, label)
        top = figure_top(page, cap)
        fig_x0, fig_x1 = content_x_bounds(page, top, cap.y0)
        x0 = min(fig_x0, cap.x0)
        x1 = max(fig_x1, cap.x1)
        region = fitz.Rect(x0, top, x1, cap.y1) & page.rect

    return page.get_pixmap(matrix=fitz.Matrix(DPI / 72, DPI / 72), clip=region)


# ── Main ──────────────────────────────────────────────────────────────────────

def process_note(note_path: Path) -> None:
    note_path = note_path.resolve()
    fm, text = parse_frontmatter(note_path)
    pdf_path = resolve_pdf(fm, note_path)
    markers = parse_markers(text)

    if not markers:
        print("No %%extract%% markers found — nothing to do.")
        return

    imgs_dir = note_path.parent / "imgs"
    imgs_dir.mkdir(exist_ok=True)

    print(f"PDF:  {pdf_path}")
    print(f"Note: {note_path}")
    print(f"Imgs: {imgs_dir}")
    print(f"Found {len(markers)} marker(s)\n")

    doc = fitz.open(pdf_path)
    modified = text

    for m in markers:
        fig = m["fig"]
        filename = m["file"]
        raw = m["_raw"]

        print(f"▸ fig={fig}  →  {filename}")

        found = find_caption(doc, fig)
        if found is None:
            print(f"  ⚠ Figure {fig} not found in PDF — skipping\n")
            continue
        page_idx, label = found
        y0_frac = float(m["y0"]) if "y0" in m else None
        y1_frac = float(m["y1"]) if "y1" in m else None
        mode = "coords" if y0_frac is not None else "heuristic"
        print(f"  page {page_idx + 1}  [{mode}]")

        pixmap = extract_figure(doc[page_idx], label, y0_frac, y1_frac)

        out_path = imgs_dir / filename
        pixmap.save(str(out_path))
        print(f"  saved {pixmap.width}×{pixmap.height}px → {out_path}\n")

        # Remove just the marker line; the ![[embed]] line stays
        modified = modified.replace(f"\n{raw}", "").replace(f"{raw}\n", "")

    doc.close()

    if modified != text:
        note_path.write_text(modified)
        print("✓ Note updated — markers removed.")
    else:
        print("Note unchanged.")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print(f"Usage: uv run {sys.argv[0]} <note.md>")
        sys.exit(1)
    process_note(Path(sys.argv[1]))
