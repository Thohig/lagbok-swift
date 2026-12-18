"""Tester för tolkningen av Brottsbalken (och en del syntetiska fall).

Kör: .venv/bin/pytest tools
Testerna läser den cachade råtexten i data/raw/ (kör tools/lagbok.py först).
"""

import re
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).parent))
import lagbok as L  # noqa: E402
import lagbok  # noqa: E402

IDAG = "2026-12-18"
BRB_RAW = L.RAW_DIR / "sfs-1962-700.text"


@pytest.fixture(scope="module")
def brb():
    if not BRB_RAW.exists():
        pytest.skip("data/raw/sfs-1962-700.text saknas – kör tools/lagbok.py först")
    return L.tolka("sfs-1962-700", BRB_RAW.read_text(encoding="utf-8-sig"), "Brottsbalken", IDAG)


@pytest.fixture(scope="module")
def brb_html(brb):
    return L.till_html(brb)


def kapitel(lag, kid):
    return next(k for k in lag.alla_kapitel() if k.id == kid)


def paragraf(lag, kid, nummer):
    k = kapitel(lag, kid)
    return next(e for e in k.innehåll if isinstance(e, L.Paragraf) and e.nummer == nummer)


def paragrafer(k):
    return [e for e in k.innehåll if isinstance(e, L.Paragraf)]


# --- Metadata -----------------------------------------------------------------


def test_metadata(brb):
    assert brb.titel == "Brottsbalk (1962:700)"
    assert brb.sfsNr == "1962:700"
    assert re.fullmatch(r"\d{4}:\d+", brb.metadata["ändradTom"])
    assert brb.metadata["utfärdad"] == "1962-12-21"


def test_avdelningar(brb):
    nummer = [a.nummer for a in brb.avdelningar]
    assert nummer[:3] == ["FÖRSTA AVDELNINGEN", "ANDRA AVDELNINGEN", "TREDJE AVDELNINGEN"]
    assert brb.avdelningar[0].rubrik == "Allmänna bestämmelser"
    assert kapitel(brb, "k3") in brb.avdelningar[1].kapitel


# --- Specifika paragrafer -----------------------------------------------------


def test_mord_3_kap_1(brb):
    k = kapitel(brb, "k3")
    assert k.rubrik == "Om brott mot liv och hälsa"
    p = paragraf(brb, "k3", "1")
    assert p.id == "k3-p1"
    assert len(p.lydelser) == 1
    lyd = p.lydelser[0]
    assert lyd.gällande
    assert lyd.stycken[0].startswith("Den som berövar annan livet, döms för mord")
    assert lyd.stycken[-1].endswith("annars varit särskilt hänsynslös.")
    assert lyd.ändradGenom == "2019:805"
    assert "Lag (" not in " ".join(lyd.stycken)


def test_26_kap_2a(brb):
    p = paragraf(brb, "k26", "2 a")
    assert p.id == "k26-p2a"
    assert len(p.lydelser) == 2
    nu, ny = p.lydelser
    assert nu.gällande and nu.giltigTill == L.REGERINGEN and nu.giltigFrån is None
    assert "29 kap. 2 a §" in nu.stycken[0]
    assert nu.ändradGenom == "2026:1318"
    assert not ny.gällande and ny.giltigFrån == L.REGERINGEN
    assert "28 kap. 9 §" in ny.stycken[0]
    assert ny.ändradGenom == "2026:1654"


def test_29_kap_2a(brb):
    p = paragraf(brb, "k29", "2 a")
    assert p.id == "k29-p2a"
    assert len(p.lydelser) == 1
    lyd = p.lydelser[0]
    assert lyd.stycken[0].startswith("Som synnerligen försvårande omständigheter")
    # Numrerad lista hålls ihop i paragrafen
    assert any(s.startswith("1. en brottslighet som utövats i organiserad form") for s in lyd.stycken)
    # Paragrafen efter 2 a § ska vara 3 §, inte något från löptexten
    nummer = [x.nummer for x in paragrafer(kapitel(brb, "k29"))]
    assert nummer[nummer.index("2 a") + 1] == "3"


