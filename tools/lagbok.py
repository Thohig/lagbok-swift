#!/usr/bin/env python3
"""Hämtar svenska lagar från Riksdagens öppna data och bygger Lagboks resurser.

Användning:
    python3 tools/lagbok.py                    # alla lagar i LAGAR
    python3 tools/lagbok.py sfs-1962-700       # en lag
    python3 tools/lagbok.py --refresh          # hämta om rådata
    python3 tools/lagbok.py --as-of 2027-06-01 # avgör gällande lydelse för ett annat datum

Utdata:
    data/raw/{id}.text, data/raw/{id}.json   rådata (hämtas bara om den saknas)
    data/{id}.json                           hela strukturen
    App/Resources/Laws/{id}.html             HTML för appen
    App/Resources/Laws/index.json            lagar och kapitel för sidopanelen

Lagtexten är fri enligt 1 kap. 9 § upphovsrättslagen (1960:729).
"""

from __future__ import annotations

import argparse
import datetime as dt
import html
import json
import re
import sys
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path
from typing import Optional

ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = ROOT / "data" / "raw"
DATA_DIR = ROOT / "data"
OUT_DIR = ROOT / "App" / "Resources" / "Laws"

# Lagar som ingår i appen, grupperade och i den ordning de visas: (id, kortnamn, grupp).
LAGLISTA = [
    ("sfs-1962-700", "Brottsbalken", "Balkar och grundlag"),
    ("sfs-1942-740", "Rättegångsbalken", "Balkar och grundlag"),
    ("sfs-1974-152", "Regeringsformen", "Balkar och grundlag"),
    ("sfs-1968-64", "Narkotikastrafflagen", "Straffrätt"),
    ("sfs-1951-649", "Trafikbrottslagen", "Straffrätt"),
    ("sfs-1998-488", "Körkortslagen", "Straffrätt"),
    ("sfs-2026-408", "Vapenlagen", "Straffrätt"),
    ("sfs-2000-1225", "Smugglingslagen", "Straffrätt"),
    ("sfs-1971-69", "Skattebrottslagen", "Straffrätt"),
    ("sfs-2014-307", "Penningtvättslagen", "Straffrätt"),
    ("sfs-2022-666", "Terroristbrottslagen", "Straffrätt"),
    ("sfs-2014-406", "Lagen om internationella brott", "Straffrätt"),
    ("sfs-1993-1617", "Ordningslagen", "Straffrätt"),
    ("sfs-1988-254", "Knivlagen", "Straffrätt"),
    ("sfs-2007-612", "Bidragsbrottslagen", "Straffrätt"),
    ("sfs-1964-163", "Promulgationslagen till BrB", "Straffrätt"),
    ("sfs-1964-167", "LUL", "Unga och påföljder"),
    ("sfs-1991-2041", "Personutredningslagen", "Unga och påföljder"),
    ("sfs-1991-1137", "Lagen om rättspsykiatrisk undersökning", "Unga och påföljder"),
    ("sfs-1991-1129", "Lagen om rättspsykiatrisk vård", "Unga och påföljder"),
    ("sfs-2018-1251", "Strafftidslagen", "Unga och påföljder"),
    ("sfs-2018-1250", "Lagen om tillgodoräknande av tid", "Unga och påföljder"),
    ("sfs-1979-189", "Bötesverkställighetslagen", "Unga och påföljder"),
    ("sfs-2025-1053", "Lagen om elektronisk övervakning", "Unga och påföljder"),
    ("sfs-2010-610", "Fängelselagen", "Unga och påföljder"),
    ("sfs-1947-948", "Förundersökningskungörelsen", "Process och tvångsmedel"),
    ("sfs-1984-387", "Polislagen", "Process och tvångsmedel"),
    ("sfs-2010-611", "Häkteslagen", "Process och tvångsmedel"),
    ("sfs-1988-688", "Lagen om kontaktförbud", "Process och tvångsmedel"),
    ("sfs-2020-62", "Lagen om hemlig dataavläsning", "Process och tvångsmedel"),
    ("sfs-1988-609", "Lagen om målsägandebiträde", "Process och tvångsmedel"),
    ("sfs-1996-1619", "Rättshjälpslagen", "Process och tvångsmedel"),
    ("sfs-1998-714", "Lagen om ersättning vid frihetsberövanden", "Process och tvångsmedel"),
    ("sfs-1998-620", "Lagen om belastningsregister", "Process och tvångsmedel"),
    ("sfs-2009-400", "Offentlighets- och sekretesslagen", "Process och tvångsmedel"),
    ("sfs-1972-207", "Skadeståndslagen", "Process och tvångsmedel"),
    ("sfs-2010-1932", "Delgivningslagen", "Process och tvångsmedel"),
    ("sfs-1994-1219", "Europakonventionen", "Internationellt och migration"),
    ("sfs-1957-668", "Utlämningslagen", "Internationellt och migration"),
    ("sfs-2003-1156", "Lagen om europeisk arresteringsorder", "Internationellt och migration"),
    ("sfs-2005-716", "Utlänningslagen", "Internationellt och migration"),
]
LAGAR = {i: k for i, k, _ in LAGLISTA}
GRUPP = {i: g for i, _, g in LAGLISTA}

# Namn som används i löptext → dokument-id, för länkar mellan lagar.
LAGNAMN = {
    "brottsbalken": "sfs-1962-700",
    "rättegångsbalken": "sfs-1942-740",
    "utlänningslagen": "sfs-2005-716",
    "regeringsformen": "sfs-1974-152",
    "tryckfrihetsförordningen": "sfs-1949-105",
    "yttrandefrihetsgrundlagen": "sfs-1991-1469",
    "socialtjänstlagen": "sfs-2025-400",
    "polislagen": "sfs-1984-387",
    "upphovsrättslagen": "sfs-1960-729",
    "narkotikastrafflagen": "sfs-1968-64",
    "vapenlagen": "sfs-2026-408",
    "skattebrottslagen": "sfs-1971-69",
    "terroristbrottslagen": "sfs-2022-666",
    "ordningslagen": "sfs-1993-1617",
    "fängelselagen": "sfs-2010-610",
    "häkteslagen": "sfs-2010-611",
    "rättshjälpslagen": "sfs-1996-1619",
    "brottsskadelagen": "sfs-2014-322",
    "skadeståndslagen": "sfs-1972-207",
    "delgivningslagen": "sfs-2010-1932",
    "bidragsbrottslagen": "sfs-2007-612",
    "körkortslagen": "sfs-1998-488",
    "bötesverkställighetslagen": "sfs-1979-189",
}

REGERINGEN = "regeringen bestämmer"

# ---------------------------------------------------------------------------
# Datamodell
# ---------------------------------------------------------------------------


@dataclass
class Lydelse:
    stycken: list[str] = field(default_factory=list)
    giltigFrån: Optional[str] = None  # "2027-01-01" | "regeringen bestämmer" | None
    giltigTill: Optional[str] = None
    ändradGenom: Optional[str] = None  # "2026:1318"
    gällande: bool = False
    ändradForm: Optional[str] = None  # "Förordning" om inte "Lag"


@dataclass
class Paragraf:
    nummer: str  # "2 a"
    id: str  # "k29-p2a"
    lydelser: list[Lydelse] = field(default_factory=list)
    upphävd: bool = False
    upphävdGenom: Optional[str] = None
    brottsbeteckningar: list[str] = field(default_factory=list)  # för marginalnoter
    typ: str = "paragraf"


@dataclass
class Rubrik:
    text: str
    giltigFrån: Optional[str] = None
    giltigTill: Optional[str] = None
    gällande: bool = True
    typ: str = "rubrik"
    id: Optional[str] = None  # ankare, bara i lagar utan kapitel


@dataclass
class Kapitel:
    nummer: str  # "27", "3 a"
    id: str  # "k27", "k27-ny"
    rubrik: str
    rubrikLydelser: list[Rubrik] = field(default_factory=list)
    giltigFrån: Optional[str] = None
    giltigTill: Optional[str] = None
    ändradGenom: Optional[str] = None
    gällande: bool = True
    innehåll: list = field(default_factory=list)  # Rubrik | Paragraf


