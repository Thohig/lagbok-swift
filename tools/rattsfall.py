#!/usr/bin/env python3
"""Rättsfallssamling: straffrättsliga avgöranden i NJA från 2011 och framåt.

Källa: Domstolsverkets söktjänst för rättspraxis (rattspraxis.etjanst.domstol.se), samma
JSON-API som söksidan använder. Domstolsavgöranden är fria enligt 1 kap. 9 § upphovsrättslagen.

    python tools/rattsfall.py            # använder data/raw/rattsfall/nja.json om den finns
    python tools/rattsfall.py --refresh  # hämtar om från Domstolsverket

Skriver till App/Resources/Laws/:
    nja-ÅÅÅÅ.html    ett dokument per NJA-år, ett avsnitt per avgörande
    rattsfall.json   poster för lagkolumnen, i samma form som index.json
    rattsfall.js     vilka avgöranden som hör till vilken paragraf, för noterna i lagtexten

Swift-sidan (Rattsfall.swift) gör samma sak vid "Uppdatera lagar"; test_swift_paritet.py
kontrollerar att resultaten är identiska.
"""

from __future__ import annotations

import argparse
import datetime as dt
import html
import json
import re
import sys
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RAW = ROOT / "data" / "raw" / "rattsfall" / "nja.json"
LAWS = ROOT / "App" / "Resources" / "Laws"

API = "https://rattspraxis.etjanst.domstol.se/api/v1"
FRÅN = "2011-01-01"
GRUPP = "Rättsfall · NJA"

# Lagar vars lagrum gör ett avgörande straffrättsligt (utöver B-mål och rättegångsbalkens
# brottmålskapitel).
STRAFFLAGAR = {
    "1962:700", "1964:163", "1968:64", "1951:649", "2000:1225", "1971:69", "2014:307",
    "2022:666", "2014:406", "1993:1617", "2026:408", "1964:167", "1991:2041", "1991:1137",
    "1991:1129", "2018:1251", "2025:1053", "2010:610", "1947:948", "1984:387", "2010:611",
    "1988:688", "2020:62", "1988:609", "1998:714", "1998:620", "1957:668", "2003:1156",
    "1988:254", "2007:612", "2018:1250", "1979:189",
}
# Rättegångsbalkens kapitel om forum, tvångsmedel, förundersökning, åtal och brottmål.
RB_BROTTMÅL = set(range(19, 32)) | set(range(45, 52))

# Lagnamn i lagrum ("11 kap. 5 § brottsbalken") → dokument-id.
LAGNAMN = {
    "brottsbalken": "sfs-1962-700",
    "rättegångsbalken": "sfs-1942-740",
    "regeringsformen": "sfs-1974-152",
    "narkotikastrafflagen": "sfs-1968-64",
    "utlänningslagen": "sfs-2005-716",
    "polislagen": "sfs-1984-387",
    "skattebrottslagen": "sfs-1971-69",
    "terroristbrottslagen": "sfs-2022-666",
    "ordningslagen": "sfs-1993-1617",
    "fängelselagen": "sfs-2010-610",
    "häkteslagen": "sfs-2010-611",
    "rättshjälpslagen": "sfs-1996-1619",
    "vapenlagen": "sfs-2026-408",
    "offentlighets- och sekretesslagen": "sfs-2009-400",
    "skadeståndslagen": "sfs-1972-207",
    "delgivningslagen": "sfs-2010-1932",
    "bidragsbrottslagen": "sfs-2007-612",
    "körkortslagen": "sfs-1998-488",
    "bötesverkställighetslagen": "sfs-1979-189",
}

RE_NJA = re.compile(r"^NJA (\d{4}) s\. (\d+)$")
RE_NJA_I_TEXT = re.compile(r"NJA (\d{4}) s\. (\d+)")
RE_SFS = re.compile(r"\((\d{4}):(\d+)\)")
NUM = r"\d+(?: [a-z])?"
RE_KAP_PAR = re.compile(rf"({NUM}) kap\. ((?:{NUM})(?:(?:, | och ){NUM})*) §")
RE_KAP = re.compile(rf"({NUM}) kap\.")
RE_PAR = re.compile(rf"^((?:{NUM})(?:(?:, | och ){NUM})*) §")
EKMR = "sfs-1994-1219"
RE_EKMR = re.compile(r"europakonventionen|europeiska konventionen angående skydd för de mänskliga")
RE_ARTIKEL = re.compile(r"^artikel (\d+)", re.I)
RE_PROTOKOLL = re.compile(r"protokoll(?:et)? nr (\d+)", re.I)
RE_RB_KAP = re.compile(r"^\s*(\d+)\s*kap\..*rättegångsbalken")

