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

## Lagar i appen

41 lagar för straffrätt och processrätt, grupperade i lagkolumnen: balkar och grundlag,
straffrätt, unga och påföljder, process och tvångsmedel samt internationellt och migration.
Listan finns i `LAGLISTA` i `tools/lagbok.py` (id, kortnamn, grupp). En ny lag läggs till där
och byggs med `tools/lagbok.py`; kontrollera den med testerna i `tools/test_lagbok.py`, som
bland annat letar efter dubbla ankare och trasiga länkar i varje lag.

Tolkaren klarar även:

- lagar utan kapitel – paragraferna läggs i ett osynligt kapitel (`lagtext-p3`) och
  listas var för sig i innehållskolumnen, grupperade under mellanrubrikerna,
- kapitelnummer ensamt på en rad med rubriken på nästa (`22 kap.` / `Tribunalvittnen`),
- avdelningar som `AVDELNING I. INLEDANDE BESTÄMMELSER` (offentlighets- och sekretesslagen),
- omtryck (regeringsformen): texten som gäller vid byggdatumet används, och lagen byggs om
  vid första uppdateringen efter omtryckets datum (`byggOm` i index.json),
- bilagor; för Europakonventionen tas bara den svenska översättningen med, uppdelad i
  artiklar (`art6`, `p4-art2`) med avdelningar och protokoll i sidopanelen.

## Färgschema, upphävda lagar och senaste ändringar

- **Färgschema** (Innehåll → Färgschema, eller Inställningar): Klassisk följer systemets
  ljusa och mörka läge; Oxblod och Koppar är alltid mörka. Valet sätts som `data-tema` på
  sidan och styr variablerna i `lagbok.css`, och fönstrets färger kommer från `Theme.swift`.
- **Upphävda lagar**: fälten `upphavd` och `upphnr` i Riksdagens metadata förs in som
  `upphävd`/`upphävdGenom` i index.json, både när lagfilerna byggs och vid **Uppdatera lagar och rättsfall**.
  Lagen markeras i lagkolumnen ("† Upphävd" eller "† Upphävs …"); texten behålls som den var.
- **Senaste ändringar** (klockknappen i verktygsfältet): de tio senaste ändrings-SFS:erna
  med vilka paragrafer de ändrar eller upphäver, ikraftträdande och övergångsbestämmelser,
  hämtat ur `Lag (…)`-hänvisningarna och övergångsbestämmelserna i texten. En sammanfattning
  i sak finns inte i Riksdagens data.

## Rättsfall (NJA)

Rättsfallssamlingen innehåller Högsta domstolens straffrättsliga referat i NJA från 2011 och
framåt: B-mål, och avgöranden med lagrum i appens straff- och processlagar eller i
rättegångsbalkens brottmålskapitel (19–31 och 45–51 kap.). Källan är Domstolsverkets söktjänst
för rättspraxis (`rattspraxis.etjanst.domstol.se/api/v1`). API:et är inte dokumenterat utan är
det som söksidan själv använder, så det kan ändras.

    python tools/rattsfall.py --refresh   # hämta om och bygg

- Rådatan sparas i `data/raw/rattsfall/nja.json`.
- Varje årgång blir `nja-ÅÅÅÅ.html`. Knappen **Rättsfall** överst i lagkolumnen visar alla
  avgöranden per årgång i mittkolumnen, med sökning (namn, NJA-nummer, målnummer, sökord,
  lagrum, sammanfattning) och filter på lag. "Om urvalet" förklarar urvalet ovan.
  `rattsfall.json` har söktexten och lagarna för varje avgörande.
- `rattsfall.js` säger vilka avgöranden som hör till vilken paragraf; `lagbok.js` lägger in
  noterna ("Rättsfall: NJA 2019 s. 1041 · …") under paragraferna när lagen visas. Ett lagrum
  med ett SFS-nummer som inte finns i appen (t.ex. den upphävda vapenlagen 1996:67) kopplas inte.
- **Uppdatera lagar och rättsfall** söker också nya avgöranden (`Rattsfall.swift`, samma logik
  som skriptet). Först hämtas bara det HD publicerat sedan `senastPublicerad` i `rattsfall.json`
  (minus 14 dagar), sorterat på publiceringstid; oftast är det ett enda anrop. Bara om det finns
  nya NJA-avgöranden hämtas de berörda årgångarna i sin helhet och byggs om. Äldre årgångar och
  deras noter behålls.

**Automatisk uppdatering:** appen gör samma kontroll själv, 30–180 sekunder efter start
(slumpmässigt, så att inte alla appar frågar samtidigt) och sedan varje timme om det är dags enligt
inställningen *Uppdatera automatiskt* (Av, Dagligen eller Varje vecka; förval Dagligen). Den hoppar
över kontrollen utan nät, via mobil hotspot och i Lågdataläge. Nya rättsfall och ändrade lagar märks
("Nytt", "Ändrad", "3 nya" på knappen Rättsfall) tills de har öppnats, och en macOS-notis om
nyheter kan slås på i Inställningar. Startargumentet `-autoFördröjning <sekunder>` ger en fast
fördröjning, för test.

Hänsyn till tjänsterna: lagar och rättsfall hämtas högst en gång per 30 minuter (ett nytt tryck
inom spärrtiden visar bara när det senast kontrollerades), anropen görs ett i taget med en kort
paus emellan (0,2 s mot Riksdagen, 0,3 s mot Domstolsverket), och appen anger
`User-Agent: Lagbok (macOS)`.

## Appikonen

Ikonen "Sigillet" ligger i `App/Sources/AppIcon.icon` (Icon Composer-format) och ritas av
`swift tools/ikon.swift App/Sources/AppIcon.icon`. Den har ett ljust lager (kopparskiva med
präglat §) och ett mörkt lager (bara § i koppar) för macOS mörka ikonläge. Tonat läge
härleder systemet själv. Äldre macOS får en förrenderad `AppIcon.icns` från samma fil.

## Bygga appen

Öppna `Lagbok.xcodeproj` i Xcode, eller:

```bash
xcodebuild -project Lagbok.xcodeproj -scheme Lagbok -configuration Debug -derivedDataPath build/DerivedData build
open build/DerivedData/Build/Products/Debug/Lagbok.app
```

Kortkommandon: ⌘F sök i lagen, ⌘G / ⇧⌘G nästa/föregående träff, ⌘+ / ⌘− / ⌘0 textstorlek,
⌘[ tillbaka, ⌥⌘1–9 de nio första lagarna.

### Skivavbild för utdelning

```bash
tools/dmg.sh
```

bygger en universell releaseversion (Apple Silicon och Intel) och gör `dist/Lagbok.dmg`: ett
fönster där man drar Lagbok till Program, med en bakgrund i appens stil
([tools/dmg-bakgrund.swift](tools/dmg-bakgrund.swift)) och appikonen som skivikon. Med
`--ingen-bygg` används den releaseversion som redan finns. Fönstrets utseende sätts av Finder via
AppleScript, så första gången frågar macOS om Terminalen får styra Finder.

Appen är bara ad hoc-signerad. Mottagaren godkänner den första gången under
Systeminställningar → Integritet och säkerhet → Öppna ändå.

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

**Uppdatera lagar och rättsfall** (längst ned i lagkolumnen, eller i menyn Lagbok) hämtar metadata från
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