@dataclass
class Avdelning:
    nummer: Optional[str]  # "FÖRSTA AVDELNINGEN" eller None om lagen saknar avdelningar
    rubrik: Optional[str]
    id: Optional[str]
    kapitel: list[Kapitel] = field(default_factory=list)


@dataclass
class Övergång:
    sfs: str
    stycken: list[str] = field(default_factory=list)


@dataclass
class Lag:
    id: str
    titel: str
    kortnamn: str
    sfsNr: str
    metadata: dict
    avdelningar: list[Avdelning] = field(default_factory=list)
    övergångsbestämmelser: list[Övergång] = field(default_factory=list)
    gällandeDatum: str = ""
    bilaga: list[dict] = field(default_factory=list)  # {"typ": "text"|"status"|"rubrik"|"artikel", …}
    omtryckDatum: Optional[str] = None  # ett omtryck ersätter texten detta datum
    upphävd: Optional[str] = None  # datum då hela lagen upphör, enligt Riksdagens metadata
    upphävdGenom: Optional[str] = None  # "2014:406"

    def alla_kapitel(self):
        for a in self.avdelningar:
            yield from a.kapitel


# ---------------------------------------------------------------------------
# Hämtning
# ---------------------------------------------------------------------------


def hämta(dok_id: str, refresh: bool = False) -> tuple[str, dict]:
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    text_path = RAW_DIR / f"{dok_id}.text"
    json_path = RAW_DIR / f"{dok_id}.json"
    for path, ext in ((text_path, "text"), (json_path, "json")):
        if refresh or not path.exists():
            url = f"https://data.riksdagen.se/dokument/{dok_id}.{ext}"
            print(f"Hämtar {url}", file=sys.stderr)
            req = urllib.request.Request(url, headers={"User-Agent": "lagbok-builder"})
            with urllib.request.urlopen(req, timeout=60) as r:
                path.write_bytes(r.read())
    text = text_path.read_text(encoding="utf-8-sig")
    meta = json.loads(json_path.read_text(encoding="utf-8-sig"))
    return text, meta


def upphävande(meta: dict) -> tuple[Optional[str], Optional[str]]:
    """(datum, SFS) om hela lagen är upphävd eller ska upphävas; ur fälten upphavd och upphnr."""
    uppgift = ((meta.get("dokumentstatus") or {}).get("dokuppgift") or {}).get("uppgift") or []
    if isinstance(uppgift, dict):
        uppgift = [uppgift]
    fält = {u.get("kod"): (u.get("text") or "").strip() for u in uppgift if isinstance(u, dict)}
    datum = fält.get("upphavd", "")[:10] or None
    genom = re.sub(r"^SFS\s*", "", fält.get("upphnr", "")) or None
    return datum, genom


# ---------------------------------------------------------------------------
# Tolkning
# ---------------------------------------------------------------------------

NUM = r"\d+(?: [a-z](?![a-zåäö]))?"
RE_AVDELNING = re.compile(r"^[A-ZÅÄÖ]+ AVDELNINGEN$")
# "AVDELNING I. INLEDANDE BESTÄMMELSER" (offentlighets- och sekretesslagen)
RE_AVDELNING_ROMERSK = re.compile(r"^AVDELNING ([IVXLC]+)\.\s+(.*)$")
RE_OMTRYCK_UT = re.compile(r"^/Ersätts genom omtryck U:(.+)/$")
RE_OMTRYCK_IN = re.compile(r"^/Omtryck träder i kraft I:(.+)/$")
RE_KAPITEL = re.compile(rf"^({NUM}) kap\.\s+(\S.*)$")
# "22 kap." ensamt på raden, med rubriken i nästa block (utlänningslagen, fängelselagen)
RE_KAPITEL_ENSAMT = re.compile(rf"^({NUM}) kap\.$")
# "1 §", "2 a §", ev. följt av markering eller text
RE_PARAGRAF = re.compile(rf"^({NUM}) §(?:\s+(.*))?$")
# "4 c /Träder i kraft …/" följt av en rad som börjar med "§"
RE_PARAGRAF_DELAD = re.compile(rf"^({NUM})\s+(/.+/)\s*$")
RE_MARKERING = re.compile(r"^/[^/]+/$")
RE_UPPHÖR = re.compile(r"[Uu]pphör att gälla U:(.+?)(?: genom lag \((\d{4}:\d+)\)\.?)?/")
RE_TRÄDER = re.compile(r"[Tt]räder i kraft I:(.+?)(?: genom lag \((\d{4}:\d+)\)\.?)?/")
RE_LAG_SIST = re.compile(r"\s*(Lag|Förordning|Kungörelse) \((\d{4}:\d+)\)\.\s*$")
RE_UPPHÄVD = re.compile(
    r"^(?:har|Har) (?:up?phävts|upphört att gälla)"
    r"(?: (?:genom|enligt) (?:[Ll]ag|[Ff]örordning) \((\d{4}:\d+)\))?\.?\s*$"
)
RE_ÖVERGÅNG_SFS = re.compile(r"^(\d{4}:\d+)\.?(?:\s+(.*))?$")


def num_nyckel(nummer: str) -> tuple[int, str]:
    parts = nummer.split()
    return int(parts[0]), (parts[1] if len(parts) > 1 else "")


def num_id(nummer: str) -> str:
    return nummer.replace(" ", "")


def normalisera_datum(v: str) -> str:
    v = v.strip().rstrip(".")
    if "regeringen bestämmer" in v:
        return REGERINGEN
    return v


@dataclass
class Markeringar:
    från: Optional[str] = None
    till: Optional[str] = None
    lag: Optional[str] = None
    kapitlet: bool = False
    rubriken: bool = False

    @property
    def finns(self):
        return self.från is not None or self.till is not None

    def läs(self, s: str):
        if m := RE_UPPHÖR.search(s):
            self.till = normalisera_datum(m.group(1))
            self.lag = self.lag or m.group(2)
        if m := RE_TRÄDER.search(s):
            self.från = normalisera_datum(m.group(1))
            self.lag = self.lag or m.group(2)
        if s.startswith("/Kapitlet"):
            self.kapitlet = True
        if s.startswith("/Rubriken"):
            self.rubriken = True


def är_gällande(från: Optional[str], till: Optional[str], idag: str) -> bool:
    if från is not None and (från == REGERINGEN or från > idag):
        return False
    if till is not None and till != REGERINGEN and till <= idag:
        return False
    return True


def foga_rader(rader: list[str]) -> str:
    """Slår ihop hårt radbrutna rader till ett stycke."""
    out = ""
    for r in rader:
        r = r.strip()
        if not r:
            continue
        if not out:
            out = r
        elif re.search(r"[a-zåäö]-$", out) and re.match(r"[a-zåäö]", r) and not re.match(
            r"(och|eller|samt|resp|respektive|till)\b", r
        ):
            out = out[:-1] + r  # "till-\ntalades" → "tilltalades"
        else:
            out += " " + r
    return out


def dela_block(rader: list[str]) -> list[list[str]]:
    block, aktuell = [], []
    for r in rader:
        if r.strip():
            aktuell.append(r.rstrip())
        elif aktuell:
            block.append(aktuell)
            aktuell = []
    if aktuell:
        block.append(aktuell)
    return block


def tolka_huvud(rader: list[str]) -> tuple[dict, int]:
    meta = {}
    i = 0
    nycklar = {
        "SFS nr": "sfsNr",
        "Departement/myndighet": "departement",
        "Utfärdad": "utfärdad",
        "Omtryck": "omtryck",
        "Ändrad": "ändrad",
        "Övrig text": "övrigText",
        "Källa": "källa",
        "Upphävd": "upphävd",
        "Ikraft": "ikraft",
    }
    meta["titel"] = rader[0].strip()
    i = 1
    while i < len(rader):
        r = rader[i]
        m = re.match(r"^([^:]{2,40}):\s*(.*)$", r)
        if m and m.group(1).strip() in nycklar:
            v = m.group(2).strip()
            if v:
                meta[nycklar[m.group(1).strip()]] = v
            i += 1
            if m.group(1).strip() == "Källa":
                break
        elif not r.strip() or i < 3:
            i += 1
        else:
            break
    if "ändrad" in meta:
        if m := re.search(r"(\d{4}:\d+)", meta["ändrad"]):
            meta["ändradTom"] = m.group(1)
    return meta, i