TILLÅTNA = {"h1", "h2", "h3", "h4", "p", "i", "em", "b", "strong", "u", "br", "ul", "ol", "li",
            "table", "thead", "tbody", "tr", "td", "th", "blockquote", "sup", "sub"}
RUBRIKNIVÅ = {"h1": "h3", "h2": "h4", "h3": "h5", "h4": "h5"}
RE_SKRIPT = re.compile(r"<(script|style|iframe|object)\b[^>]*>.*?</\1\s*>", re.S | re.I)
RE_KOMMENTAR = re.compile(r"<!--.*?-->", re.S)
RE_TAGG = re.compile(r"<(/?)([a-zA-Z][a-zA-Z0-9]*)([^>]*)>")
RE_INDRAG = re.compile(r"margin-left\s*:\s*[1-9]")
# Äldre referat har instansrubrikerna som vanliga stycken: "<p>Örebro tingsrätt</p>".
RE_INSTANS = re.compile(
    r"<p>((?:[A-ZÅÄÖ][\w\- ]{0,40} )?(?:tingsrätt|hovrätt)|Hovrätten (?:för|över) [\w ]{1,40}|Högsta domstolen)</p>")
RE_DOMSKÄL = re.compile(r"<p>(Domskäl|Domslut|Skäl|Beslut|Bakgrund|Domskälen|Skälen för avgörandet)</p>")

TYPNAMN = {
    "PREJUDIKAT": "Prejudikat",
    "VAGLEDANDE_MEN_EJ_PREJUDICERANDE": "Vägledande",
    "PROVNINGSTILLSTAND": "Prövningstillstånd",
    "FORHANDSAVGORANDE": "Förhandsavgörande",
}


# ---------------------------------------------------------------------------
# Hämtning
# ---------------------------------------------------------------------------


def sök(sida: int) -> dict:
    body = {
        "antalPerSida": 100, "asc": False, "sidIndex": sida, "sortorder": "avgorandedatum",
        "filter": {"domstolKodLista": ["HDO"], "datumFran": "", "datumTill": ""},
    }
    req = urllib.request.Request(
        f"{API}/sok", data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json", "Accept": "application/json", "User-Agent": "Lagbok"},
    )
    with urllib.request.urlopen(req, timeout=120) as r:
        return json.load(r)


def hämta(från: str = FRÅN) -> list[dict]:
    """Högsta domstolens publiceringar, nyast först, tills avgörandedatum är före `från`.
    API:ets datumfilter verkar inte fungera, så det är sorteringen som avgör var vi slutar."""
    ut, sida = [], 0
    while True:
        lista = sök(sida).get("publiceringLista") or []
        ut += [p for p in lista if p.get("avgorandedatum", "") >= från]
        if not lista or lista[-1].get("avgorandedatum", "") < från:
            return ut
        sida += 1
        time.sleep(0.3)


# ---------------------------------------------------------------------------
# Urval
# ---------------------------------------------------------------------------


def nja_nummer(p: dict) -> tuple[int, int] | None:
    for r in p.get("referatNummerLista") or []:
        if m := RE_NJA.match(r.strip()):
            return int(m.group(1)), int(m.group(2))
    return None


def straffrättsligt(p: dict) -> bool:
    if any(m.strip().upper().startswith("B") for m in p.get("malNummerLista") or []):
        return True
    for l in p.get("lagrumLista") or []:
        if (l.get("sfsNummer") or "").strip() in STRAFFLAGAR:
            return True
        if (m := RE_RB_KAP.match(l.get("referens") or "")) and int(m.group(1)) in RB_BROTTMÅL:
            return True
    return False


def urval(publiceringar: list[dict], från: str = FRÅN) -> list[dict]:
    """Straffrättsliga NJA-referat från `från`. API:et kan ge samma publicering på två sidor
    i rad, så dubbletter (samma id) tas bort."""
    ut, sedda = [], set()
    for p in publiceringar:
        if p.get("id") in sedda:
            continue
        if (p.get("publiceringsform") == "REFERAT" and p.get("avgorandedatum", "") >= från
                and nja_nummer(p) and straffrättsligt(p)):
            sedda.add(p.get("id"))
            ut.append(p)
    return sorted(ut, key=nja_nummer)


def fall_id(p: dict) -> str:
    år, sida = nja_nummer(p)
    return f"nja-{år}-s{sida}"