def test_26_kap_6_har_flera_lydelser(brb):
    """Användaren förväntade sig tre lydelser; källan (t.o.m. SFS 2026:1976) har fyra."""
    p = paragraf(brb, "k26", "6")
    lyd = p.lydelser
    assert len(lyd) >= 3
    assert [l.ändradGenom for l in lyd] == ["2025:1414", "2025:1415", "2025:1416", "2026:1654"]
    # Gällande: bara upphör-markering
    assert lyd[0].gällande and lyd[0].giltigFrån is None and lyd[0].giltigTill == L.REGERINGEN
    # Mellanversioner har båda markeringarna
    for l in lyd[1:3]:
        assert l.giltigFrån == L.REGERINGEN and l.giltigTill == L.REGERINGEN
        assert not l.gällande
    # Sista: bara träder i kraft
    assert lyd[3].giltigFrån == L.REGERINGEN and lyd[3].giltigTill is None
    assert sum(l.gällande for l in lyd) == 1


def test_paragrafnummer_fore_radbryt(brb):
    """'4 c /Träder i kraft …/\\n§ …' ska bli 26 kap. 4 c §."""
    p = paragraf(brb, "k26", "4 c")
    assert p.lydelser[0].giltigFrån == L.REGERINGEN
    assert p.lydelser[0].stycken[0].startswith("Ett villkorligt fängelsestraff är helt verkställt")
    assert paragraf(brb, "k26", "4 d")


def test_datum_i_markering(brb):
    p = paragraf(brb, "k1", "6")
    assert [(l.giltigFrån, l.giltigTill) for l in p.lydelser] == [(None, "2031-09-10"), ("2031-09-10", None)]
    assert [l.gällande for l in p.lydelser] == [True, False]


def test_upphavda_paragrafer(brb):
    p = paragraf(brb, "k1", "7")
    assert p.upphävd and p.upphävdGenom == "1988:942" and not p.lydelser
    p = paragraf(brb, "k21", "17")  # "har upphört att gälla enligt lag (1975:667)"
    assert p.upphävd and p.upphävdGenom == "1975:667"


# --- Kapitel som byts ut --------------------------------------------------------


def test_dubbla_27_och_28_kap(brb):
    k27 = [k for k in brb.alla_kapitel() if k.nummer == "27"]
    k28 = [k for k in brb.alla_kapitel() if k.nummer == "28"]
    assert [k.id for k in k27] == ["k27", "k27-ny"]
    assert [k.id for k in k28] == ["k28", "k28-ny"]

    gamla27, nya27 = k27
    assert gamla27.rubrik == "Om villkorlig dom"
    assert gamla27.gällande and gamla27.giltigTill == L.REGERINGEN and gamla27.ändradGenom == "2026:1654"
    assert nya27.rubrik == "Om tilläggssanktioner till villkorligt fängelse"
    assert not nya27.gällande and nya27.giltigFrån == L.REGERINGEN

    gamla28, nya28 = k28
    assert gamla28.rubrik == "Om skyddstillsyn" and gamla28.giltigTill == L.REGERINGEN
    assert nya28.rubrik == "Om bestämmande av straff" and nya28.giltigFrån == L.REGERINGEN
    # Paragrafernas ankare skiljer sig mellan versionerna
    assert paragraf(brb, "k28-ny", "1").id == "k28-ny-p1"
    assert paragraf(brb, "k28", "1").lydelser[0].stycken[0].startswith("Rätten får döma till skyddstillsyn")


def test_kapitelrubrik_byts(brb):
    k31 = kapitel(brb, "k31")
    assert k31.rubrik == "Om överlämnande till särskild vård i vissa fall"
    assert [(r.giltigFrån, r.giltigTill) for r in k31.rubrikLydelser] == [
        (None, L.REGERINGEN),
        (L.REGERINGEN, None),
    ]
    assert k31.rubrikLydelser[1].text == "Om påföljder för lagöverträdare med en allvarlig psykisk störning"


def test_kapitelordning(brb):
    nummer = [L.num_nyckel(k.nummer) for k in brb.alla_kapitel()]
    assert nummer == sorted(nummer)
    assert len({k.id for k in brb.alla_kapitel()}) == len(nummer)
    assert [k.nummer for k in brb.alla_kapitel()][0] == "1" and nummer[-1] == (38, "")


# --- Falska paragrafer och kapitel ---------------------------------------------


def test_inga_falska_paragrafer(brb):
    for k in brb.alla_kapitel():
        ps = paragrafer(k)
        nycklar = [L.num_nyckel(p.nummer) for p in ps]
        # strikt stigande: inga dubbletter eller hopp bakåt
        assert nycklar == sorted(set(nycklar)), k.id
        assert ps and ps[0].nummer == "1", k.id
        for p in ps:
            for lyd in p.lydelser:
                assert lyd.stycken, p.id
                for s in lyd.stycken:
                    # En missad paragrafstart skulle hamna som ett stycke
                    assert not re.match(r"^\d+(?: [a-z])? § [A-ZÅÄÖ]", s), (p.id, s[:60])