class Tolkare:
    def __init__(self, dok_id: str, text: str, idag: str):
        self.dok_id = dok_id
        self.idag = idag
        rader = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
        self.meta, start = tolka_huvud(rader)
        rader = rader[start:]
        # Omtryck: hela lagen finns två gånger, före och efter ett datum (regeringsformen).
        self.omtryck_datum = None
        ny = next((i for i, r in enumerate(rader) if RE_OMTRYCK_IN.match(r.strip())), None)
        if ny is not None:
            datum = normalisera_datum(RE_OMTRYCK_IN.match(rader[ny].strip()).group(1))
            if är_gällande(datum, None, idag):
                rader = rader[ny + 1 :]
            else:
                rader = [r for r in rader[:ny] if not RE_OMTRYCK_UT.match(r.strip())]
                self.omtryck_datum = datum
        self.block = dela_block(rader)

    # -- klassificering av block --------------------------------------------

    @staticmethod
    def skala_markeringar(block: list[str]) -> tuple[Markeringar, list[str]]:
        mk = Markeringar()
        i = 0
        while i < len(block) and RE_MARKERING.match(block[i].strip()):
            mk.läs(block[i].strip())
            i += 1
        return mk, block[i:]

    def kapitel_kandidat(self, rader: list[str]):
        if not rader:
            return None
        m = RE_KAPITEL.match(rader[0].strip())
        if not m:
            return None
        titel = foga_rader([m.group(2)] + rader[1:])
        if "§" in titel or not re.match(r"[A-ZÅÄÖ]", titel) or len(titel) > 200:
            return None
        return m.group(1), titel

    def ensamt_kapitel(self, idx: int, rader: list[str]):
        """(nummer, titel) om blocket bara är "22 kap." och nästa block är en rubrik."""
        if len(rader) != 1 or not (m := RE_KAPITEL_ENSAMT.match(rader[0].strip())):
            return None
        if idx + 1 >= len(self.block):
            return None
        nästa = self.block[idx + 1]
        if RE_MARKERING.match(nästa[0].strip()) or not self.rubrikform(nästa):
            return None
        return m.group(1), foga_rader(nästa)

    def paragraf_kandidat(self, rader: list[str]):
        """Returnerar (nummer, rest-rader) om blocket inleder en paragraf."""
        if not rader:
            return None
        första = rader[0].strip()
        m = RE_PARAGRAF.match(första)
        if m:
            rest = (m.group(2) or "").strip()
            if rest and not (
                rest.startswith("/")
                or re.match(r"[A-ZÅÄÖ\"”–-]", rest)
                or RE_UPPHÄVD.match(rest)
            ):
                return None  # t.ex. "5 § första stycket gäller …" i löptext
            return m.group(1), ([rest] if rest else []) + rader[1:]
        m = RE_PARAGRAF_DELAD.match(första)
        if m and len(rader) > 1 and rader[1].strip().startswith("§"):
            andra = rader[1].strip()[1:].strip()
            return m.group(1), [m.group(2)] + ([andra] if andra else []) + rader[2:]
        return None

    @staticmethod
    def rubrikform(rader: list[str]) -> bool:
        if len(rader) > 2:
            return False
        t = foga_rader(rader)
        return (
            0 < len(t) <= 140
            and re.match(r"[A-ZÅÄÖ]", t) is not None
            and (not re.search(r"[.,:;]$", t) or re.search(r"\bm\. ?(m|fl)\.$", t))
            and not re.match(r"\d", t)
        )

    def är_strukturstart(self, idx: int) -> bool:
        if idx >= len(self.block):
            return True
        mk, rader = self.skala_markeringar(self.block[idx])
        if mk.finns or mk.kapitlet or mk.rubriken:
            return True
        if rader and (RE_AVDELNING.match(rader[0].strip()) or RE_AVDELNING_ROMERSK.match(rader[0].strip())):
            return True
        return bool(self.kapitel_kandidat(rader) or self.ensamt_kapitel(idx, rader) or self.paragraf_kandidat(rader))

    def är_rubrik(self, idx: int, djup: int = 0) -> bool:
        mk, rader = self.skala_markeringar(self.block[idx])
        if not self.rubrikform(rader):
            return False
        if mk.rubriken:
            return True
        if djup > 3:
            return False
        return self.är_strukturstart(idx + 1) or self.är_rubrik(idx + 1, djup + 1)

    # -- huvudloop ----------------------------------------------------------

    def tolka(self, kortnamn: str) -> Lag:
        meta = dict(self.meta)
        lag = Lag(
            id=self.dok_id,
            titel=meta.pop("titel"),
            kortnamn=kortnamn,
            sfsNr=meta.get("sfsNr", ""),
            metadata=meta,
            gällandeDatum=self.idag,
        )
        lag.omtryckDatum = self.omtryck_datum
        avd = Avdelning(None, None, None)
        lag.avdelningar.append(avd)
        kap: Optional[Kapitel] = None
        par: Optional[Paragraf] = None
        lyd: Optional[Lydelse] = None
        upptagna_id: set[str] = set()

        # Övergångsbestämmelser: sista blocket som bara är ordet.
        slut = len(self.block)
        for i in range(len(self.block) - 1, -1, -1):
            if [r.strip() for r in self.block[i]] == ["Övergångsbestämmelser"]:
                slut = i
                break

        # Lag utan kapitel: paragraferna läggs i ett osynligt kapitel med id "lagtext".
        if not any(
            self.kapitel_kandidat(r) or self.ensamt_kapitel(j, r)
            for j, r in ((j, self.skala_markeringar(b)[1]) for j, b in enumerate(self.block[:slut]))
        ):
            kap = Kapitel("", "lagtext", "")
            avd.kapitel.append(kap)

        i = 0
        while i < slut:
            block = self.block[i]
            mk, rader = self.skala_markeringar(block)

            # Avdelning i formen "AVDELNING I. RUBRIK"
            if rader and (m := RE_AVDELNING_ROMERSK.match(rader[0].strip())) and len(rader) <= 3:
                titel = foga_rader([m.group(2)] + rader[1:])
                n = len([a for a in lag.avdelningar if a.nummer]) + 1
                avd = Avdelning(f"Avdelning {m.group(1)}", titel[:1] + titel[1:].lower(), f"avd{n}")
                if not lag.avdelningar[0].kapitel and lag.avdelningar[0].nummer is None:
                    lag.avdelningar[0] = avd
                else:
                    lag.avdelningar.append(avd)
                kap, par, lyd = None, None, None
                i += 1
                continue

            # Avdelning
            if rader and RE_AVDELNING.match(rader[0].strip()) and len(rader) == 1:
                titel = None
                if i + 1 < slut and self.rubrikform(self.block[i + 1]):
                    titel = foga_rader(self.block[i + 1])
                    i += 1
                n = len([a for a in lag.avdelningar if a.nummer]) + 1
                avd = Avdelning(rader[0].strip(), titel, f"avd{n}")
                if not lag.avdelningar[0].kapitel and lag.avdelningar[0].nummer is None:
                    lag.avdelningar[0] = avd
                else:
                    lag.avdelningar.append(avd)
                kap, par, lyd = None, None, None
                i += 1
                continue

            # Kapitel
            kk = self.kapitel_kandidat(rader)
            hoppa = 1
            if not kk and (kk := self.ensamt_kapitel(i, rader)):
                hoppa = 2  # rubriken i nästa block hör till kapitlet
            if kk:
                nummer, titel = kk
                nyckel = num_nyckel(nummer)
                förra = num_nyckel(kap.nummer) if kap else (-1, "")
                if nyckel > förra or (nyckel == förra and (mk.kapitlet or mk.rubriken)):
                    if kap and nyckel == förra and mk.rubriken and not mk.kapitlet:
                        # Alternativ kapitelrubrik
                        if not kap.rubrikLydelser:
                            kap.rubrikLydelser.append(Rubrik(kap.rubrik))
                        kap.rubrikLydelser.append(Rubrik(titel, mk.från, mk.till))
                    elif kap and nyckel == förra and mk.rubriken:
                        pass
                    else:
                        kid = f"k{num_id(nummer)}"
                        if kid in upptagna_id:
                            kid += "-ny"
                        upptagna_id.add(kid)
                        kap = Kapitel(nummer, kid, titel)
                        if mk.rubriken and not mk.kapitlet:
                            kap.rubrikLydelser.append(Rubrik(titel, mk.från, mk.till))
                        else:
                            kap.giltigFrån, kap.giltigTill, kap.ändradGenom = mk.från, mk.till, mk.lag
                        avd.kapitel.append(kap)
                    par, lyd = None, None
                    i += hoppa
                    continue

            # Paragraf
            pk = self.paragraf_kandidat(rader) if kap else None
            if pk:
                nummer, rest = pk
                nyckel = num_nyckel(nummer)
                # Senaste paragrafen i kapitlet, även om en mellanrubrik kommit emellan
                # (34 kap. 1 § har en kommande rubrik mellan sina två lydelser).
                par = next((e for e in reversed(kap.innehåll) if isinstance(e, Paragraf)), None)
                förra = num_nyckel(par.nummer) if par else (-1, "")
                pmk = Markeringar(mk.från, mk.till, mk.lag)
                while rest and RE_MARKERING.match(rest[0].strip()) is None and rest[0].strip().startswith("/"):
                    # "/Träder i kraft …/ Text på samma rad" (förekommer sällan)
                    m = re.match(r"^(/[^/]+/)\s*(.*)$", rest[0].strip())
                    if not m:
                        break
                    pmk.läs(m.group(1))
                    rest = ([m.group(2)] if m.group(2) else []) + rest[1:]
                while rest and RE_MARKERING.match(rest[0].strip()):
                    pmk.läs(rest[0].strip())
                    rest = rest[1:]
                if (par is not None and nyckel == förra and not pmk.finns and par.upphävd and not par.lydelser
                        and rest and not RE_UPPHÄVD.match(foga_rader(rest))):
                    # Numret återanvänds: "3 c § Har upphävts …" följs av en ny 3 c §.
                    kap.innehåll.remove(par)
                    par = next((e for e in reversed(kap.innehåll) if isinstance(e, Paragraf)), None)
                    förra = num_nyckel(par.nummer) if par else (-1, "")
                ny_version = par is not None and nyckel == förra and pmk.finns
                if par is not None and nyckel == förra and not pmk.finns and rest and RE_UPPHÄVD.match(foga_rader(rest)):
                    # Källan har ibland en kvarglömd rad "11 § Har upphävts …" efter en gällande 11 §.
                    i += 1
                    continue
                if nyckel > förra or ny_version:
                    if not ny_version:
                        par = Paragraf(nummer, f"{kap.id}-p{num_id(nummer)}")
                        kap.innehåll.append(par)
                    upph = RE_UPPHÄVD.match(foga_rader(rest)) if rest else None
                    if upph and not ny_version:
                        par.upphävd = True
                        par.upphävdGenom = upph.group(1)
                        lyd = None
                    else:
                        lyd = Lydelse(giltigFrån=pmk.från, giltigTill=pmk.till)
                        if rest:
                            lyd.stycken.append(foga_rader(rest))
                        par.lydelser.append(lyd)
                    i += 1
                    continue

            # Mellanrubrik
            if kap and self.är_rubrik(i):
                kap.innehåll.append(Rubrik(foga_rader(rader), mk.från, mk.till))
                par, lyd = None, None
                i += 1
                continue

            # Fortsättning av löptext
            text = foga_rader(rader)
            if lyd is not None:
                lyd.stycken.append(text)
            elif kap is not None:
                kap.innehåll.append(Rubrik(text) if self.rubrikform(rader) else {"typ": "text", "text": text})
            i += 1

        # Övergångsbestämmelser
        aktuell: Optional[Övergång] = None
        efter = self.block[slut + 1 :]
        b_idx = next((j for j, b in enumerate(efter) if [r.strip() for r in b] == ["Bilaga"]), None)
        if b_idx is not None:
            lag.bilaga = tolka_bilaga(efter[b_idx + 1 :], self.dok_id)
            efter = efter[:b_idx]
        for block in efter:
            m = RE_ÖVERGÅNG_SFS.match(block[0].strip())
            if m:
                aktuell = Övergång(m.group(1))
                lag.övergångsbestämmelser.append(aktuell)
                rest = ([m.group(2)] if m.group(2) else []) + block[1:]
                if rest:
                    aktuell.stycken.append(foga_rader(rest))
            elif aktuell:
                aktuell.stycken.append(foga_rader(block))

        self.efterbearbeta(lag)
        return lag

    def efterbearbeta(self, lag: Lag):
        for kap in lag.alla_kapitel():
            if kap.nummer == "":  # lag utan kapitel: mellanrubrikerna blir ankare i sidopanelen
                for n, r in enumerate((e for e in kap.innehåll if isinstance(e, Rubrik)), 1):
                    r.id = f"{kap.id}-r{n}"
            kap.gällande = är_gällande(kap.giltigFrån, kap.giltigTill, self.idag)
            if kap.rubrikLydelser:
                for r in kap.rubrikLydelser:
                    r.gällande = är_gällande(r.giltigFrån, r.giltigTill, self.idag)
                gällande = [r for r in kap.rubrikLydelser if r.gällande]
                kap.rubrik = (gällande or kap.rubrikLydelser)[0].text
            for el in kap.innehåll:
                if isinstance(el, Rubrik):
                    el.gällande = är_gällande(el.giltigFrån, el.giltigTill, self.idag)
                if isinstance(el, Paragraf):
                    for lyd in el.lydelser:
                        if lyd.stycken and (m := RE_LAG_SIST.search(lyd.stycken[-1])):
                            lyd.ändradGenom = m.group(2)
                            lyd.ändradForm = None if m.group(1) == "Lag" else m.group(1)
                            lyd.stycken[-1] = lyd.stycken[-1][: m.start()].rstrip()
                            if not lyd.stycken[-1]:
                                lyd.stycken.pop()
                        lyd.gällande = kap.gällande and är_gällande(lyd.giltigFrån, lyd.giltigTill, self.idag)
                    if el.lydelser:
                        egna = [l for l in el.lydelser if är_gällande(l.giltigFrån, l.giltigTill, self.idag)]
                        el.brottsbeteckningar = brottsbeteckningar((egna or el.lydelser)[0])


