"""Tester för rättsfallssamlingen (tools/rattsfall.py)."""

import json

import pytest

import rattsfall as R

LAGAR = R.lagankare(R.LAWS)


def lagrum(referens, sfs=None):
    return {"referens": referens, "sfsNummer": sfs}


def test_kapitel_och_paragraf():
    assert R.ankare_för(lagrum("3 kap. 1 § brottsbalken"), LAGAR) == [("sfs-1962-700", "k3-p1")]
    assert R.ankare_för(lagrum("29 kap. 2 a § brottsbalken (1962:700)", "1962:700"), LAGAR) == [("sfs-1962-700", "k29-p2a")]


def test_flera_paragrafer_i_samma_lagrum():
    assert R.ankare_för(lagrum("29 kap. 1 och 3 §§ brottsbalken"), LAGAR) == [
        ("sfs-1962-700", "k29-p1"), ("sfs-1962-700", "k29-p3")]


def test_lag_utan_kapitel():
    assert R.ankare_för(lagrum("1 § narkotikastrafflagen (1968:64)", "1968:64"), LAGAR) == [("sfs-1968-64", "lagtext-p1")]


def test_upphävd_lag_med_samma_namn_kopplas_inte():
    # Den gamla vapenlagen har annan numrering än vapenlagen (2026:408).
    assert R.ankare_för(lagrum("9 kap. 1 § vapenlagen (1996:67)"), LAGAR) == []
    assert R.ankare_för(lagrum("25 kap. 30 § aktiebolagslagen (2005:551)", "2005:551"), LAGAR) == []


def test_europakonventionen():
    assert R.ankare_för(lagrum("Artikel 6 i Europakonventionen"), LAGAR) == [("sfs-1994-1219", "art6")]


def test_urval_kräver_nja_referat_från_2011_och_straffrätt():
    bas = {"publiceringsform": "REFERAT", "avgorandedatum": "2020-05-01",
           "referatNummerLista": ["NJA 2020:12", "NJA 2020 s. 345"], "malNummerLista": ["B 1-20"]}
    assert R.urval([bas]) == [bas]
    assert R.urval([dict(bas, avgorandedatum="2010-12-31")]) == []
    assert R.urval([dict(bas, publiceringsform="DOM_ELLER_BESLUT")]) == []
    assert R.urval([dict(bas, malNummerLista=["T 1-20"])]) == []
    tvist_med_rb = dict(bas, malNummerLista=["Ö 1-20"], lagrumLista=[lagrum("23 kap. 1 § rättegångsbalken")])
    assert R.urval([tvist_med_rb]) == [tvist_med_rb]
    assert R.urval([dict(tvist_med_rb, lagrumLista=[lagrum("13 kap. 1 § rättegångsbalken")])]) == []
    assert R.fall_id(bas) == "nja-2020-s345"


def test_städa_tar_bort_skript_och_attribut():
    html = '<h1>Högsta domstolen</h1><p style="margin-left:40px;" onclick="x()">A</p><script>alert(1)</script><a href="x">B</a>'
    assert R.städa(html) == '<h3>Högsta domstolen</h3><p class="indrag">A</p>B'


def test_instansrubrik_i_vanligt_stycke():
    assert R.städa("<p>Örebro tingsrätt</p><p>Domskäl</p><p>Åklagaren väckte åtal vid Örebro tingsrätt.</p>") == \
        "<h3>Örebro tingsrätt</h3><h4>Domskäl</h4><p>Åklagaren väckte åtal vid Örebro tingsrätt.</p>"


@pytest.mark.skipif(not R.RAW.exists(), reason="data/raw/rattsfall/nja.json saknas")
def test_byggda_filer():
    filer = R.bygg(json.loads(R.RAW.read_text(encoding="utf-8")), R.LAWS, "2026-12-18")
    index = json.loads(filer["rattsfall.json"])
    år = [p["id"] for p in index["lagar"]]
    assert år[0] > år[-1] and år[-1] == "nja-2011"
    fall = [k["id"] for p in index["lagar"] for k in p["kapitel"]]
    assert len(fall) == len(set(fall)) > 400
    # Varje fall har ett ankare i sin årgång, och NJA-länkar pekar bara på fall som finns.
    for p in index["lagar"]:
        html = filer[p["fil"]]
        for k in p["kapitel"]:
            assert f'id="{k["id"]}"' in html
        for länk in __import__("re").findall(r'href="lagbok://(nja-\d{4})#(nja-[^"]+)"', html):
            assert länk[1] in fall
    noter = json.loads(filer["rattsfall.js"].split("=", 1)[1].rstrip(";\n"))
    assert "k3-p1" in noter["sfs-1962-700"]
    for lag, perankare in noter.items():
        for ankare in perankare:
            assert ankare in LAGAR[lag], (lag, ankare)