# ---------------------------------------------------------------------------
# Lagrum → ankare i lagtexten
# ---------------------------------------------------------------------------


def num_id(n: str) -> str:
    return n.replace(" ", "")


def lag_för(lagrum: dict, lagar: dict[str, set[str]]) -> str | None:
    """Lagen ett lagrum avser. Ett angivet SFS-nummer som inte finns i appen ger None, så att
    t.ex. den upphävda vapenlagen (1996:67) inte hamnar på den nya vapenlagen."""
    ref = (lagrum.get("referens") or "").lower()
    sfs = (lagrum.get("sfsNummer") or "").strip()
    if not sfs and (m := RE_SFS.search(ref)):
        sfs = f"{m.group(1)}:{m.group(2)}"
    if sfs:
        kandidat = "sfs-" + sfs.replace(":", "-")
        return kandidat if kandidat in lagar else None
    if RE_EKMR.search(ref) and EKMR in lagar:
        return EKMR
    for namn, lag_id in LAGNAMN.items():
        if namn in ref and lag_id in lagar:
            return lag_id
    return None


def ankare_för(lagrum: dict, lagar: dict[str, set[str]]) -> list[tuple[str, str]]:
    """[(lag-id, ankare)] för ett lagrum; tomt om det inte går att placera."""
    lag_id = lag_för(lagrum, lagar)
    if not lag_id:
        return []
    ankare = lagar[lag_id]
    ref = (lagrum.get("referens") or "").strip()
    if lag_id == EKMR:
        if not (m := RE_ARTIKEL.match(ref)):
            return []
        prot = RE_PROTOKOLL.search(ref)
        mål = (f"p{prot.group(1)}-" if prot else "") + f"art{m.group(1)}"
        return [(lag_id, mål)] if mål in ankare else []
    if m := RE_KAP_PAR.search(ref):
        kid = f"k{num_id(m.group(1))}"
        nummer = re.split(r", | och ", m.group(2))
        träffar = [(lag_id, f"{kid}-p{num_id(n)}") for n in nummer if f"{kid}-p{num_id(n)}" in ankare]
        if träffar:
            return träffar
        return [(lag_id, kid)] if kid in ankare else []
    if m := RE_KAP.search(ref):
        kid = f"k{num_id(m.group(1))}"
        return [(lag_id, kid)] if kid in ankare else []
    if m := RE_PAR.match(ref):
        nummer = re.split(r", | och ", m.group(1))
        return [(lag_id, f"lagtext-p{num_id(n)}") for n in nummer if f"lagtext-p{num_id(n)}" in ankare]
    return []


RE_ID = re.compile(r'\sid="([^"]+)"')


def lagankare(katalog: Path) -> dict[str, set[str]]:
    """Alla id:n i varje lags HTML-fil, för att bara länka till ankare som finns."""
    index = json.loads((katalog / "index.json").read_text(encoding="utf-8"))
    return {l["id"]: set(RE_ID.findall((katalog / l["fil"]).read_text(encoding="utf-8")))
            for l in index["lagar"]}


# ---------------------------------------------------------------------------
# HTML
# ---------------------------------------------------------------------------


def e(text: str) -> str:
    return html.escape(text, quote=True)


def städa(innehåll: str) -> str:
    """Behåller enkel textformatering ur referatets HTML och tar bort allt annat."""
    t = RE_KOMMENTAR.sub("", RE_SKRIPT.sub("", innehåll))

    def tagg(m: re.Match) -> str:
        slut, namn, attr = m.group(1), m.group(2).lower(), m.group(3)
        if namn not in TILLÅTNA:
            return ""
        namn = RUBRIKNIVÅ.get(namn, namn)
        if not slut and namn == "p" and RE_INDRAG.search(attr):
            return '<p class="indrag">'
        return f"<{slut}{namn}>"

    t = RE_TAGG.sub(tagg, t).strip()
    t = RE_INSTANS.sub(r"<h3>\1</h3>", t)
    return RE_DOMSKÄL.sub(r"<h4>\1</h4>", t)


def länka_nja(t: str, finns: set[str]) -> str:
    def ersätt(m: re.Match) -> str:
        fid = f"nja-{m.group(1)}-s{m.group(2)}"
        if fid not in finns:
            return m.group(0)
        return f'<a class="extern" href="lagbok://nja-{m.group(1)}#{fid}">{m.group(0)}</a>'
    return RE_NJA_I_TEXT.sub(ersätt, t)