RE_ARTIKEL = re.compile(r"^Artikel (\d+)(?:\s*-\s*(.*?))?\s*$")
RE_PROTOKOLL = re.compile(r"^(?:\S+\t)?((?:Tilläggsprotokoll|Protokoll nr (\d+)) till konventionen\b.*)$")
RE_KONV_AVD = re.compile(r"^AVDELNING ([IVX]+) - (.+)$")
EKMR_SVENSK_START = "Europeiska konventionen om skydd för de mänskliga rättigheterna"


def tolka_bilaga(block: list[list[str]], dok_id: str) -> list[dict]:
    """Bilagan till en lag. Europakonventionen får artiklar; övriga blir stycken."""
    ut: list[dict] = []
    konvention = dok_id == "sfs-1994-1219"
    if konvention:
        # Bara den svenska översättningen; engelska och franska originaltexter hoppas över.
        start = next((j for j, b in enumerate(block) if b[0].strip().startswith(EKMR_SVENSK_START)), None)
        if start is None:
            konvention = False
        else:
            ut.append({"typ": "rubrik", "nivå": 2, "id": "konventionen", "text": foga_rader(block[start])})
            block = block[start + 1 :]
    prefix = ""
    artikel: Optional[dict] = None
    for b in block:
        mk, rader = Tolkare.skala_markeringar(b)
        if mk.finns:
            ut.append({"typ": "status", "text": etikett(Lydelse(giltigFrån=mk.från, giltigTill=mk.till))})
            artikel = None
        if not rader:
            continue
        första = rader[0].strip()
        if konvention:
            if m := RE_KONV_AVD.match(första):
                ut.append({"typ": "rubrik", "nivå": 3, "id": f"{prefix}avd{m.group(1)}",
                           "text": f"Avdelning {m.group(1)} – " + foga_rader([m.group(2)] + rader[1:]).capitalize()})
                artikel = None
                continue
            if m := RE_PROTOKOLL.match(första):
                nr = m.group(2) or "1"
                prefix = f"p{nr}-"
                ut.append({"typ": "rubrik", "nivå": 2, "id": f"protokoll{nr}", "text": foga_rader([m.group(1)] + rader[1:])})
                artikel = None
                continue
            if m := RE_ARTIKEL.match(första):
                artikel = {"typ": "artikel", "nummer": m.group(1), "id": f"{prefix}art{m.group(1)}",
                           "titel": foga_rader(([m.group(2)] if m.group(2) else []) + rader[1:]), "stycken": []}
                ut.append(artikel)
                continue
        text = foga_rader(rader)
        if artikel is not None:
            artikel["stycken"].append(text)
        else:
            ut.append({"typ": "text", "text": text})
    return ut


