# Yoru 夜 – 1.14.0

Neonfényes éjszakai JDM drift játék Androidra, döntött felülnézetből, pixel art hatással.
Godot 4.5+ projekt; minden (város, autó, fények, hang) kódból épül fel.

## Mi van benne az 1.0.0-ban

- Saját kitalált 90-es évekbeli JDM fastback kupé, hátsókerékhajtás
- Fizika: Pacejka-szerű gumimodell, súlyátvitel, tapadási kör, kipörgés, kézifék, automata váltó, ellenkormányzás-segítő
- Kb. 360×360 m-es neonos városrész: utcai lámpák, kanji/katakana neonfeliratok, villogó táblák, italautomaták, parkolók parkoló autókkal, kis szentély toriival
- Az autó előtt álló épület kirajzolódó „lyukkal” átlátszóvá válik
- Gumifüst, féknyomok, alsó neonvilágítás, fényszóró-fénykúp
- Drift-pontozás szorzóval (×1…×8), ütközéskor a folyamatban lévő drift pontjai elvesznek, a rekord mentődik
- Valós idejű, szintetizált motorhang és gumicsikorgás
- Irányítás: érintőgombok, kontroller vagy billentyűzet

## Újdonságok az 1.14.0-ban

- **A város is a térképszerkesztőben:** a városi utcák (86), a Wangan-gyűrű, a belső hegyi út és a kijáratok mind a `world/map.json`-ban vannak, és a szerkesztőben ugyanúgy mozgathatók, rajzolhatók, összehúzhatók, mint a sziget útjai. Új útfajták: **Városi utca** (12 m, járdával) és **Wangan** (24 m).
- **A játék a térképből építi a várost:** járdák, sarkok, zebrák, jelzőlámpák a 3+ ágú kereszteződésekben, utcai lámpák, fekvőrendőrök; az épületek az utcák mentén és a háztömbök belsejében helyezkednek el, így átrajzolt utcákhoz is igazodnak. A forgalom és a gyalogosok az új utcákon járnak.
- **A sziget útjai rendes kereszteződéssel csatlakoznak a Wangan-gyűrűhöz** (6 helyen), a régi utólagos torkolat helyett.
- A városi kereszteződések kompaktak maradnak (legfeljebb 15 m sugár), ahogy a régi városban.

## Újdonságok az 1.13.0-ban

- **Teljesen sík sziget:** minden út és kereszteződés ugyanazon a szinten van; a part enyhén lejt a víz felé, a tenger mélyül. Nincs több lépcső, bevágás vagy meredekség-igazítás, és a szerkesztőben pontosan az látszik, ami a játékban lesz.
- **Hidak helyett kereszteződések:** ahol két út keresztezi egymást (vagy egy út önmagát), ott magától kereszteződés jön létre – a mostani térképen a 6 korábbi híd helyén. A szerkesztőben rajzolás és húzás után is azonnal.
- **Szerkesztő:** a Sziget fülön szárazföld és tenger festhető; a domborzat-ecsetek megszűntek.

## Javítások az 1.12.1-ben

- Térképszerkesztő: nem rángatózik, ha az egér egy pont fölé ér. A panel szövegei fix méretűek (nem rendezik újra az ablakot), a pontok és a kiemelés külön, kicsi rétegen frissülnek, a kurzor alatti keresés csak érdemi egérmozgásnál fut.

## Újdonságok az 1.12.0-ban

- **Összehúzással összeolvadó utak a szerkesztőben:** egy út végét (sárga négyzet) ráhúzod egy másik útra, kereszteződésre vagy útvégre, és elengedéskor automatikusan összeolvadnak. Útra húzva kereszteződés jön létre, két azonos fajtájú útvég egy úttá olvad, különböző fajtáknál kereszteződés lesz. A rózsaszín kör húzás közben mutatja, hova csatlakozik.
- **Leválasztás:** egy kereszteződésből a színes rombuszt kihúzva az útvég leválik. Ha a fő út ezután egyenesen fut át, magától újra egy darab lesz.
- **Valódi út a szerkesztőben:** ugyanaz az aszfalt és ugyanazok a kereszteződés-felületek látszanak, mint a játékban, és húzás közben újraépülnek. A játék és a szerkesztő közös kóddal építi az utakat (`scripts/road_mesh.gd`).
- **Utak és Sziget fülek** a panelen; a kurzor alatti elemet kiemeli, és alul kiírja, mi az és mit lehet vele csinálni.
- **Javítás:** a térkép-node zárolva van, így a Godot mozgató eszköze nem tudja elhúzni; a 3D nézet bal kattintásai mindig a szerkesztőhöz mennek.