def test_hanvisning_mitt_i_mening_blir_inte_paragraf(brb):
    # 23 kap. står ensamt på en rad i 9 kap. 11 § ("… ansvar enligt\n23 kap.")
    assert [k.id for k in brb.alla_kapitel()].count("k23") == 1
    # "… i de fall som avses i 10 och 11 §§, …" i 34 kap. 9 § – 10 § ska börja med rätt text
    p10 = paragraf(brb, "k34", "10")
    assert p10.lydelser[0].stycken[0].startswith("Rätten får undanröja en tidigare utdömd")


def test_synthetic_hanvisning_i_lopande_text():
    text = (
        "Testlag (2000:1)\n\nSFS nr:     2000:1\nKälla: Test\n\n\n"
        "1 kap. Om test\n\n"
        "1 § Första paragrafen hänvisar till\n"
        "29 kap. 2 a § och fortsätter.\n\n"
        "2 a § står i annan lag, se även\n\n"
        "2 § Andra paragrafen. Lag (2001:2).\n"
    )
    lag = L.tolka("sfs-2000-1", text, idag=IDAG)
    k = next(lag.alla_kapitel())
    assert [p.nummer for p in paragrafer(k)] == ["1", "2"]
    assert paragrafer(k)[0].lydelser[0].stycken[1] == "2 a § står i annan lag, se även"
    assert paragrafer(k)[1].lydelser[0].ändradGenom == "2001:2"


# --- Övergångsbestämmelser ------------------------------------------------------


def test_overgangsbestammelser(brb):
    ö = brb.övergångsbestämmelser
    assert ö[0].sfs == "1975:667"
    assert ö[0].stycken[0] == "Denna lag träder i kraft den 1 januari 1976."
    assert len(ö) > 20
    sfs = [x.sfs for x in ö]
    assert "2026:1654" in sfs
    # Övergångstexten får inte ha läckt in i 38 kap.
    sista = paragrafer(kapitel(brb, "k38"))[-1]
    assert "Denna lag träder i kraft" not in " ".join(sista.lydelser[-1].stycken)


# --- HTML -----------------------------------------------------------------------


def test_html_ankare(brb_html):
    for a in ["k3", "k3-p1", "k26-p2a", "k29-p2a", "k27", "k27-ny", "k28-ny-p1"]:
        assert f'id="{a}"' in brb_html
    assert len(re.findall(r'id="k26-p6"', brb_html)) == 1


def test_html_interna_lankar(brb_html):
    assert '<a href="#k29-p2a">29 kap. 2 a §</a>' in brb_html.replace("\u00a0", " ")
    # Alla interna länkar pekar på ankare som finns
    ids = set(re.findall(r'id="([^"]+)"', brb_html))
    for mål in re.findall(r'href="#([^"]+)"', brb_html):
        assert mål in ids, mål


def test_html_externa_lankar(brb_html):
    brb_html = brb_html.replace("\u00a0", " ")
    assert '<a class="extern" href="lagbok://sfs-1942-740#k58-p3">58 kap. 3 §</a> rättegångsbalken' in brb_html
    assert 'href="lagbok://sfs-2025-1053">lagen (2025:1053)</a>' in brb_html


def test_html_lydelser(brb_html):
    i = brb_html.index('id="k26-p6"')
    avsnitt = brb_html[i : brb_html.index('id="k26-p6a"')]
    assert avsnitt.count('<div class="lydelse gallande"') == 1
    assert avsnitt.count('<details class="lydelse kommande"') == 3
    # Giltighetstiderna följer med så att lagbok.js kan välja lydelse efter datum
    assert '<div class="lydelse gallande" data-i="0" data-till="regeringen bestämmer"' in avsnitt
    assert '<details class="lydelse kommande" data-i="3" data-fran="regeringen bestämmer">' in avsnitt
    assert "<summary>Träder i kraft: den dag regeringen bestämmer · Upphör att gälla: den dag regeringen bestämmer (2025:1415)</summary>" in avsnitt
    assert "<summary>Träder i kraft: den dag regeringen bestämmer (2026:1654)</summary>" in avsnitt


def test_html_kommande_kapitel_ar_hopfallt(brb_html):
    i = brb_html.index('id="k27-ny"')
    avsnitt = brb_html[i : i + 600]
    assert "Kapitlet – Träder i kraft: den dag regeringen bestämmer" in avsnitt
    assert '<details class="kapitelinnehall">' in avsnitt
    i = brb_html.index('id="k27"')
    assert "Kapitlet – Upphör att gälla: den dag regeringen bestämmer (2026:1654)" in brb_html[i : i + 400]