RE_BROTT = re.compile(
    r"\b(?:döms|dömes|dömas)(?: det)?(?:,[^,.]{1,80},)? för "
    r"((?:[a-zåäö-]+ ){0,7}?[a-zåäö-]+)"
    r"(?= till (?:fängelse|böter|penningböter|dagsböter|livstid|påföljd|straff|samma|ansvar)\b"
    r"| enligt\b| även\b| också\b| om\b|,|\.|;)"
)
BROTT_INTE = {
    "försök", "förberedelse", "stämpling", "medverkan", "underlåtenhet", "brott", "ansvar",
    "det", "detta", "sådant", "sådan", "samma", "gärningen", "varje", "annat", "annan", "den", "dem",
    "brottet", "brotten", "upprepad",
}


def brottsbeteckningar(lyd: Lydelse) -> list[str]:
    """Brottsnamn ur löptexten ("döms för grov stöld till fängelse" → "Grov stöld")."""
    namn: list[str] = []
    for m in RE_BROTT.finditer(" ".join(lyd.stycken)):
        x = m.group(1)
        if x.split()[0] in BROTT_INTE or x.endswith(" brott") or " som " in x or len(x) > 60:
            continue
        # "grovt hemfridsbrott eller grovt olaga intrång" → två namn
        for del_ in re.split(r" eller (?=(?:grov|grovt|ringa|synnerligen)\b)", x):
            del_ = del_[0].upper() + del_[1:]
            if del_ not in namn:
                namn.append(del_)
    return namn[:3]


def tolka(dok_id: str, text: str, kortnamn: str = "", idag: Optional[str] = None) -> Lag:
    idag = idag or dt.date.today().isoformat()
    return Tolkare(dok_id, text, idag).tolka(kortnamn or dok_id)


# ---------------------------------------------------------------------------
# JSON
# ---------------------------------------------------------------------------


def till_dict(lag: Lag) -> dict:
    def conv(o):
        if isinstance(o, (Lydelse, Paragraf, Rubrik, Kapitel, Avdelning, Övergång, Lag)):
            return {k: conv(getattr(o, k)) for k in o.__dataclass_fields__}
        if isinstance(o, list):
            return [conv(x) for x in o]
        if isinstance(o, dict):
            return {k: conv(v) for k, v in o.items()}
        return o

    return conv(lag)


# ---------------------------------------------------------------------------
# HTML
# ---------------------------------------------------------------------------

NUMLISTA = rf"{NUM}(?:(?:, | och | eller | resp\. |\s?[-–]\s?){NUM})*"
RE_HÄNVISNING = re.compile(
    rf"(?<![\d:(])(?:(?P<kap>{NUM}) kap\.(?:\s+(?P<pkap>{NUMLISTA})\s+(?P<s1>§§?))?"
    rf"|(?P<p>{NUMLISTA})\s+(?P<s2>§§?))"
)
RE_EXTERN = re.compile(
    r"^\s+(?:i\s+)?(?:lagen \((?P<år>\d{4}):(?P<nr>\d+)\)|(?P<namn>[a-zåäö]+(?:balken|formen|lagen|förordningen|grundlagen)))\b"
)
RE_LAG_REF = re.compile(r"\b(lagen|förordningen) \((\d{4}):(\d+)\)")


def länka(text: str, kap_id: Optional[str], ankare: set[str]) -> str:
    """HTML-escapar text och gör om hänvisningar till länkar."""
    t = html.escape(text, quote=False)
    out, pos = [], 0
    for m in RE_HÄNVISNING.finditer(t):
        out.append(t[pos : m.start()])
        pos = m.end()
        efter = t[m.end() :]
        ext = RE_EXTERN.match(efter)
        mål_lag = None  # None = denna lag
        if ext:
            if ext.group("år"):
                mål_lag = f"sfs-{ext.group('år')}-{ext.group('nr')}"
            else:
                mål_lag = LAGNAMN.get(ext.group("namn"))
                if mål_lag is None:
                    out.append(m.group(0))
                    continue
        out.append(bygg_länk(m, kap_id, ankare, mål_lag))
    out.append(t[pos:])
    t = "".join(out)
    # "lagen (2025:1053)" → länk till lagens början
    def lag_ref(m):
        return f'<a class="extern" href="lagbok://sfs-{m.group(2)}-{m.group(3)}">{m.group(0)}</a>'

    return hårda_mellanslag(RE_LAG_REF.sub(lag_ref, t))


RE_HÅRT = re.compile(r"(\d)(?: ([a-z]))? (§§?|kap\.)(?![^<]*>)")


def hårda_mellanslag(t: str) -> str:
    """'17 §', '2 a §', '3 kap.' får aldrig brytas över två rader."""
    return RE_HÅRT.sub(lambda m: m.group(1) + ("\u00a0" + m.group(2) if m.group(2) else "") + "\u00a0" + m.group(3), t)


def bygg_länk(m: re.Match, kap_id: Optional[str], ankare: set[str], mål_lag: Optional[str]) -> str:
    def href(frag: str) -> Optional[str]:
        if mål_lag:
            return f"lagbok://{mål_lag}#{frag}"
        return f"#{frag}" if frag in ankare else None

    def a(text: str, frag: str) -> str:
        h = href(frag)
        if not h:
            return text
        cls = ' class="extern"' if mål_lag else ""
        return f'<a{cls} href="{h}">{text}</a>'

    def numlista(lista: str, kid: Optional[str]) -> str:
        if kid is None:
            return lista
        delar = re.split(rf"({NUM})", lista)
        res = []
        for d in delar:
            if re.fullmatch(NUM, d):
                res.append(a(d, f"{kid}-p{num_id(d)}"))
            else:
                res.append(d)
        return "".join(res)

    if m.group("kap"):
        kid = f"k{num_id(m.group('kap'))}"
        if m.group("pkap") and re.fullmatch(NUM, m.group("pkap")):
            # "29 kap. 2 a §" → en länk till paragrafen
            return a(m.group(0), f"{kid}-p{num_id(m.group('pkap'))}")
        kap_text = a(f"{m.group('kap')} kap.", kid)
        if m.group("pkap"):
            mellan = m.group(0)[len(m.group("kap")) + 5 : m.start("pkap") - m.start()]
            return f"{kap_text}{mellan}{numlista(m.group('pkap'), kid)} {m.group('s1')}"
        return kap_text
    # Paragrafer utan kapitel: inom aktuellt kapitel i denna lag
    if mål_lag:
        return m.group(0)  # "24 § lagen (…)" saknar kapitel – lagen länkas separat
    if kap_id and re.fullmatch(NUM, m.group("p")):
        return a(m.group(0), f"{kap_id}-p{num_id(m.group('p'))}")
    return f"{numlista(m.group('p'), kap_id)} {m.group('s2')}"