## Újdonságok az 1.11.0-ban

- **Új térképszerkesztő a Godotban**, a böngészős helyett (lásd lent). A kereszteződés külön elem: ha egy utat egy másikra rajzolsz, kereszteződés jön létre, a fő út ott kettéválik.
- **Kereszteződések a pontokból:** a játék minden kereszteződést egy sík felületként épít fel a kereszteződés magasságában, lekerekített sarkokkal. A becsatlakozó utak a kör szélén érnek véget, a szalagkorlát ott megszakad. Nincs többé utólag ráragasztott torkolat.
- **A főút folyamatos marad:** ahol egy út egy kereszteződésen halad át, a két darabja egy íven megy tovább, nem törik meg.
- **Stabilabb útgörbék** (centripetális Catmull-Rom): rövid szakasznál sincs hurok vagy kiugrás.
- **A mostani térképed átalakítva:** 17 útszakasz és 9 kereszteződés. Ahol egy út nagyon lapos szögben futott be (15–37°), azt 60°-osra igazítottam, hogy rendes T-kereszteződés legyen.
- **A világot GDScript generálja** a Python helyett: a szerkesztőben gombnyomásra, a GitHubon ugyanez a kód. A kereszteződések magasságát úgy állítja be, hogy minden útszakasz a megengedett emelkedőn belül maradjon, és megméri, hogy minden kereszteződés szintben van-e.

## Javítások az 1.10.1-ben

- **Szintben lévő csatlakozások**: a mellékutak a főút szélétől 20 m-en át a főút magasságán futnak, utána emelkednek. Eddig 0,3–5,5 m-es lépcső volt a csatlakozásoknál.
- A torkolat a főút széléig ér, nem takarja el annak szélső vonalát és sávjait.
- A térképgenerátor minden buildnél megméri a csatlakozásokat, és leállítja a buildet, ha valahol 15 cm-nél nagyobb a lépcső.

## Újdonságok az 1.10.0-ban

- **Új ikon**: a GT-R szemből, neon háttérrel és piros 夜 felirattal.
- **Második fizikai mód**: „Klasszikus” (Marco Monster / spacejack carphysics2d). Váltás a jobb felső **FIZIKA** gombbal (PC-n: P). A választás mentődik.
- **Torkolatok**: a mellékút saját vonalán és magasságán szélesedik a főút felé. Lapos szögnél sincs többé lebegő ék.
- **Minimap**: látszik a sziget (zöld, hegyek, tenger).
- **Lámpák**: autópályán és a Wangan gyűrűn párban, hegyi utakon a hajtűk külső ívén, parti utakon egy oldalon. Csatlakozásoknál és más utakon nincs lámpa.
- **Útfelület**: világosabb aszfalt, folytonos szélső vonal, éjjel fénylő felfestés, és eltérő árnyalatú leállósáv az autópályán.

## Újdonságok az 1.9.0-ban

- **Útcsatlakozások**: a mellékutak a főút szélénél érnek véget, kiszélesedő, íves aszfalt torkolattal (a szigeten és a Wangan gyűrűnél is).
- **Nincs villogás**: a talaj, az utak, a kereszteződések és a felfestések között centis rétegköz van.
- **Új aszfalt**: szemcse, keréknyomok, foltozások, repedések, élénkebb felfestés. A kereszteződésekben halvány pontozott kanyarodási segédvonalak, a minimapon pedig a kereszteződések és torkolatok is látszanak.
- **Fékezés**: motorfék gázelvételkor (alacsony fokozatban erősebb), a kézifék blokkolja a hátsó kerekeket, és a driftben a lendület csak gázzal marad meg.
- **Élénkebb karosszéria**: puhább rugózás, nagyobb dőlés és bólintás, magasabb fekvőrendőrök, apró egyenetlenségek az úton és a terepen.
- **Hang**: a motorhang a fő szereplő, halkabb szívócső- és szélzaj, mélyebb turbó, és a csikorgás csak valódi csúszásnál szól.

