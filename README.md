# Lagbok

En enkel macOS-app (SwiftUI, macOS 14+) som visar svenska lagar offline.
Lagtexten kommer från Riksdagens öppna data och är fri enligt 1 kap. 9 § upphovsrättslagen.

## Bygga lagfilerna

```bash
python3 -m venv .venv && .venv/bin/pip install -r tools/requirements-dev.txt
.venv/bin/python tools/lagbok.py            # hämtar till data/raw/ vid behov och bygger allt
.venv/bin/pytest tools                       # tester av tolkningen
```

Utdata: `data/{id}.json` (struktur), `App/Resources/Laws/{id}.html` och `index.json`.
Vilken lydelse som är gällande avgörs vid byggtillfället (`--as-of ÅÅÅÅ-MM-DD`).

## Bygga appen

Öppna `Lagbok.xcodeproj` i Xcode, eller:

```bash
xcodebuild -project Lagbok.xcodeproj -scheme Lagbok -configuration Debug -derivedDataPath build/DerivedData build
open build/DerivedData/Build/Products/Debug/Lagbok.app
```

Kortkommandon: ⌘F sök i lagen, ⌘G / ⇧⌘G nästa/föregående träff, ⌘+ / ⌘− / ⌘0 textstorlek,
⌘[ tillbaka, ⌥⌘1–3 byt lag.

## Gällande lydelse och uppdatering

Vilken lydelse som gäller avgörs när en lag visas, utifrån dagens datum. HTML-filerna
har giltighetstiderna som `data-fran`/`data-till`, och `lagbok.js` byter lydelse när ett
datum i `/Träder i kraft I:…/` eller `/Upphör att gälla U:…/` har passerats. Kapitellistan
räknar på samma sätt (`Validity` i `Models.swift`).

För att se appen som den ser ut ett annat datum:

```bash
defaults write se.lagbok.Lagbok simuleratDatum 2027-07-01
defaults delete se.lagbok.Lagbok simuleratDatum
```

**Uppdatera lagar** (längst ned i lagkolumnen, eller i menyn Lagbok) hämtar metadata från
Riksdagens öppna data och laddar bara ned och tolkar de lagar som har ändrats. Tolkningen
görs av en Swift-version av `tools/lagbok.py` (`LagTolkare.swift`, `LagHTML.swift`). De nya
filerna sparas i `~/Library/Application Support/Lagbok/Laws` och används så länge de är minst
lika nya som filerna i appen. En lag som plötsligt får färre kapitel eller paragrafer än förut
behålls i sin gamla version. **Hämta om alla lagar** bygger om även oförändrade lagar.

Python-skriptet är facit för Swift-tolkaren. Testet `tools/test_swift_paritet.py` kör den byggda
appen i kommandoradsläge och kräver att HTML och `index.json` blir identiska:

```bash
build/DerivedData/Build/Products/Debug/Lagbok.app/Contents/MacOS/Lagbok --bygg-lagar data/raw /tmp/swiftut 2026-12-18
```

Ändrar du tolkningen ska båda versionerna ändras. Bygger du om lagfilerna samma dag som en
uppdatering har gjorts i appen, ta bort mappen i Application Support så att appen läser de nya.