def etikett(lyd_eller_kap, lag_nr: Optional[str] = None) -> str:
    def fmt(v):
        return "den dag regeringen bestämmer" if v == REGERINGEN else v

    delar = []
    if lyd_eller_kap.giltigFrån:
        delar.append(f"Träder i kraft: {fmt(lyd_eller_kap.giltigFrån)}")
    if lyd_eller_kap.giltigTill:
        delar.append(f"Upphör att gälla: {fmt(lyd_eller_kap.giltigTill)}")
    s = " · ".join(delar)
    if lag_nr:
        s += f" ({lag_nr})"
    return s


def giltighet_attr(från: Optional[str], till: Optional[str]) -> str:
    """data-fran/data-till så att lagbok.js kan välja lydelse efter dagens datum."""
    s = ""
    if från:
        s += f' data-fran="{html.escape(från)}"'
    if till:
        s += f' data-till="{html.escape(till)}"'
    return s


def html_stycken(stycken: list[str], kap_id: str, ankare: set[str]) -> str:
    out = []
    for s in stycken:
        cls = ' class="punkt"' if re.match(r"^(\d+[.)]|[a-zåäö]\)|-|–)\s", s) else ""
        out.append(f"<p{cls}>{länka(s, kap_id, ankare)}</p>")
    return "\n".join(out)


def html_lydelse(lyd: Lydelse, kap_id: str, ankare: set[str]) -> str:
    s = html_stycken(lyd.stycken, kap_id, ankare)
    if lyd.ändradGenom:
        ref = f'<span class="andrad">{lyd.ändradForm or "Lag"} ({lyd.ändradGenom}).</span>'
        if s.endswith("</p>"):
            s = s[:-4] + " " + ref + "</p>"
        else:
            s += f"\n<p>{ref}</p>"
    return s


def html_paragraf(p: Paragraf, kap: Kapitel, ankare: set[str], idag: str) -> str:
    kap_id = kap.id
    kap_namn = kap.nummer + (" (ny)" if kap.id.endswith("-ny") else "")
    rader = [
        f'<div class="paragraf" id="{p.id}" data-kap="{kap_namn}" data-p="{p.nummer}">',
        f'<a class="pnr" href="#{p.id}">{p.nummer} §</a>',
    ]
    if p.brottsbeteckningar:
        noter = "".join(f"<span>{html.escape(n)}</span>" for n in p.brottsbeteckningar)
        rader.append(f'<aside class="marg">{noter}</aside>')
    if p.upphävd:
        genom = f" genom lag ({p.upphävdGenom})" if p.upphävdGenom else ""
        rader.append(f'<p class="upphavd">Har upphävts{genom}.</p>')
    if kap.gällande:
        visas = [l.gällande for l in p.lydelser]
    else:  # hela kapitlet ligger redan i en <details>; visa kapitlets "egen" lydelse direkt
        visas = [l.giltigFrån is None and l.giltigTill is None for l in p.lydelser]
        if p.lydelser and not any(visas):
            visas = [är_gällande(None, l.giltigTill, idag) for l in p.lydelser]
    numrerade = list(enumerate(p.lydelser))
    gällande = [(i, l) for (i, l), v in zip(numrerade, visas) if v]
    övriga = [(i, l) for (i, l), v in zip(numrerade, visas) if not v]
    for i, lyd in gällande:
        attr = giltighet_attr(lyd.giltigFrån, lyd.giltigTill)
        rader.append(f'<div class="lydelse gallande" data-i="{i}"{attr} data-etikett="{html.escape(etikett(lyd, lyd.ändradGenom))}">')
        if lyd.giltigTill:
            rader.append(f'<p class="status upphor">{html.escape(etikett(Lydelse(giltigTill=lyd.giltigTill)))}</p>')
        rader.append(html_lydelse(lyd, kap_id, ankare))
        rader.append("</div>")
    if p.lydelser:
        dold = "" if not gällande else " hidden"
        rader.append(f'<p class="status kommande ej-ikraft"{dold}>Paragrafen har ännu inte trätt i kraft.</p>')
    for i, lyd in övriga:
        klass = "kommande" if lyd.giltigFrån else "upphord"
        attr = giltighet_attr(lyd.giltigFrån, lyd.giltigTill)
        rader.append(f'<details class="lydelse {klass}" data-i="{i}"{attr}>')
        rader.append(f"<summary>{html.escape(etikett(lyd, lyd.ändradGenom))}</summary>")
        rader.append(html_lydelse(lyd, kap_id, ankare))
        rader.append("</details>")
    rader.append("</div>")
    return "\n".join(rader)


def html_kapitel(k: Kapitel, ankare: set[str], idag: str) -> str:
    rader = []
    klass = "kapitel" + ("" if k.gällande else " ej-gallande") + (" lagtext" if k.nummer == "" else "")
    attr = giltighet_attr(k.giltigFrån, k.giltigTill)
    rader.append(f'<section class="{klass}" id="{k.id}"{attr}>')
    if k.nummer:
        rader.append(
            f'<h2 class="kaprubrik"><span class="kapnr">{k.nummer} kap.</span> '
            f'<span class="kaptitel">{html.escape(k.rubrik)}</span></h2>'
        )
    if k.giltigFrån or k.giltigTill:
        klass = "kommande" if not k.gällande else "upphor"
        rader.append(f'<p class="status kapitelstatus {klass}">Kapitlet – {html.escape(etikett(k, k.ändradGenom))}</p>')
    for r in k.rubrikLydelser:
        if not r.gällande:
            rader.append(f'<p class="status kommande">Ny rubrik ({html.escape(etikett(r))}): {html.escape(r.text)}</p>')
    body = []
    for el in k.innehåll:
        if isinstance(el, Rubrik):
            attr = (f' id="{el.id}"' if el.id else "") + giltighet_attr(el.giltigFrån, el.giltigTill)
            if el.gällande:
                status = f' <span class="status">{html.escape(etikett(el))}</span>' if el.giltigTill else ""
                body.append(f"<h3{attr}>{html.escape(el.text)}{status}</h3>")
            else:
                body.append(f'<h3 class="kommande"{attr}>{html.escape(el.text)} <span class="status">{html.escape(etikett(el))}</span></h3>')
        elif isinstance(el, Paragraf):
            body.append(html_paragraf(el, k, ankare, idag))
        elif isinstance(el, dict):
            body.append(f"<p>{länka(el['text'], k.id, ankare)}</p>")
    if k.gällande:
        rader.extend(body)
    else:
        rader.append(f'<details class="kapitelinnehall"><summary>Visa kapitlet ({len([e for e in k.innehåll if isinstance(e, Paragraf)])} paragrafer)</summary>')
        rader.extend(body)
        rader.append("</details>")
    rader.append("</section>")
    return "\n".join(rader)


def html_bilaga(lag: Lag) -> str:
    rader = ['<section class="bilaga" id="bilaga">']
    if lag.id == "sfs-1994-1219":
        rader.append('<h2 class="bilagerubrik">Bilaga</h2>')
        rader.append('<p class="meta">Svensk översättning. De engelska och franska originaltexterna, '
                     "som är de giltiga, finns hos Riksdagen.</p>")
    else:
        rader.append('<h2 class="bilagerubrik">Bilaga</h2>')
    for el in lag.bilaga:
        if el["typ"] == "rubrik":
            tagg = "h2" if el["nivå"] == 2 else "h3"
            rader.append(f'<{tagg} class="bilaga-rubrik" id="{el["id"]}">{html.escape(el["text"])}</{tagg}>')
        elif el["typ"] == "artikel":
            rader.append(f'<div class="artikel" id="{el["id"]}">')
            titel = f' <span class="arttitel">{html.escape(el["titel"])}</span>' if el["titel"] else ""
            rader.append(f'<h4 class="artrubrik"><a class="pnr" href="#{el["id"]}">Artikel {el["nummer"]}</a>{titel}</h4>')
            rader.append(html_stycken(el["stycken"], None, set()))
            rader.append("</div>")
        elif el["typ"] == "status":
            rader.append(f'<p class="status">{html.escape(el["text"])}</p>')
        else:
            rader.append(f"<p>{html.escape(el['text'])}</p>")
    rader.append("</section>")
    return "\n".join(rader)