## Újdonságok az 1.8.0-ban

- **Hidak**: ahol két út keresztezi egymást, az egyik hídon megy át a másik fölött (legalább 7,5 m szabad magasság, pillérek). A térképszerkesztőben a kék H jelre kattintva választható, melyik út menjen felül.
- **Városi kereszteződések**: a rövid utcák már nem tűnnek el, az utak pontosan csatlakoznak a kereszteződés-felülethez.
- **Domborzat**: simább rézsűk, a talaj sehol nem szúr át az úton, a hegyoldalak nem tűnnek el a kamera előtt, és ha a hegy eltakarja az autót, átlátszóvá válik.
- **Teljesítmény**: telefonon stabil 60 FPS-re zárva. Csak a közeli lámpák világítanak, rövidebb a napárnyék, a feliratok csak közelről látszanak, a távoli gyalogosok ritkábban frissülnek, és a hangeffektek előre elkészített mintákból szólnak. Az FPS-kijelzőre koppintva (vagy F3-ra) részletes mérés jelenik meg.
- **Ütközések**: nincs pattogás, falnak nyomva nem gyorsul az autó (csak felpörög a motor), súrlódáskor szikra.
- **Kenney modellek**: igazi autók a forgalomban és a parkolókban, Kenney fák, bokrok és sziklák a szigeten, üzletházak a falvakban, villanyoszlopok vezetékkel a parti utakon, útépítési szakaszok a hegyi utakon.

## Újdonságok az 1.7.0-ban

- Új, szimulációval hangolt árkád driftmodell: a kormány a forgás sebességét vezérli, ezért nincs kipörgés. A drift 30–50°-os szögben hosszan tartható, gázzal tartja a szöget, és csúszás közben megmarad a lendület. A kormány elengedésekor az autó kiegyenesedik.

## Újdonságok az 1.6.0-ban

- Árkádosabb vezetés: kb. 60%-kal erősebb motor, kisebb légellenállás, enyhébb automatikus ellenkormányzás, csak nagy szögnél beavatkozó kipörgésvédelem és driftet segítő rásegítés (csúszás közben a gáz tartja a szöget).
- Közelebbi kamera, amely sebességgel kizoomol (erősebb sebességérzet).

## Újdonságok az 1.5.0-ban

- Új vezetési hangolás (Absolute Drift jellegű): gyorsabban reagáló kormány, a hátsó kerék csúszás közben és gázadásra is tapad, így a drift gázzal tartható. Kipörgésvédelem nagy driftszögnél, és elengedett kormánynál gyorsan lecseng a forgás.

## Újdonságok az 1.4.0-ban

- **Sziget-térkép** (Forza Horizon 6 ihletésű): a város egy déli öböl partján fekszik, körülötte hegyek, egy havas csúcsú vulkán, öblök, strandok és két déli félsziget.
- **Valódi domborzat**: az utak emelkednek és lejtenek, emelkedőn lassul, lejtőn gyorsul az autó.
- **Úthálózat**: körbefutó parti autópálya, középső autópálya a hegyek között, *Yoru-san* hágó hajtűkanyarokkal a vulkánon, nyugati hegyi út, valamint a két félszigetet bejáró parti út.
- **Élet a szigeten**: erdők, rizsföldek, sziklák, kis falvak boltokkal, kilátó toriival a hágó tetején, szélerőművek és világítótorony.
- **Új autó**: alacsony poligonszámú Nissan GT-R modell, kormányzott és rugózó kerekekkel.
- **Kereszteződések**: a körök helyett rendes kereszteződés-felület, lekerekített járdasarkok, stopvonalak.
- **Rendezett utcai lámpák**: párban, egyenletes közönként.
- **Japán jelzőlámpák**: az úttest fölé nyúló karral (bal oldalon zöld, jobbra piros).
- A fák már nem kerülnek az utakra, és ha az autó a tengerbe hajt, visszakerül a legközelebbi útra.
- A térkép és a minimap a teljes szigetet mutatja.