def test_index_post(brb):
    post = L.index_post(brb)
    assert post["fil"] == "sfs-1962-700.html"
    status = {k["id"]: k["status"] for k in post["kapitel"]}
    assert status["k3"] == "gällande"
    assert status["k27"] == "upphör"
    assert status["k27-ny"] == "kommande"


# --- Hjälpfunktioner ------------------------------------------------------------


def test_foga_rader_avstavning():
    assert L.foga_rader(["den till-", "talades"]) == "den tilltalades"
    assert L.foga_rader(["skade-", "och ersättning"]) == "skade- och ersättning"


@pytest.mark.parametrize(
    "från,till,väntat",
    [
        (None, None, True),
        (None, L.REGERINGEN, True),
        (L.REGERINGEN, None, False),
        ("2026-01-01", None, True),
        ("2027-01-01", None, False),
        (None, "2026-12-18", False),
        (None, "2026-12-19", True),
    ],
)
def test_ar_gallande(från, till, väntat):
    assert L.är_gällande(från, till, IDAG) is väntat


# --- Marginalnoter ----------------------------------------------------------------


@pytest.mark.parametrize(
    "kid,nummer,väntat",
    [
        ("k3", "1", ["Mord"]),
        ("k3", "2", ["Dråp"]),
        ("k3", "7", ["Vållande till annans död"]),
        ("k4", "1 a", ["Människohandel"]),
        ("k8", "4", ["Grov stöld"]),
        ("k16", "13", ["Djurplågeri", "Grovt djurplågeri"]),
    ],
)
def test_brottsbeteckningar(brb, kid, nummer, väntat):
    assert paragraf(brb, kid, nummer).brottsbeteckningar == väntat


def test_brottsbeteckningar_utan_svansar(brb):
    alla = [n for k in brb.alla_kapitel() for p in paragrafer(k) for n in p.brottsbeteckningar]
    assert len(alla) > 150
    for n in alla:
        assert not re.search(r" till (påföljd|straff|samma|böter|fängelse)\b", n), n
        assert " som " not in n and not n.startswith(("Försök", "Brottet")), n


def test_html_bokdesign(brb_html):
    i = brb_html.index('id="k3-p1"')
    avsnitt = brb_html[i : brb_html.index('id="k3-p2"')]
    assert 'data-kap="3" data-p="1"' in avsnitt
    assert '<aside class="marg"><span>Mord</span></aside>' in avsnitt
    # Ändringshänvisningen står sist i sista stycket
    assert 'livstids fängelse ska det särskilt beaktas' in avsnitt
    assert '<span class="andrad">Lag (2019:805).</span></p>' in avsnitt
    assert 'data-kap="27 (ny)"' in brb_html
    assert '<span class="lop-lag">Brottsbalken</span>' in brb_html


def test_hårda_mellanslag():
    assert L.hårda_mellanslag("enligt 17 § och 29 kap. 2 a §") == "enligt 17\u00a0§ och 29\u00a0kap. 2\u00a0a\u00a0§"
    # Attribut i taggar lämnas orörda
    assert L.hårda_mellanslag('<a title="3 §">x</a>') == '<a title="3 §">x</a>'


# --- Fler lagar ---------------------------------------------------------------

def _lag(dok_id, idag="2026-12-18"):
    text, _ = lagbok.hämta(dok_id)
    return lagbok.tolka(dok_id, text, lagbok.LAGAR[dok_id], idag)


def _paragrafer(lag):
    return [p for k in lag.alla_kapitel() for p in k.innehåll if isinstance(p, lagbok.Paragraf)]


def test_lag_utan_kapitel():
    lag = _lag("sfs-1968-64")  # narkotikastrafflagen
    kapitel = list(lag.alla_kapitel())
    assert [k.id for k in kapitel] == ["lagtext"]
    ps = _paragrafer(lag)
    assert ps[0].id == "lagtext-p1" and ps[0].brottsbeteckningar[:1] == ["Narkotikabrott"]
    html = lagbok.till_html(lag)
    assert '<h2 class="kaprubrik">' not in html