def samla_ankare(lag: Lag) -> set[str]:
    a = set()
    for k in lag.alla_kapitel():
        a.add(k.id)
        for el in k.innehåll:
            if isinstance(el, Paragraf):
                a.add(el.id)
    return a


def till_html(lag: Lag) -> str:
    ankare = samla_ankare(lag)
    m = lag.metadata
    info = [f"SFS {html.escape(lag.sfsNr)}"]
    if m.get("ändradTom"):
        info.append(f"ändrad t.o.m. SFS {html.escape(m['ändradTom'])}")
    if m.get("utfärdad"):
        info.append(f"utfärdad {html.escape(m['utfärdad'])}")
    delar = [
        "<!DOCTYPE html>",
        '<html lang="sv">',
        "<head>",
        '<meta charset="utf-8">',
        '<meta name="viewport" content="width=device-width, initial-scale=1">',
        '<meta name="color-scheme" content="light dark">',
        f"<title>{html.escape(lag.titel)}</title>",
        '<link rel="stylesheet" href="lagbok.css">',
        '<script src="lagbok.js" defer></script>',
        "</head>",
        f'<body data-lag="{lag.id}" data-byggdatum="{lag.gällandeDatum}">',
        '<div class="lopande" aria-hidden="true">',
        f'<span class="lop-lag">{html.escape(lag.kortnamn)}</span>',
        '<span class="lop-ref"></span>',
        f'<span class="lop-sfs">SFS {html.escape(lag.sfsNr)}</span>',
        "</div>",
        '<article class="lag">',
        '<header class="lagheader">',
        f"<h1>{html.escape(lag.titel)}</h1>",
        f'<p class="meta">{" · ".join(info)}</p>',
        f'<p class="meta gallande-datum">Gällande lydelse per {lag.gällandeDatum}. Källa: Riksdagens öppna data.</p>',
    ]
    if lag.omtryckDatum:
        delar.append(
            f'<p class="meta omtryck">Lagen ersätts av ett omtryck som träder i kraft {html.escape(lag.omtryckDatum)}. '
            "Den nya texten hämtas när lagarna uppdateras efter det datumet.</p>"
        )
    delar.append("</header>")
    for avd in lag.avdelningar:
        if avd.nummer:
            delar.append(f'<section class="avdelning" id="{avd.id}">')
            nummer = avd.nummer.capitalize() if avd.nummer.isupper() else avd.nummer
            delar.append(f'<h2 class="avdrubrik"><span>{html.escape(nummer)}</span>{html.escape(avd.rubrik or "")}</h2>')
        for k in avd.kapitel:
            delar.append(html_kapitel(k, ankare, lag.gällandeDatum))
        if avd.nummer:
            delar.append("</section>")
    if lag.bilaga:
        delar.append(html_bilaga(lag))
    if lag.övergångsbestämmelser:
        delar.append('<section class="overgang" id="overgang">')
        delar.append("<details><summary><h2>Övergångsbestämmelser</h2></summary>")
        for ö in lag.övergångsbestämmelser:
            delar.append(f'<div class="overgangspost" id="og-{ö.sfs.replace(":", "-")}"><h4>{ö.sfs}</h4>')
            delar.extend(f"<p>{html.escape(s)}</p>" for s in ö.stycken)
            delar.append("</div>")
        delar.append("</details></section>")
    delar += ["</article>", "</body>", "</html>", ""]
    return "\n".join(delar)


# ---------------------------------------------------------------------------
# index.json
# ---------------------------------------------------------------------------


def kapitelstatus(gällande: bool, till: Optional[str]) -> str:
    if gällande and till:
        return "upphör"
    return "gällande" if gällande else "kommande"


def utdrag(text: str, max_tecken: int = 90) -> str:
    """Början av en paragraf, kapad vid ett ordslut."""
    text = RE_LAG_SIST.sub("", text).strip()
    if len(text) <= max_tecken:
        return text
    return text[:max_tecken].rsplit(" ", 1)[0].rstrip(" ,;:") + "…"


def paragrafpost(p: Paragraf, rubrik: Optional[str]) -> Optional[dict]:
    """Lag utan kapitel: en rad per paragraf i sidopanelen, grupperad under mellanrubriken."""
    gällande = next((l for l in p.lydelser if l.gällande), None)
    if gällande is None and (p.upphävd or not p.lydelser):
        return None  # upphävd paragraf
    från = till = None
    if gällande is None:
        lyd = p.lydelser[0]
        från, till = lyd.giltigFrån, lyd.giltigTill
        status = "kommande"
    elif gällande.giltigTill and len(p.lydelser) == 1:
        lyd, till = gällande, gällande.giltigTill
        status = "upphör"
    else:
        lyd, status = gällande, "gällande"
    text = ", ".join(p.brottsbeteckningar) if p.brottsbeteckningar else utdrag(lyd.stycken[0] if lyd.stycken else "")
    return {
        "id": p.id, "nummer": "", "visning": f"{p.nummer} §", "rubrik": text, "avdelning": rubrik,
        "status": status, "etikett": (etikett(lyd) or None) if status != "gällande" else None,
        "giltigFrån": från, "giltigTill": till, "rubriker": [], "paragrafer": [],
    }


def index_rubriker(k: Kapitel, avd: Avdelning) -> list[dict]:
    """Lag utan kapitel: paragraferna blir poster i sidopanelen, under sina mellanrubriker."""
    poster: list[dict] = []
    rubrik: Optional[str] = None
    for el in k.innehåll:
        if isinstance(el, Rubrik) and el.gällande:
            rubrik = el.text
        elif isinstance(el, Paragraf) and (post := paragrafpost(el, rubrik)):
            poster.append(post)
    return poster or [{
        "id": k.id, "nummer": "", "visning": "", "rubrik": "Lagtext", "avdelning": None,
        "status": "gällande", "etikett": None, "giltigFrån": None, "giltigTill": None,
        "rubriker": [], "paragrafer": [],
    }]


# ---------------------------------------------------------------------------
# Senaste ändringar
# ---------------------------------------------------------------------------

ANTAL_ÄNDRINGAR = 10
RE_IKRAFT = re.compile(
    r"(?:lag|förordning|kungörelse|lagen|förordningen) träder i kraft "
    r"(?:den )?(\d{1,2} [a-zåäö]+ \d{4}|dag (?:som )?regeringen bestämmer)"
)
RE_BARA_IKRAFT = re.compile(r"^(?:\d+\. )?Denna (?:lag|förordning|kungörelse) träder i kraft [^.]*\.$")


def sfs_nyckel(sfs: str) -> tuple[int, int]:
    år, nr = sfs.split(":")
    return int(år), int(nr)


def num_lista(nummer: list[str]) -> str:
    """["1", "2", "5"] → "1, 2 och 5 §§"."""
    if len(nummer) == 1:
        return f"{nummer[0]} §"
    return ", ".join(nummer[:-1]) + f" och {nummer[-1]} §§"


def paragraf_lista(poster: list[dict]) -> str:
    """Paragrafer grupperade per kapitel: "3 kap. 1 och 2 §§, 4 kap. 7 §"."""
    grupper: list[tuple[str, list[str]]] = []
    for p in poster:
        if grupper and grupper[-1][0] == p["kap"]:
            if p["nummer"] not in grupper[-1][1]:
                grupper[-1][1].append(p["nummer"])
        else:
            grupper.append((p["kap"], [p["nummer"]]))
    return ", ".join((f"{kap} kap. " if kap else "") + num_lista(nr) for kap, nr in grupper)