## Újdonságok az 1.3.0-ban

- Organikus belváros: szabálytalan, kanyargós utcák, átlós utak, eltérő méretű tömbök,
  az épületek az utak mentén sorakoznak, járdákkal, zebrákkal, fekvőrendőrökkel
- R34-korszakot idéző GT kupé (szögletes karosszéria, fix fényszórók, nagy szárny, kerek hátsó lámpák)
- Motorhang valódi felvételből (soros hathengeres hurkok fordulatszám és gáz szerint keverve)
- Fix 640×360-as belső felbontás éles pixelekkel
- Nappali fehér fátyol javítva
- Térkép (M / TÉRKÉP gomb) és minitérkép a pozícióddal
- Rugózás: karosszéria bólint, dől, a kerekek követik a talajt, járdaszegély, fekvőrendőr,
  ugratók és hullámok a drift-placcon és a kikötőben, levegőben nincs tapadás

## Újdonságok az 1.2.0-ban

- Új területek: Wangan-gyűrű (körbefutó 6 sávos autópálya kapukkal), hegyi touge út hajtűkanyarokkal
  és sűrű erdővel, kikötő konténerekkel, darukkal és kikötött hajóval, drift-placc feldönthető bójákkal
  és nézőkkel, sikátorok lámpásokkal, magasvasút
- Változatos épületek: irodatornyok, panelházak erkélyekkel, üzletsorok, konbinik, benzinkutak,
  izakayák vörös lámpásokkal, játéktermek LED-falakkal, hotelek, parkolóházak, hagyományos házak
- Sokkal több japán felirat: neontáblák, kiálló függőleges táblák, tetőreklámok, animált LED-kijelzők,
  futófényes szövegek
- Fák: sakura, juhar, ginkgo, fenyő, lombos – utcai fasorok és erdők
- Élet: forgalom bal oldali közlekedéssel és lámpákkal, taxik és kisbuszok az autópályán is,
  gyalogosok (esőben esernyővel), szurkoló nézők, közlekedő vonatok, gőzölgő ramenezők

## Újdonságok az 1.1.0-ban

- Valódi dinamikus fények (utcai lámpák, neonok, automaták, fényszóró) és árnyékok, Forward+ renderer
- Napszakváltás (1 játékóra = 45 mp): napkelte, nappal, naplemente, éjszaka, mozgó nap/hold-árnyékokkal
- Véletlenszerűen váltakozó és keveredő időjárás: napos, felhős (mozgó felhőárnyékok), eső / zivatar
  villámlással, köd, szél (ferde eső, repülő levelek, hajladozó fák)
- Vizes út: sötétebb aszfalt, tócsák tükröződéssel, kisebb tapadás
- Részletes autómodell: ívelt karosszéria, felnyíló lámpák, kerek hátsó lámpák, bronz felnik, szárny, kipufogóláng
- Új motorhang: hengerenkénti égés-impulzusok, kipufogó-rezonancia, szívás, turbósípolás, lefúvató szelep,
  durrogás gázelvételnél, gumicsikorgás, szél, eső, mennydörgés

## Irányítás

| | Érintés | Kontroller | Billentyűzet |
|---|---|---|---|
| Kormány | ◀ ▶ | bal kar / D-pad | A D / ← → |
| Gáz | GÁZ | RT / A | W / ↑ |
| Fék / tolatás | FÉK (álló helyzetben tolat) | LT / X | S / ↓ |
| Kézifék | KÉZIFÉK | B / RB | Space |
| Vissza az útra | ÚJRA | Y / Back | R |
| Térkép | TÉRKÉP | Start | M |
| +1 óra (teszt) | – | – | T |
| Következő időjárás (teszt) | – | – | Y |

Ha kontroller csatlakozik, az érintőgombok eltűnnek.

## APK készítése (Windows)