def utdrag(text: str, max_tecken: int = 90) -> str:
    text = " ".join(text.split())
    if len(text) <= max_tecken:
        return text
    kort = text[:max_tecken].rsplit(" ", 1)[0]
    return kort.rstrip(" ,;:–-") + "…"


def lagrum_html(p: dict, lagar: dict[str, set[str]]) -> str:
    delar = []
    for l in p.get("lagrumLista") or []:
        ref = " ".join((l.get("referens") or "").split())
        if not ref:
            continue
        mål = ankare_för(l, lagar)
        if mål:
            lag_id, ankare = mål[0]
            delar.append(f'<a class="extern" href="lagbok://{lag_id}#{ankare}">{e(ref)}</a>')
        else:
            delar.append(e(ref))
    return "; ".join(delar)


def fall_html(p: dict, lagar: dict[str, set[str]], finns: set[str]) -> str:
    år, sida = nja_nummer(p)
    fid = fall_id(p)
    meta = ["Högsta domstolen", p.get("avgorandedatum", "")]
    meta += [m.strip() for m in p.get("malNummerLista") or []]
    meta += [r.strip() for r in p.get("referatNummerLista") or [] if not RE_NJA.match(r.strip())]
    if typ := TYPNAMN.get(p.get("typ") or ""):
        meta.append(typ)
    rader = [f'<section class="rattsfall" id="{fid}" data-sida="{sida}">',
             '<header class="rf-huvud">',
             f"<h2>NJA {år} s. {sida}</h2>"]
    if namn := (p.get("benamning") or "").strip():
        rader.append(f'<p class="rf-namn">{e(namn)}</p>')
    rader.append(f'<p class="meta">{e(" · ".join(x for x in meta if x))}</p>')
    rader.append("</header>")
    if sf := " ".join((p.get("sammanfattning") or "").split()):
        rader.append(f'<p class="rf-sammanfattning">{länka_nja(e(sf), finns)}</p>')
    fakta = []
    if lr := lagrum_html(p, lagar):
        fakta.append(f"<dt>Lagrum</dt><dd>{lr}</dd>")
    if ord_ := [" ".join(o.split()) for o in p.get("nyckelordLista") or [] if o.strip()]:
        fakta.append(f"<dt>Sökord</dt><dd>{e(', '.join(ord_))}</dd>")
    hänv = [" ".join((h.get("fritext") or "").split()) for h in p.get("hanvisadePubliceringarLista") or []]
    if hänv := [h for h in hänv if h]:
        fakta.append(f"<dt>Rättsfall</dt><dd>{länka_nja(e('; '.join(hänv)), finns)}</dd>")
    if fakta:
        rader.append('<dl class="rf-fakta">' + "".join(fakta) + "</dl>")
    if inn := p.get("innehall"):
        rader.append(f'<div class="rf-referat">\n{länka_nja(städa(inn), finns)}\n</div>')
    rader.append("</section>")
    return "\n".join(rader)


def år_html(år: int, fall: list[dict], lagar: dict[str, set[str]], finns: set[str], genererad: str) -> str:
    huvud = f"""<!DOCTYPE html>
<html lang="sv">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>NJA {år}</title>
<link rel="stylesheet" href="lagbok.css">
<script src="lagbok.js" defer></script>
</head>
<body data-lag="nja-{år}" data-byggdatum="{genererad}">
<div class="lopande" aria-hidden="true">
<span class="lop-lag">Nytt juridiskt arkiv</span>
<span class="lop-ref"></span>
<span class="lop-sfs">NJA {år}</span>
</div>
<article class="lag rattsfallsamling">
<header class="lagheader">
<h1>Nytt juridiskt arkiv {år}</h1>
<p class="meta">Högsta domstolens straffrättsliga avgöranden · {len(fall)} referat</p>
<p class="meta gallande-datum">Hämtat {genererad}. Källa: Domstolsverkets rättspraxis.</p>
</header>
"""
    kropp = "\n".join(fall_html(p, lagar, finns) for p in fall)
    return huvud + kropp + "\n</article>\n</body>\n</html>\n"


# ---------------------------------------------------------------------------
# Index och noter
# ---------------------------------------------------------------------------


def söktext(p: dict) -> str:
    """Det som sökfältet i rättsfallslistan söker i: NJA-nummer, namn, målnummer,
    sökord, lagrum och sammanfattning."""
    år, sida = nja_nummer(p)
    delar = [f"NJA {år} s. {sida}", p.get("benamning") or ""]
    delar += p.get("malNummerLista") or []
    delar += p.get("nyckelordLista") or []
    delar += [l.get("referens") or "" for l in p.get("lagrumLista") or []]
    delar.append(p.get("sammanfattning") or "")
    return " ".join(" ".join(delar).split())