def sammanfatta(ändrade: list[dict], upphävda: list[dict], kapitel: list[str]) -> str:
    delar = []
    if kapitel:
        nya = kapitel[0] if len(kapitel) == 1 else ", ".join(kapitel[:-1]) + f" och {kapitel[-1]}"
        delar.append(f"inför {'nytt' if len(kapitel) == 1 else 'nya'} {nya} kap.")
    for verb, poster in (("ändrar", ändrade), ("upphäver", upphävda)):
        if not poster:
            continue
        kap = {p["kap"] for p in poster}
        if len(poster) > 12:
            delar.append(f"{verb} {len(poster)} paragrafer" + (f" i {len(kap)} kapitel" if len(kap) > 1 else ""))
        else:
            delar.append(f"{verb} {paragraf_lista(poster)}")
    if not delar:
        return "Övergångsbestämmelser."
    text = "; ".join(delar)
    return text[0].upper() + text[1:] + "."


def ändringar(lag: Lag) -> list[dict]:
    """De senaste ändrings-SFS:erna med paragrafer, ikraftträdande och övergångsbestämmelser."""
    per_sfs: dict[str, dict] = {}

    def post(sfs: str) -> dict:
        return per_sfs.setdefault(sfs, {"ändrade": [], "upphävda": [], "kapitel": [], "från": []})

    for kap in lag.alla_kapitel():
        if kap.ändradGenom and kap.nummer:
            post(kap.ändradGenom)["kapitel"].append(kap.nummer)
            if kap.giltigFrån:
                post(kap.ändradGenom)["från"].append(kap.giltigFrån)
        for p in kap.innehåll:
            if not isinstance(p, Paragraf):
                continue
            rad = {"id": p.id, "kap": kap.nummer, "nummer": p.nummer}
            if p.upphävdGenom:
                post(p.upphävdGenom)["upphävda"].append(dict(rad, typ="upphävd"))
            for lyd in p.lydelser:
                if lyd.ändradGenom:
                    typ = "gällande" if lyd.gällande else ("kommande" if lyd.giltigFrån else "upphör")
                    if typ == "kommande":
                        post(lyd.ändradGenom)["från"].append(lyd.giltigFrån)
                    lista = post(lyd.ändradGenom)["ändrade"]
                    if not any(r["id"] == p.id for r in lista):
                        lista.append(dict(rad, typ=typ))
    övergångar = {ö.sfs: ö for ö in lag.övergångsbestämmelser}
    for sfs in övergångar:
        post(sfs)
    ut = []
    for sfs in sorted(per_sfs, key=sfs_nyckel, reverse=True)[:ANTAL_ÄNDRINGAR]:
        d = per_sfs[sfs]
        ö = övergångar.get(sfs)
        stycken = ö.stycken if ö else []
        ikraft = None
        for st in stycken:
            if m := RE_IKRAFT.search(st):
                ikraft = "den dag regeringen bestämmer" if m.group(1).startswith("dag") else m.group(1)
                break
        if ikraft is None and d["från"]:
            från = min(d["från"])  # datum sorteras före "regeringen bestämmer"
            ikraft = "den dag regeringen bestämmer" if från == REGERINGEN else från
        ut.append({
            "sfs": sfs,
            "ikraft": ikraft,
            "kommande": any(r["typ"] == "kommande" for r in d["ändrade"]) or bool(d["från"]),
            "sammanfattning": sammanfatta(d["ändrade"], d["upphävda"], d["kapitel"]),
            "paragrafer": [
                {"id": r["id"], "text": (f"{r['kap']} kap. " if r["kap"] else "") + f"{r['nummer']} §", "typ": r["typ"]}
                for r in d["ändrade"] + d["upphävda"]
            ],
            "övergång": [utdrag(st, 300) for st in stycken if not RE_BARA_IKRAFT.match(st)][:3],
        })
    return ut


def index_post(lag: Lag) -> dict:
    kapitel = []
    for avd in lag.avdelningar:
        for k in avd.kapitel:
            if k.nummer == "":
                kapitel.extend(index_rubriker(k, avd))
                continue
            kapitel.append(
                {
                    "id": k.id,
                    "nummer": k.nummer,
                    "visning": f"{k.nummer} kap.",
                    "rubrik": k.rubrik,
                    "avdelning": avd.rubrik,
                    "status": kapitelstatus(k.gällande, k.giltigTill),
                    "etikett": etikett(k, k.ändradGenom) or None,
                    "giltigFrån": k.giltigFrån,
                    "giltigTill": k.giltigTill,
                    "rubriker": [
                        {"text": r.text, "giltigFrån": r.giltigFrån, "giltigTill": r.giltigTill}
                        for r in k.rubrikLydelser
                    ],
                    "paragrafer": [],
                }
            )
    # Bilagan: Europakonventionens avdelningar och protokoll, annars en post
    bilaga_rubriker = [el for el in lag.bilaga if el["typ"] == "rubrik" and el["id"] != "konventionen"]
    if lag.bilaga:
        if bilaga_rubriker:
            kapitel.append(bilagepost("konventionen", "Konventionen – inledning", "Bilaga"))
            for el in bilaga_rubriker:
                kapitel.append(bilagepost(el["id"], el["text"], "Bilaga"))
        else:
            kapitel.append(bilagepost("bilaga", "Bilaga", None))
    return {
        "id": lag.id,
        "titel": lag.titel,
        "kortnamn": lag.kortnamn,
        "grupp": GRUPP.get(lag.id),
        "sfsNr": lag.sfsNr,
        "ändradTom": lag.metadata.get("ändradTom"),
        "byggOm": lag.omtryckDatum,
        "upphävd": lag.upphävd,
        "upphävdGenom": lag.upphävdGenom,
        "ändringar": ändringar(lag),
        "fil": f"{lag.id}.html",
        "kapitel": kapitel,
    }


def bilagepost(id_: str, rubrik: str, avdelning: Optional[str]) -> dict:
    return {
        "id": id_, "nummer": "", "visning": "", "rubrik": rubrik, "avdelning": avdelning,
        "status": "gällande", "etikett": None, "giltigFrån": None, "giltigTill": None,
        "rubriker": [], "paragrafer": [],
    }


# ---------------------------------------------------------------------------


def bygg(ids: list[str], refresh: bool, idag: str) -> list[Lag]:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    lagar = []
    for dok_id in ids:
        text, meta = hämta(dok_id, refresh)
        lag = tolka(dok_id, text, LAGAR.get(dok_id, dok_id), idag)
        lag.upphävd, lag.upphävdGenom = upphävande(meta)
        (DATA_DIR / f"{dok_id}.json").write_text(
            json.dumps(till_dict(lag), ensure_ascii=False, indent=1), encoding="utf-8"
        )
        (OUT_DIR / f"{dok_id}.html").write_text(till_html(lag), encoding="utf-8")
        n_kap = sum(1 for _ in lag.alla_kapitel())
        n_par = sum(1 for k in lag.alla_kapitel() for e in k.innehåll if isinstance(e, Paragraf))
        print(f"{lag.titel}: {n_kap} kapitel, {n_par} paragrafer, {len(lag.övergångsbestämmelser)} övergångsposter")
        lagar.append(lag)
    return lagar


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("ids", nargs="*", help="dokument-id, t.ex. sfs-1962-700")
    ap.add_argument("--refresh", action="store_true", help="hämta om rådata")
    ap.add_argument("--as-of", default=dt.date.today().isoformat(), help="datum för gällande lydelse")
    args = ap.parse_args(argv)
    ids = args.ids or list(LAGAR)
    bygg(ids, args.refresh, args.as_of)
    # index.json byggs alltid för alla lagar i LAGAR så att sidopanelen blir komplett
    index = {"genererad": args.as_of, "lagar": []}
    for dok_id in LAGAR:
        text, meta = hämta(dok_id)
        lag = tolka(dok_id, text, LAGAR[dok_id], args.as_of)
        lag.upphävd, lag.upphävdGenom = upphävande(meta)
        index["lagar"].append(index_post(lag))
    (OUT_DIR / "index.json").write_text(json.dumps(index, ensure_ascii=False, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()