def test_lag_utan_kapitel_paragrafer_i_index():
    poster = lagbok.index_post(_lag("sfs-1957-668"))["kapitel"]  # utlämningslagen
    assert poster[0]["visning"] == "1 §" and poster[0]["avdelning"] is None
    p2 = next(p for p in poster if p["visning"] == "2 §")
    assert p2["id"] == "lagtext-p2" and p2["avdelning"] == "Förutsättningar för utlämning"
    assert p2["rubrik"] == "En svensk medborgare får inte utlämnas enligt denna lag."
    assert "3 §" not in [p["visning"] for p in poster]  # upphävd
    lång = next(p for p in poster if p["visning"] == "4 §")["rubrik"]
    assert lång.endswith("…") and len(lång) <= 91
    # brottsbeteckningen används när paragrafen har en
    narkotika = lagbok.index_post(_lag("sfs-1968-64"))["kapitel"]
    assert narkotika[0]["rubrik"] == "Narkotikabrott"


def test_ensamt_kapitelnummer_med_rubrik_i_nasta_block():
    utl = {k.id: k.rubrik for k in _lag("sfs-2005-716").alla_kapitel()}
    assert utl["k21"] == "Tillfälligt skydd" and utl["k22"] == "Tribunalvittnen"
    assert {k.id: k.rubrik for k in _lag("sfs-2010-610").alla_kapitel()}["k12a"] == "Avbrott i verkställigheten"


def test_ateranvant_paragrafnummer():
    k1 = next(k for k in _lag("sfs-2005-716").alla_kapitel() if k.id == "k1")
    p3c = [p for p in k1.innehåll if isinstance(p, lagbok.Paragraf) and p.nummer == "3 c"]
    assert len(p3c) == 1 and not p3c[0].upphävd
    assert p3c[0].lydelser[0].stycken[0].startswith("I denna lag avses med")
    assert not any(isinstance(e, dict) for e in k1.innehåll)


def test_romerska_avdelningar():
    avd = [a for a in _lag("sfs-2009-400").avdelningar if a.nummer]
    assert [a.nummer for a in avd][:3] == ["Avdelning I", "Avdelning II", "Avdelning III"]
    assert avd[0].rubrik == "Inledande bestämmelser"


def test_omtryck_valjs_efter_datum():
    före = _lag("sfs-1974-152", "2027-03-31")
    efter = _lag("sfs-1974-152", "2027-04-01")
    assert före.omtryckDatum == "2027-04-01" and efter.omtryckDatum is None
    assert lagbok.index_post(före)["byggOm"] == "2027-04-01"
    assert "ersätts av ett omtryck" in lagbok.till_html(före)


def test_europakonventionen_artiklar():
    lag = _lag("sfs-1994-1219")
    artiklar = {el["id"]: el for el in lag.bilaga if el["typ"] == "artikel"}
    assert artiklar["art6"]["titel"] == "Rätt till en rättvis rättegång"
    assert artiklar["art1"]["titel"] == "Skyldighet att respektera de mänskliga rättigheterna"
    assert "p4-art2" in artiklar and "p7-art4" in artiklar
    # bara svenska texten
    assert not any("Convention" in el.get("text", "") for el in lag.bilaga)
    poster = [p["rubrik"] for p in lagbok.index_post(lag)["kapitel"]]
    assert "Avdelning I – Rättigheter och friheter" in poster


def test_forordning_som_andringshanvisning():
    lyd = [l for p in _paragrafer(_lag("sfs-1947-948")) for l in p.lydelser if l.ändradGenom]
    assert any(l.ändradForm == "Förordning" for l in lyd)
    assert '<span class="andrad">Förordning (' in lagbok.till_html(_lag("sfs-1947-948"))


@pytest.mark.parametrize("dok_id", list(lagbok.LAGAR))
def test_alla_lagar_utan_dubbla_ankare_eller_trasiga_lankar(dok_id):
    html_ = lagbok.till_html(_lag(dok_id))
    ids = re.findall(r'\bid="([^"]+)"', html_)
    assert len(ids) == len(set(ids))
    assert {h for h in re.findall(r'href="#([^"]+)"', html_)} <= set(ids)
    assert not any(isinstance(e, dict) for k in _lag(dok_id).alla_kapitel() for e in k.innehåll)


def test_upphavande_ur_metadata():
    meta = {"dokumentstatus": {"dokuppgift": {"uppgift": [
        {"kod": "upphnr", "text": "SFS 2014:406"},
        {"kod": "upphavd", "text": "2014-07-01 00:00:00"},
        {"kod": "andrattillochmed", "text": "t.o.m. SFS 2009:397"},
    ]}}}
    assert lagbok.upphävande(meta) == ("2014-07-01", "2014:406")
    assert lagbok.upphävande({"dokumentstatus": {"dokuppgift": {"uppgift": [{"kod": "artal", "text": "1962"}]}}}) == (None, None)
    assert lagbok.upphävande({}) == (None, None)
