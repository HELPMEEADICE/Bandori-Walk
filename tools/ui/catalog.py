"""Generate reproducible gettext catalogs and audit key, placeholder and font coverage.

python tools/ui/catalog.py --build [--out reports/i18n.json]
Dependencies: pip install polib fonttools
"""
from __future__ import annotations

import argparse
import json
import re
import string
from collections import Counter
from pathlib import Path

import polib
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parents[2]
LANGS = ("zh_CN", "ja", "en", "ko")
PO_DIR = ROOT / "localization"


def load_source():
    rows = {}
    for n, line in enumerate(Path(__file__).with_name("messages.tsv").read_text(encoding="utf-8-sig").splitlines(), 1):
        if not line or line.startswith("#"):
            continue
        key, *messages = line.split("|")
        if len(messages) != len(LANGS) or not re.fullmatch("[A-Z][A-Z0-9_]*", key) or key in rows:
            raise ValueError(f"Check source line {n} ({key})")
        rows[key] = dict(zip(LANGS, messages))
    return rows


def placeholders(text):
    return Counter(key for _, key, _, _ in string.Formatter().parse(text) if key is not None)


def build(rows):
    PO_DIR.mkdir(parents=True, exist_ok=True)
    for language in LANGS:
        po = polib.POFile(wrapwidth=0)
        po.metadata = {
            "Project-Id-Version": "Bandori Walk 0.1.0", "Language": language,
            "MIME-Version": "1.0", "Content-Type": "text/plain; charset=UTF-8",
            "Content-Transfer-Encoding": "8bit",
            "Plural-Forms": "nplurals=2; plural=(n != 1);" if language == "en" else "nplurals=1; plural=0;",
        }
        for key, items in rows.items():
            po.append(polib.POEntry(msgid=key, msgstr=items[language]))
        (PO_DIR / f"{language}.po").write_text(str(po), encoding="utf-8", newline="\n")


def audit(rows, output=None, host_root=ROOT):
    fonts = {p.name: set(TTFont(p).getBestCmap()) for p in sorted((ROOT / "assets/fonts").glob("*.ttf"))}
    coverage = set().union(*fonts.values())
    expected = set(rows)
    errors = []
    stats = {}
    for lang in LANGS:
        po = polib.pofile(str(PO_DIR / f"{lang}.po"))
        if po.metadata.get("Language") != lang:
            errors.append(f"{lang} metadata mismatch")
        entries = {e.msgid for e in po}
        if len(entries) != len(po):
            errors.append(f"{lang} duplicates")
        for missing in sorted(expected ^ entries):
            errors.append(f"{lang} unmatched {missing}")
        chars = set()
        for entry in po:
            key, val = entry.msgid, entry.msgstr
            if key not in rows:
                continue
            if not val.strip() or key == val or val.strip() in expected:
                errors.append(f"{lang} missing translation for {key}")
            if val != rows[key][lang]:
                errors.append(f"{lang} stale {key}")
            if placeholders(val) != placeholders(rows[key]["zh_CN"]):
                errors.append(f"{lang} placeholder mismatch {key}")
            chars.update(ord(c) for c in val if not c.isspace())
        missing = chars.difference(coverage)
        if missing:
            errors.append(f"{lang} missing font glyphs {''.join(map(chr, sorted(missing)))}")
        stats[lang] = {"entries": len(entries), "unique_characters": len(chars), "missing_glyphs": len(missing)}
    extra = {ord(c) for c in "0123456789°./×−+–²…%（）「」。、"}
    for cp in sorted(extra.difference(coverage)):
        errors.append(f"Missing UI glyph {chr(cp)}")
    # Include strings passed to wrappers, expressions returning a key, dynamic
    # door actions, lift states and the actual per-school destination names.
    call_keys, literals, generated, place_keys = set(), set(), set(), set()
    prefixes = {key.partition("_")[0] for key in expected}
    files = {p.relative_to(host_root): p for p in (host_root / "scripts").rglob("*.gd")}
    files.update({p.relative_to(ROOT): p for p in (ROOT / "scripts/ui").rglob("*.gd")})
    for path, file in files.items():
        src = file.read_text(encoding="utf-8-sig")
        call_keys.update(re.findall(r'(?:tr|toast|prompt)\(\s*["\']([A-Z][A-Z0-9_]*[A-Z0-9])["\']', src))
        literals.update(key for key in re.findall(r'["\']([A-Z][A-Z0-9]*_[A-Z0-9_]*[A-Z0-9])["\']', src)
                        if key.partition("_")[0] in prefixes)
        if file.name == "lift_car.gd":
            states = re.search(r"enum\s+State\s*\{(.*?)\}", src, re.S)
            if states:
                generated.update("LIFT_" + name for name in re.findall(r"\b[A-Z][A-Z_]*\b", states[1]))
        if file.name == "interaction_manager.gd":
            names = re.search(r"const\s+NAMES\s*:=\s*\{(.*?)\}", src, re.S)
            if names:
                for name in re.findall(r'"([A-Z_]+)"', names[1]):
                    generated.update(("ACTION_OPEN_" + name, "ACTION_CLOSE_" + name))
        if file.name == "pages.gd":
            for group in re.findall(r'fold\("([a-z0-9_]+)"', src):
                generated.add("GROUP_" + group.upper())
            for batch in re.findall(r'data\(\[([^\]]+)\]\)', src):
                generated.update("STAT_" + key.upper() for key in re.findall(r'"([a-z0-9_]+)"',batch))
            for key in re.findall(r'(?:toggle|slider|choices|indexed|tiles|color_editor)\("([a-z0-9_]+)"', src):
                generated.add("SET_" + key.upper() if key != "debug_simulation" else "DEBUG_SIMULATION")
            for prefix,count in re.findall(r'indexed\("[a-z0-9_]+",\s+"([A-Z_]+)",\s+([0-9]+)\)', src):
                generated.update(prefix + str(i) for i in range(int(count)))
        if file.name == "deck.gd":
            tabs = re.search(r"const\s+TABS\s*:=\s*\[([^\]]*)\]",src)
            if tabs:
                generated.update("DEBUG_" + key.upper() for key in re.findall(r'"([a-z0-9_]+)"', tabs[1]))
    place_count = 0
    for src in sorted((host_root / "resources/schools").glob("*_places.json")):
        for item in json.loads(src.read_text(encoding="utf-8-sig")):
            place_count += 1
            place_keys.add(item["name"])
    referenced = call_keys | literals | generated | place_keys
    for missing in sorted(referenced - expected):
        errors.append(f"Untranslated key in code or data {missing}")
    result = {"source_keys": len(expected), "literal_call_keys": len(call_keys),
              "literal_messages":len(literals), "dynamic_keys_checked":len(generated),
              "school_points_checked":place_count, "distinct_code_and_data_keys":len(referenced),
              "languages": stats, "font_cmaps": {k: len(v) for k, v in fonts.items()}, "errors": errors}
    if output:
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return bool(errors)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", action="store_true")
    parser.add_argument("--out", type=Path)
    parser.add_argument("--host-root", type=Path, default=ROOT)
    options = parser.parse_args()
    rows = load_source()
    if options.build:
        build(rows)
    raise SystemExit(int(audit(rows, options.out, options.host_root.resolve())))
