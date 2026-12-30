"""Prepare the complete offline font stack from licensed sources. No runtime download.

Run from the Godot project root. Pass --fetch *at build time* to obtain the two
upstream Google Fonts files and the Noto SC fallback when needed. Paths may be
overridden on the command line. Existing generated font files are reusable.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
from pathlib import Path
from urllib.request import urlopen
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

ROOT = Path(__file__).resolve().parents[2]
GOOGLE = "https://raw.githubusercontent.com/google/fonts/main/ofl/"
SOURCE = {
    "NotoSansKR-VF.ttf": ("notosanskr/NotoSansKR%5Bwght%5D.ttf", "194018e6b2b293a7964f037b25c0249ce1418bc9ab3c971060a03aa57861e252"),
    "Manrope-VF.ttf": ("manrope/Manrope%5Bwght%5D.ttf", "3ae11c49db0455a3cc33e37d380f20fdb8c7f8b41dc07625c177e3d87a9d6ae6"),
    "Manrope-OFL.txt": ("manrope/OFL.txt", "58172e0c0fac2cda8a37b348164bb55e44b0e69051e557e92b1d3f6910141f7b"),
    "NotoSansSC-VF.ttf": ("notosanssc/NotoSansSC%5Bwght%5D.ttf", None),
    "NotoSansJP-VF.ttf": ("notosansjp/NotoSansJP%5Bwght%5D.ttf", None),
    "OFL.txt": ("notosanskr/OFL.txt", None),
}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def fetch(key, local, allow):
    url, expected = SOURCE[key]
    if not local.is_file():
        if not allow:
            raise FileNotFoundError(f"Provide {local} or opt in to --fetch")
        with urlopen(GOOGLE + url, timeout=90) as request:
            content = request.read()
        if expected and hashlib.sha256(content).hexdigest() != expected:
            raise ValueError(f"Upstream changed, review before updating {key}")
        local.write_bytes(content)
    if expected and digest(local) != expected:
        raise ValueError(f"Unexpected checksum in {local}")
    return local


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=ROOT / ".work" / "ui_fonts")
    parser.add_argument("--jp", type=Path, default=ROOT / "../../Hanasakigawa/assets/fonts/NotoSansJP-580.ttf")
    parser.add_argument("--sc", type=Path, default=Path("C:/Windows/Fonts/NotoSansSC-Medium.ttf"))
    parser.add_argument("--fetch", action="store_true")
    opts = parser.parse_args()
    opts.cache.mkdir(parents=True, exist_ok=True)
    out = ROOT / "assets/fonts"
    out.mkdir(parents=True, exist_ok=True)

    def raw(key):
        return fetch(key, opts.cache / key, opts.fetch)

    manifest = {"license": "SIL Open Font License 1.1", "fonts": []}
    for family, local, weight in [
        ("NotoSansSC", opts.sc, 500), ("NotoSansJP", opts.jp, 580),
        ("NotoSansKR", None, 500), ("Manrope", None, 600), ("Manrope", None, 800),
    ]:
        if local and local.is_file():
            font_in, origin = local, ("Hanasakigawa/assets/fonts/" if "JP" in family else "Windows/Fonts/") + local.name
        else:
            key = family + "-VF.ttf"
            font_in, origin = raw(key), GOOGLE + SOURCE[key][0]
        dest = out / f"{family}-{weight}.ttf"
        font = TTFont(font_in, recalcTimestamp=False)
        if "Open Font License" not in font["name"].getDebugName(13):
            raise ValueError(f"Unknown license in {font_in}")
        if "fvar" in font:
            # Unnamed design coordinates such as JP 580 have no matching
            # STAT label. Keep the family names for those instances.
            named = any(i.coordinates.get("wght") == weight for i in font["fvar"].instances)
            instantiateVariableFont(font, {"wght": weight}, inplace=True, updateFontNames=named)
            font.save(dest)
        else:
            shutil.copyfile(font_in, dest)
        manifest["fonts"].append({
            "name": dest.name, "weight": weight, "source": origin,
            "input_sha256": digest(font_in), "sha256": digest(dest),
            "glyphs": len(font.getBestCmap()), "copyright": font["name"].getDebugName(0),
        })
        print(dest.name, dest.stat().st_size, flush=True)
    noto = opts.jp.with_name("OFL.txt")
    shutil.copyfile(noto if noto.is_file() else raw("OFL.txt"), out / "OFL.txt")
    shutil.copyfile(raw("Manrope-OFL.txt"), out / "OFL-Manrope.txt")
    (out / "font_manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )


if __name__ == "__main__":
    main()