def år_post(år: int, fall: list[dict], lagar: dict[str, set[str]]) -> dict:
    kapitel = []
    for p in fall:
        _, sida = nja_nummer(p)
        namn = (p.get("benamning") or "").strip()
        rubrik = namn or utdrag(p.get("sammanfattning") or "")
        fallets_lagar = sorted({lag for l in p.get("lagrumLista") or [] if (lag := lag_för(l, lagar))})
        kapitel.append({
            "id": fall_id(p), "nummer": "", "visning": f"s. {sida}", "rubrik": rubrik,
            "avdelning": None, "etikett": None, "giltigFrån": None, "giltigTill": None,
            "rubriker": [], "paragrafer": [],
            "söktext": söktext(p), "lagar": fallets_lagar, "prejudikat": p.get("typ") == "PREJUDIKAT",
        })
    return {
        "id": f"nja-{år}", "titel": f"Nytt juridiskt arkiv {år}", "kortnamn": f"NJA {år}",
        "sfsNr": "", "undertitel": f"{len(fall)} avgöranden", "ändradTom": None,
        "fil": f"nja-{år}.html", "grupp": GRUPP, "kapitel": kapitel,
    }


def noter(fall: list[dict], lagar: dict[str, set[str]]) -> dict:
    """{lag-id: {ankare: [[referat, dokument-id, fall-id, namn], …]}}, nyast först."""
    ut: dict[str, dict[str, list]] = {}
    for p in sorted(fall, key=nja_nummer, reverse=True):
        år, sida = nja_nummer(p)
        post = [f"NJA {år} s. {sida}", f"nja-{år}", fall_id(p), (p.get("benamning") or "").strip()]
        for l in p.get("lagrumLista") or []:
            for lag_id, ankare in ankare_för(l, lagar):
                lista = ut.setdefault(lag_id, {}).setdefault(ankare, [])
                if post not in lista:
                    lista.append(post)
    return {k: dict(sorted(v.items())) for k, v in sorted(ut.items())}


def bygg(publiceringar: list[dict], katalog: Path, genererad: str) -> dict[str, str]:
    """Filnamn → innehåll för alla rättsfallsfiler."""
    lagar = lagankare(katalog)
    fall = urval(publiceringar)
    finns = {fall_id(p) for p in fall}
    per_år: dict[int, list[dict]] = {}
    for p in fall:
        per_år.setdefault(nja_nummer(p)[0], []).append(p)
    filer = {}
    poster = []
    for år in sorted(per_år, reverse=True):
        filer[f"nja-{år}.html"] = år_html(år, per_år[år], lagar, finns, genererad)
        poster.append(år_post(år, per_år[år], lagar))
    # senastPublicerad: appens uppdatering hämtar bara det som publicerats efter detta (med marginal).
    senast = max((p.get("publiceringstid") or "" for p in fall), default="")
    filer["rattsfall.json"] = json.dumps({"genererad": genererad, "senastPublicerad": senast, "lagar": poster},
                                         ensure_ascii=False, indent=1) + "\n"
    filer["rattsfall.js"] = ("window.LAGBOK_RATTSFALL = "
                             + json.dumps(noter(fall, lagar), ensure_ascii=False, separators=(",", ":"))
                             + ";\n")
    return filer


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--refresh", action="store_true", help="hämta om från Domstolsverket")
    ap.add_argument("--as-of", default=dt.date.today().isoformat(), help="byggdatum (ÅÅÅÅ-MM-DD)")
    ap.add_argument("--ut", type=Path, default=LAWS, help="katalog med lagfilerna")
    args = ap.parse_args()

    if args.refresh or not RAW.exists():
        print("Hämtar Högsta domstolens avgöranden från Domstolsverket…", file=sys.stderr)
        valda = urval(hämta())
        RAW.parent.mkdir(parents=True, exist_ok=True)
        RAW.write_text(json.dumps(valda, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    publiceringar = json.loads(RAW.read_text(encoding="utf-8"))

    for gammal in args.ut.glob("nja-*.html"):
        gammal.unlink()
    filer = bygg(publiceringar, args.ut, args.as_of)
    for namn, text in filer.items():
        (args.ut / namn).write_text(text, encoding="utf-8")
    antal = sum(len(p["kapitel"]) for p in json.loads(filer["rattsfall.json"])["lagar"])
    print(f"{antal} avgöranden i {len(filer) - 2} årgångar")


if __name__ == "__main__":
    main()
