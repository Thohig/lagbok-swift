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
