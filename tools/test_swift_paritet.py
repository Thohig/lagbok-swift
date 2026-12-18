"""Swift-tolkaren i appen ska ge exakt samma HTML och index.json som lagbok.py.

Kräver en byggd app (xcodebuild … -derivedDataPath build/DerivedData), annars hoppas testet över.
"""

import json
import subprocess
from pathlib import Path

import pytest

import lagbok

APP = lagbok.ROOT / "build/DerivedData/Build/Products/Debug/Lagbok.app/Contents/MacOS/Lagbok"
DATUM = "2026-12-18"


@pytest.mark.skipif(not APP.exists(), reason="appen är inte byggd")
def test_swift_tolkaren_ger_samma_utdata(tmp_path):
    swift_ut = tmp_path / "swift"
    subprocess.run([str(APP), "--bygg-lagar", str(lagbok.RAW_DIR), str(swift_ut), DATUM],
                   check=True, capture_output=True, timeout=120)
    poster = []
    for dok_id, kortnamn in lagbok.LAGAR.items():
        text, meta = lagbok.hämta(dok_id)
        lag = lagbok.tolka(dok_id, text, kortnamn, DATUM)
        lag.upphävd, lag.upphävdGenom = lagbok.upphävande(meta)
        assert (swift_ut / f"{dok_id}.html").read_text(encoding="utf-8") == lagbok.till_html(lag), dok_id
        poster.append(lagbok.index_post(lag))
    swift_index = json.loads((swift_ut / "index.json").read_text(encoding="utf-8"))
    assert swift_index == {"genererad": DATUM, "lagar": poster}


@pytest.mark.skipif(not APP.exists(), reason="appen är inte byggd")
def test_swift_rattsfall_ger_samma_utdata(tmp_path):
    import rattsfall

    if not rattsfall.RAW.exists():
        pytest.skip("data/raw/rattsfall/nja.json saknas")
    swift_ut = tmp_path / "swift"
    subprocess.run([str(APP), "--bygg-rattsfall", str(rattsfall.RAW), str(rattsfall.LAWS), str(swift_ut), DATUM],
                   check=True, capture_output=True, timeout=300)
    filer = rattsfall.bygg(json.loads(rattsfall.RAW.read_text(encoding="utf-8")), rattsfall.LAWS, DATUM)
    for namn, text in filer.items():
        swift = (swift_ut / namn).read_text(encoding="utf-8")
        if namn == "rattsfall.json":
            assert json.loads(swift) == json.loads(text)
        elif namn == "rattsfall.js":
            assert json.loads(swift.split("=", 1)[1].rstrip(";\n")) == json.loads(text.split("=", 1)[1].rstrip(";\n"))
        else:
            assert swift == text, namn
    assert sorted(p.name for p in swift_ut.iterdir()) == sorted(filer)