1. Töltsd le a **Godot 4.5+** standard (nem .NET) verzióját: godotengine.org
2. Godot → **Import** → válaszd ki ezt a mappát (`project.godot`).
3. **Editor → Manage Export Templates → Download and Install**.
4. **Editor → Editor Settings → Export → Android**:
   - Java SDK Path: `C:\Program Files\Android\Android Studio\jbr`
   - Android SDK Path: `%LOCALAPPDATA%\Android\Sdk`
5. **Project → Export → Add… → Android**:
   - Version → Code: `1`, Name: `1.0.0`
   - Package → Unique Name: pl. `com.prophet1218.yoru`
6. **Export Project…** → `Yoru.apk` → telepítés a telefonra.

PC-n F5-tel azonnal kipróbálható billentyűzettel vagy kontrollerrel.

## Hangolás

- Pixelméret: `scripts/main.gd` → `PIXEL_SCALE` (2 = finomabb, 3 = durvább pixelek)
- Kamera szöge: `CAM_PITCH`, `CAM_YAW`
- Autó: `scripts/car.gd` konstansai (tapadás `MU_FRONT/MU_REAR`, kézifék `HANDBRAKE_GRIP`, kormány-segítés `STEER_ASSIST`)

## Automatikus APK (GitHub Actions)

Minden `main`-re küldött commit után a GitHub lefordítja a játékot, és az APK
a **Releases** oldalon jelenik meg (`Yoru-<verzió>.apk`). Az aláíró kulcs a
`ci/yoru.keystore` (személyes használatra, így minden build frissítésként
települ a korábbira).

## Térképszerkesztő (Godot)

1. Nyisd meg a projektet a Godotban. A jobb oldalon megjelenik a **Yoru térkép** panel. Ha nem látod: *Projekt → Projektbeállítások → Bővítmények*, ott kapcsold be a „Yoru térképszerkesztő”-t.
2. Kattints a **Térkép megnyitása** gombra (vagy nyisd meg az `editor/terkepszerkeszto.tscn` jelenetet). Kamera: jobb egérgomb + WASD, görgő = zoom, felülnézet: Num 7.
3. Eszközök:
   - **Összehúzás:** egy út végét (sárga négyzet) húzd rá egy másik útra, kereszteződésre vagy útvégre: elengedéskor összeolvadnak. Kereszteződésből a színes rombuszt kihúzva leválik.
   - **Út rajzolása:** kattints pontonként. Ha egy meglévő útra vagy kereszteződésre kattintasz, oda csatlakozik (kereszteződés jön létre), és az út kész. Enter = kész szabad véggel, Esc = mégse. Az útfajtát (autópálya / hegyi / parti) a listából választod.
   - **Kijelölés / mozgatás:** húzd a töréspontokat (fehér) és a kereszteződéseket (zöld). Dupla klikk egy úton = új töréspont, Delete = törlés. Kijelölt kereszteződésnél a sugár állítható (0 = automatikus).
   - **Sziget:** szárazföld és tenger festése; az ecset mérete és erőssége csúszkával állítható. A sziget sík, ahol két út keresztezi egymást, ott magától kereszteződés lesz.
   - **Visszavonás / Újra** (Ctrl+Z / Ctrl+Y a 3D nézetben).
4. **Világ generálása:** elmenti a `world/map.json`-t, és legenerálja belőle a játék világát. A panelen látod, hogy minden kereszteződés szintben van-e. Utána F5.
5. Commit és push a GitHub Desktoppal. A GitHub ugyanígy legenerálja a világot, és elkészíti az APK-t.

## Források

- Kenney asset csomagok (Car Kit, Nature Kit, City Kit Roads, City Kit Commercial) – [kenney.nl](https://kenney.nl), CC0
- Klasszikus fizikai mód: [spacejack/carphysics2d](https://github.com/spacejack/carphysics2d) (Mike Linkovich, MIT), Marco Monster „Car Physics for Games” írása alapján
- Autómodell: ["Nissan GTR"](https://sketchfab.com) – David Sirera, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
- A sziget a `world/map.json`-ból készül (térképszerkesztő: `addons/yoru_map`, generálás: `scripts/world_bake.gd`).
