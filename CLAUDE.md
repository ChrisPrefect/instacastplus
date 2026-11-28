# CLAUDE.md — InstacastPlus

Podcast-App für iOS, Mac Catalyst und watchOS in ObjC/Swift, v3.2, Deployment-Target iOS 17. Bundle `com.iteconomy.instacastplus`, Team `L95F4M2LHG`, App Store ID `6472283494`.

Diese Datei enthält nur Dinge, die man dem Code NICHT ansieht: Fallen, die schon einmal etwas kaputtgemacht haben, und Entscheide, die bewusst so gefallen sind. Alles andere steht im Code.

## Grundregeln

- **Nur der Stand auf der lokalen Platte zählt**, inklusive uncommitteter und ungetrackter Dateien. Git und GitHub sind Backup und niemals ein Beleg dafür, welcher Code in einem Build steckt.
- **Chris arbeitet parallel am selben Repo**, auch an pbxproj, Info.plists und Build-Nummer. Jede Datei deshalb unmittelbar vor der Analyse und nochmals vor der Änderung neu einlesen. Fremde Änderungen im Working Tree nie zurückdrehen, nur benennen.
- Vor einem Archiv den Plattenstand inventarisieren und nach dem Archiv vor dem Upload erneut prüfen. Hat sich etwas geändert, ist das Archiv veraltet und muss neu gebaut werden.
- Erst messen, dann fixen: Ablauf selbst reproduzieren, vorhandene Logs auswerten und bei Bedarf gezielt instrumentieren. Chris nur für tatsächlich unzugängliche Geräte oder Eingaben einbeziehen. Keine Vermutungs-Fixes, keine Workarounds, keine `dispatch_after`-Kaschierung, und niemals Daten oder Verhalten umbiegen, damit ein Symptom verschwindet.
- **Bestätigte auftragsbezogene Probleme beheben und prüfen, nicht nur berichten.** Auch die Frage nach weiteren Fehlern setzt den laufenden Reparaturauftrag fort. Die Abschlussregel in `AGENTS.md` gilt ebenso für Folgefehler, delegierte Reviews und lange Aufgaben; notwendige ausführbare Prüfungen selbst erledigen.
- **Dranbleiben bis zum Ergebnis.** Keine Rückfragen, kein Stoppen und keine Aufgabenrückgabe, solange noch ein autorisierter Diagnose-, Reparatur- oder Prüfweg existiert. Nach einem Fehlschlag den Stand sichern und den nächsten belegten Weg ausführen.
- **Blockade vollständig beweisen.** Vor einer Blockademeldung alle verfügbaren Werkzeuge, Logs, Datenquellen, Schnittstellen, UI- und privilegierten Wege sowie sinnvolle Alternativen tatsächlich ausschöpfen. Erst eine konkrete externe Grenze mit reproduzierbarem Fehler und exakt benannter unverzichtbarer fehlender Eingabe beendet den Auftrag als blockiert.
- **Lösungen statt Erklärungen liefern.** Keine Befundlisten, Pläne, Statusdiskussionen oder Angebote als Ersatz für behobenes und real geprüftes Verhalten. Zwischenstände kurz und handlungsbezogen halten.
- Nichts eigenmächtig umbauen, was über den Auftrag hinausgeht; bei Unklarheit nachfragen.
- Eine scheinbar tote Datei vor dem Löschen repo-weit prüfen. Die Regressionstests in `Tools/` pinnen Dateien, die im App-Code unreferenziert aussehen (z.B. `Resources-iPad/`, `InstacastMac.entitlements`).
- Builds und Simulatoren sind jederzeit ohne Rückfrage erlaubt; bei kleinen Änderungen trotzdem lieber gezielt testen als voll bauen.
- **Chris' Arbeits-iPhone ist kein Testgerät.** Ein Auftrag für Code- oder UI-Änderungen erlaubt dort keine Installationen, Appstarts, Instrumentierung oder Testbereinigung. Physische Gerätetests brauchen einen ausdrücklichen Auftrag für genau diesen Test; standardmäßig ausschließlich Simulatoren verwenden. Eine beauftragte Datenwiederherstellung erlaubt nur die dafür notwendigen Wiederherstellungsschritte, keine weiteren Tests oder Testinstallationen.
- **Produktive App-Container niemals mit `devicectl ... copy to --remove-existing-content` bearbeiten.** Dieser Bereinigungsweg hat am 23.11.2026 Instacast-Daten auf dem Arbeits-iPhone gelöscht. Vor jeder autorisierten Zustandswiederherstellung vorhandene Daten unverändert sichern und die Sicherung prüfen; ausschließlich einzeln benannte Dateien übertragen, keine Container- oder Verzeichnisbereinigung. Wiederherstellungskopien mit Audiodateien dauerhaft außerhalb von `build/` erhalten. XML-Exporte enthalten keine Audiodateien.

## Build

`Instacast` startet den Debug-Build für iPhone, iPad und Mac Catalyst ohne automatischen LLDB-Attach. Für Breakpoints und Variableninspektion beim Start dient `Instacast - LLDB` mit demselben Target und derselben Build-Konfiguration. Weitere Schemes sind `InstacastWatch`, `InstacastWidgets` und `InstacastWatchWidgets`. Ein Scheme „Instacast HD" oder „InstacastMac" existiert nicht.

```bash
xcodebuild -project Instacast.xcodeproj -scheme Instacast build
xcodebuild -project Instacast.xcodeproj -scheme Instacast -destination 'platform=macOS,variant=Mac Catalyst' build
xcodebuild -project Instacast.xcodeproj -scheme InstacastWatch -destination 'generic/platform=watchOS' build
```

Testauswahl und Nachweise richten sich nach `AGENTS.md`, Abschnitt „Build And Test Policy“. Es gibt kein XCTest-Scheme; isolierte Laufzeit- und Artefaktprüfungen in `Tools/` ersetzen keinen E2E-Nachweis.

Der Mac-Build ist **Mac Catalyst** (`TARGET_OS_MACCATALYST` = 1), nicht „Designed for iPad".

Die iOS-App nie mit `CODE_SIGNING_ALLOWED=NO` für den Simulator bauen: Das entfernt alle Entitlements, `CKContainer.init` trapt dann beim Launch und die App Group fehlt.

**Simulator-Runtimes vor Tests zentral prüfen.** iOS 27.3 (`24C5037i`) erzeugte auf diesem Mac wiederholte `identityservicesd`-Abstürze schon vor dem Appstart. Diese Runtime wurde am 28.11.2026 aus der aktiven CoreSimulator-Installation entfernt und mit geprüftem SHA-256 unter `~/Library/Application Support/prefect-preferences/SimulatorRuntimeQuarantine/24C5037i/` gesichert; vorhandene Simulator-Daten bleiben erhalten. Nicht für gewöhnliche Tests erneut installieren. Vor Simulator-Tests `python3 Tools/simulator_runtime_policy_test.py --evidence build/Verification/runtime-policy` ausführen; danach eine zur Xcode-SDK-Version und zum Gerät passende verfügbare Runtime wählen, keine automatische Auswahl der höchsten Versionsnummer. Neue Testgeräte beziehungsweise neue Runtime-Versionen vor längeren Läufen mit `Tools/simulator_runtime_health_test.py` prüfen. Ein grüner App-Test bei abstürzenden Simulatordiensten gilt nicht als erfolgreiche Testumgebung.

**Duo-Drehungen auch am Device-Hub-Rahmen prüfen.** Am 09.11.2026 zeigte Device Hub 27.2 nach Drehen und Falten auch den Homescreen und Apples Einstellungen kopfstehend, während der direkte Framebuffer-Screenshot aufrecht war. `Device > Orientation > Portrait` stellte die Vorschau wieder her; danach Innen-/Außenwechsel erneut prüfen. Eine zusätzliche App-Freigabe von `PortraitUpsideDown` änderte den Fehler nicht. Keine App-Rotation gegen einen verdrehten Simulatorrahmen erzwingen. `UIDevice.orientation` und die Szenenausrichtung haben innen zudem unterschiedliche Bezugsachsen.

**Transkriptions-Testbuilds auf Chris' iPhone brauchen auch bei Release die explizite Freigabe.** Ein normaler Release-Build blendet Transkriptions-Einstellungen und Aktionen absichtlich aus. Beim Testbuild `-configuration Release 'GCC_PREPROCESSOR_DEFINITIONS=$(inherited) IC_TRANSCRIPTION_TESTFLIGHT_BUILD=1'` übergeben; die öffentlichen Release-Defaults unverändert lassen. Vor der Installation das tatsächliche optimierte iPhone-Bundle prüfen: `python3 Tools/transcription_build_availability_regression_test.py <InstacastPlus.app> --expected enabled`. Bei einem öffentlichen Release lautet die Erwartung `--expected disabled`. Ein erfolgreicher Build oder vorhandene Settings-Quelldateien belegen die Freigabe nicht.

## TestFlight

ASC API Key `7QUKV6MHZ2`, Issuer `69a6de70-cba8-47e3-e053-5b8c7c11a4d1`, Datei `/Users/prefect/Developer/AuthKey_7QUKV6MHZ2.p8`.

```bash
agvtool new-version -all <build>
xcodebuild -project Instacast.xcodeproj -scheme Instacast -configuration Release -destination 'generic/platform=iOS' -archivePath build/TestFlight/InstacastPlus-<v>-<b>.xcarchive -allowProvisioningUpdates archive
xcodebuild -exportArchive -archivePath build/TestFlight/InstacastPlus-<v>-<b>.xcarchive -exportOptionsPlist build/TestFlight/ExportOptionsUpload.plist -allowProvisioningUpdates
```

**CloudKit vor Routine-Uploads lokal vergleichen (Vorgabe 09.11.2026).** Der bestätigte Schema-Stand vom 02.11.2026 liegt dauerhaft in `Tools/CloudKit/production-schema.ckdb`. `source-baseline.json` hält den Hash dieses Snapshots und die zuletzt lokal geprüften CloudKit-Quellen fest:

```bash
python3 Tools/cloudkit_local_schema.py
```

Bei unveränderten Quellen direkt weiter releasen. Für Routine-Uploads keine CloudKit-Anmeldung, SMS-Abfrage oder Live-Exporte verlangen. Bei geänderten Quellen lokal prüfen, ob Record-Typen, Felder oder Indizes betroffen sind; bei unverändertem Schema die geprüften Quellstände mit `python3 Tools/cloudkit_local_schema.py --record-reviewed-sources` übernehmen. Der gespeicherte Stand ist ein historischer Snapshot, keine aktuelle Remote-Verifikation. Echte Schema-Änderungen gesondert behandeln und den Produktionssnapshot erst nach bestätigtem Deployment aktualisieren. Debug ergänzt Development automatisch; fehlende Production-Typen können den Sync mit `CKError 12` stoppen.

Bei Änderungen an Watch, Playback, Downloads oder Info.plists immer das **Archiv** prüfen statt der Source-Plist — Xcode verändert eingebettete Bundles beim Processing:

```bash
plutil -p <archive>/Products/Applications/InstacastPlus.app/Watch/InstacastWatch.app/Info.plist   # UIBackgroundModes = (audio)
```

`What to Test` selbst auf Deutsch schreiben, Tester benachrichtigen. Build `3.4 (10)` ist seit 23.05.2026 extern freigegeben und darf nicht erneut freigegeben werden.

**Signing (Stand 04.09.2026):** Die alten Certs `PR86VDJCFA` (Distribution) und `7S8JJ2YT5H` (Development) laufen am 03.10.2026 ab. Die Nachfolger `S8VYW5G5P4` und `VPRJ8FVF28` sind angelegt und bis 03.09.2027 gültig, die neuen App-Store-Profile liegen als `build/TestFlight/*_2026-09-04.mobileprovision`. Drei Dinge, die dabei nicht offensichtlich waren:

- Ein Profil enthält seine Zertifikate unveränderlich. Ein ablaufendes Cert erzwingt deshalb immer auch neue Profile, nicht nur ein neues Cert. Enthält ein Profil mehrere Certs, erbt es das spätere Ablaufdatum.
- Ein `signingCertificate`-Eintrag in einer ExportOptions-Plist überlebt keinen Zertifikatswechsel. Entweder aktuellen SHA1 eintragen oder `signingStyle = automatic` verwenden (`build/TestFlight/ExportOptionsUpload-manual.plist`).
- Per API erzeugte Certs laufen auf die Identität des API-Keys (`Apple Development: Created via API (7QUKV6MHZ2)`). Xcode bevorzugt sie bei automatischem Signing, und danach muss jedes von Xcode verwaltete Profil einmal mit `-allowProvisioningUpdates` aufgefrischt werden, sonst bricht der Build mit „doesn't include signing certificate".

**M2-Mac (Stand 09.11.2026):** Cloud Signing ist für den Account nicht freigegeben. Für Exporte deshalb `build/TestFlight/ExportOptionsUpload-manual.plist` verwenden: Zertifikat `2PHTWBB7V2` (bis 02.11.2027) und vier Profile `… App Store M2 2026-11-02`, einschließlich Siri und Group Activities. Die Distributionsidentität liegt inzwischen im Anmeldeschlüsselbund (`security find-identity -v -p codesigning`); die frühere separate Signier-Keychain wurde entfernt. Geschützte Sicherungen liegen unter `~/.appstoreconnect/signing/2026-11-02/`; private Schlüssel und Passwortdateien niemals ausgeben. Das ältere Distributionszertifikat wurde nicht widerrufen.

## Fallen im Kern

**Singletons ohne `dispatch_once`.** `DMANAGER`, CacheManager und SubscriptionManager verwenden bewusst getrenntes `alloc` und `init`, weil `init` rekursiv über `DMANAGER` zurückgreift und `dispatch_once` dabei deadlockt. Nie auf `dispatch_once` umstellen.

**Core Data ist Main-Thread-gebunden.** `DMANAGER.objectContext` läuft auf der Main Queue; Parser-Callbacks kommen auf `parserQueue` und müssen hoppen. NSManagedObject-Subklassen haben `NS_REQUIRES_PROPERTY_DEFINITIONS`: nicht modellierte Properties brauchen ein explizites `@synthesize`, sonst fehlen die Accessoren zur Laufzeit — der Compiler warnt nur, der Build bleibt grün.

**`CDEpisode.downloaded` ist transient** und existiert nicht als Spalte im Store. SQL-Prädikate darauf matchen nie; Listen filtern stattdessen über `objectHash IN cachedEpisodes`.

**Eine neu eingefügte `CDEpisode` ist laut Modell-Default schon `consumed = YES`.** Nur der Feed-Parser setzt bei neuen Folgen NO. Testfixtures, die Folgen direkt anlegen, müssen NO selbst setzen; sonst besteht jede Prüfung „am Ende als gehört markiert“ ohne Wirkung (am 20.11.2026 in der Pausen-E2E so gefunden).

**Änderungs-Dictionaries synchron lesen.** `changedValuesForCurrentEvent` muss direkt in der Notification ausgewertet werden; in einem async-Block ist es leer. Das betrifft sowohl den iCloud-Observer als auch den Widget-Export.

## Playback

**Der System-Lautstärkeregler lässt sich nicht im Simulator prüfen.** `MPVolumeView` unterstützt dort keine Lautstärkeregelung und enthielt unter iOS 27.2 keinen `UISlider`. Sichtbarkeit und echte Drag-Bedienung zusätzlich mit einer realen Audioroute prüfen; der Catalyst-Lauf vom 09.11.2026 deckt beides ab. [Apple-Dokumentation](https://developer.apple.com/documentation/mediaplayer/mpvolumeview).

**Ein quadratischer Button beweist keine unverzerrte Grafik.** `gobackward`/`goforward` wurden bereits beim Zeichnen in das quadratische Skip-Bitmap um etwa 10 Prozent verbreitert; ein späteres Aspect-Fit der Image-View erkennt oder repariert das nicht. `moon.zzz` wurde erst im quadratischen `PlayerTimerButton.imageRectForContentRect:` um etwa 16 Prozent verbreitert. Beide Stufen proportional zeichnen und im E2E zusätzlich die Alpha-Ausdehnung des echten Skip-Bitmaps mit dem nativen SF-Symbol vergleichen.

**Die Player-Buttonreihenfolge nicht aus aktuellen Frames ableiten.** Beim Verkleinern eines Catalyst-Fensters verschob Autoresizing die Buttons unterschiedlich; das Sortieren nach x vertauschte Geschwindigkeit und Lesezeichen dauerhaft. Die fachliche Reihenfolge bleibt Route/Transkript, Geschwindigkeit, Sleeptimer, Lesezeichen. Im E2E auch den Wechsel groß → Minimum → groß prüfen.

**Der Duo-Player kann beim Scrollen seine Navigationsleiste umordnen.** Beim Chevron-Tap änderte sich der Ursprung der Info-View von y=58 auf y=0 und der Cover-Header wurde 58 Punkte höher. Das Scrollziel deshalb während dieser echten Größenänderung nachführen. Beim Falten begrenzt UIKit den alten Offset schon vor dem nächsten Layout: Eine zuvor am oberen Rand geöffnete Liste über die koordinierte Größenänderung verankern, beim manuellen Ziehen freigeben. Im E2E nicht nur einen positiven Offset prüfen: Die Kapitelüberschrift muss den nutzbaren oberen Rand erreichen; anschließend muss man wieder zum Cover scrollen können. Abschnittsköpfe in den Bounds ihrer bereits seitlich eingerückten `contentView` anordnen, sonst liegen „Bearbeiten“ und „Fertig“ hinter den Duo-Systembuttons.

**`episode.duration` ist die gemessene Mediendauer, nicht `itunes:duration`** (Entscheid 02.09.). Bei Feeds mit dynamischer Werbung ist die Datei länger als die Feed-Angabe. Die Folge war: Restzeit 0, Neustart bei 0:00, aber `consumed == NO` — die Folge klebte für immer in „Ungespielt". Der Player schreibt die Dauer bei `AVPlayerItemStatusReadyToPlay` diff-gated, und der Feed-Merge setzt `itunes:duration` nur noch, solange `lastPlayed == nil` ist. Die Dauer ist nicht Teil des iCloud-Payloads. Bewusste Folge: Bei einer schon geöffneten Folge wird eine spätere Feed-Korrektur ignoriert.

**Kapitel-Kaskade:** generierte Kapitel vor eingebetteten vor Feed-Kapiteln (`CDChapter`/Podlove). Ohne den Feed-Fallback zeigt die Player-UI Kapitel an (sie liest `episode.sortedChapters`), während Kapitelende-Skip und Auto-Skip leer laufen, weil `PlaybackManager.chapters` weniger als zwei Einträge hat. Der CDChapter-Snapshot muss vor dem asynchronen Parser-Callback gebaut werden.

**Der Arm für die Quell-Liste muss immer konsumiert werden.** `notePlaybackSourceEpisodeList:` wird vor der Player-Präsentation gesetzt, aber nur in `AudioSession._playEpisode:` verbraucht. Tippt man Play auf einer bereits geladenen Episode, läuft die Präsentation über den reinen `[pman play]`-Zweig, der Arm überlebt und wird auf die nächste irgendwo gestartete Episode angewendet — die Liste klebte dauerhaft. Die Präsentation ruft deshalb immer `applyPendingPlaybackSourceToCurrentEpisode`.

**`AVRoutePickerView` skaliert seinen Glyph mit den eigenen Bounds** (etwa `0.83 × Bounds − 17`, unterhalb ~42 pt auf ~18 pt geklemmt) und bietet keine Bild-API. Deshalb ist `ICVolumeView` ein `UIView`-Container, der den Picker mittig auf 50 pt legt und `hitTest:` auf den vollen 84-pt-Slot durchreicht. Icon-Grössen in solchen Fällen im Simulator ausmessen statt schätzen.

## Sprechpausen kürzen (Entscheid 20.11.2026)

- **Die eigene Engine wird nur geöffnet, wenn die Funktion aktiv ist.** `ICSilenceTrimPlayer` (`Classes/SilenceTrim/`) ersetzt AVPlayer beim Öffnen nur, wenn alle Bedingungen gelten: `PlayerSilenceTrimEnabled` ist an, die Stufe des Podcasts beziehungsweise die globale Stufe ist > 0, die Datei liegt lokal vor oder läuft über den Stream-Cache, es läuft keine SharePlay-Sitzung, und es ist kein Video. In allen anderen Fällen ist `silenceTrimPlayer` nil, und jede Methode im PlaybackManager nimmt ihren unveränderten AVPlayer-Pfad. Den alten Pfad nicht für die Engine umbauen; neue Logik gehört in den Abschnitt „Silence trim engine“.
- **Nach aussen gilt nur die Quellzeit.** Der Synchronizer läuft auf einer gekürzten Ausgabe-Zeitachse. `currentTime`, Positionen, Kapitel, Skip-Marker und der Sperrbildschirm verwenden die Zeit der Datei. Die Synchronizer-Zeit nie direkt verwenden.
- **Umschalten während der Wiedergabe öffnet die Folge nie neu (Vorgabe 22.11.2026).** Das Neuöffnen setzte den Ton 70 bis 120 ms aus, zeigte bis 0,5 s lang 0:00, verwarf Kapitel und Kapitelbilder (das Bild sprang zum Folgenbild und zurück) und meldete „Folge gewechselt“ an Player, Widgets, CarPlay und Smarthome.
  - Aus: Die laufende Engine reicht das Audio ungekürzt durch (Stufe `.off`, Pausenfaktor 1, sample-genau das Original). Erst die nächste geöffnete Folge spielt wieder mit AVPlayer.
  - Pausen erkennen: Die Engine tauscht ihren Kompressor in der nächsten stillen gekürzten Pause, wie beim Wechsel auf den präzisen Decoder. Sofort am eingereihten Ende klickte es ohne präzisen Decoder (ATP 717: Sprung ×5,1 bei −13 dB).
  - Ein, solange AVPlayer spielt (auch „Download fertig“): Die Engine wird neben AVPlayer vorbereitet, sucht eine stille Stelle (±60 ms still, `findSilentPoint`) und übernimmt genau dort (`_silenceTrimBeginHandoverWithReason:`). Ihr Audio setzt etwa 80 ms später ein; das verlängert nur diese Pause. Seek, Schliessen oder ein Engine-Fehler brechen die Übergabe ab, AVPlayer spielt weiter.
  - Geprüft im Deep-E2E W (mit einer Datei mit Kapitelbildern) und in der Glitch-Probe, Lauf 7.
- **Engine-Wechsel mit Neuöffnen laufen über `openWithEpisode:at:autostart:` an der aktuellen Position.** Auslöser nur noch SharePlay-Aktivität und Engine-Fehler. Nach einem Fehler bleibt die Folge bis zur nächsten expliziten Einstellungsänderung bei AVPlayer (`silenceTrimRefusedEpisodeHash`). Verliert die Engine nur den Stream (`streamErrorCode`), streamt AVPlayer weiter, und die fertige Datei läuft wieder über die Engine (`silenceTrimStreamFailedEpisodeHash`).
- **Der Fallback ist immer „Kürzung aus“, nie „Stream spielt nicht“ (Vorgabe 21.11.2026).** Jeder Engine-Fehler übergibt an AVPlayer an derselben Position; was lief, läuft weiter. Das gilt auch für einen Stream, der sich nicht öffnen lässt (`streamErrorCode` statt „Datei nicht unterstützt“). Das Menü zeigt dann „Für diesen Stream ausgeschaltet“. Die eigene Quelle fragt eine abgerissene Verbindung zweimal neu an, bevor die Engine aufgibt. Geprüft im Deep-E2E S9 bis S11.
- **Streams liest die Engine über einen Resource-Loader** (Entscheid 21.11.2026, Messwerte in `Tools/SilenceTrim/README.md`), denn AVAssetReader lehnt HTTP-URLs ab. Mit „Beim Streamen laden“ ist das der Stream-Cache, ohne die eigene `ICSilenceTrimHTTPSource` mit einer temporären Datei, die beim Schliessen gelöscht wird. Ist die Datei vollständig (Stream-Cache oder separater Download), liest die Engine ab der nächsten stillen Pause die Datei, ohne Engine-Wechsel. Vier Fallen:
  - `cancelReading` nie aus einem anderen Thread aufrufen, solange `copyNextSampleBuffer` wartet. Das stürzte ab. Der Reader gehört seiner `DecodeFeed`-Queue.
  - Die wartenden Anfragen eines ersetzten Readers zieht `StreamRequestTracker` zurück (`abandonLoadingRequests:`, beide Quellen). Bleiben sie liegen, startet der Stream-Cache den Download bei jedem Paket neu, weil er jede wartende Anfrage priorisiert.
  - Der Synchronizer läuft ohne Audio weiter, auch mit `delaysRateChangeUntilHasSufficientMediaData`. Die Uhr hält deshalb die Engine an (`clockHeld`), nach jedem Seek und bei Datenmangel.
  - AVFoundation bricht eine Loader-Anfrage nach etwa 9 s ohne Daten ab; die Engine startet den Decoder dann am eingereihten Ende neu, höchstens dreimal.
  - Ohne Stream-Cache ist `mediaAsset` (Kapitel, Artwork) das Metadaten-Asset der eigenen Quelle (`makeMetadataAsset`). Als eigenes HTTP-Asset holte es den Dateianfang ein zweites Mal (655 KB). Jedes Byte geht einmal über das Netz; Messung im Deep-E2E T.
- **AirPlay und Routenwechsel leeren den Renderer automatisch** (`AVSampleBufferAudioRendererWasFlushedAutomatically`). Die Ausgabe muss dann ab der Flush-Zeit neu dekodiert werden. Ein Stufenwechsel ersetzt bereits eingereihtes Audio erst ab der nächsten Pause, damit nie mitten in Sprache geschnitten wird. Lokal verweigert der Renderer diesen Teil-Flush immer, weil er die rund 1,5 s schon übernommen hat. Die neue Stufe greift dann nach dem eingereihten Audio; das ist erwartet und kein Fehler.
- **Neustarts müssen sample-genau fortsetzen** (gemessen 20.11.2026):
  - AVAssetReader dekodiert nach einem Start mitten in einer MP3 die ersten bis zu 60 ms falsch. Deshalb 0,2 s Vorlauf dekodieren und verwerfen.
  - Ohne `AVURLAssetPreferPreciseDurationAndTimingKey` liegt der Start bis zu ein MP3-Frame (1152 Samples) daneben. Der präzise Scan kostet 0,5 bis 2,8 s. Deshalb startet die Wiedergabe sofort mit dem normalen Asset und wechselt in der nächsten gekürzten Pause auf das präzise.
  - Fortsetzende Neustarts laufen „primed“ ohne Einblendung; nur ein Seek blendet ein.
  - Die Quellposition eines Neustarts ist der Hop-Start plus Versatz, nie die interpolierte Anzeigezeit. Diese übersprang im letzten Hop vor einer Pause bis zu mehrere Millisekunden und rundete über Sekunden um ein Sample daneben.
- **Play und Pause setzen die Synchronizer-Rate synchron** (unter `clockLock`), sonst läuft die Position nach `pause()` noch bis zu 3 ms weiter. Ein Seek liest die Zielrate erst beim Ausführen.
- **Einstellungen von aussen wirken sofort auf die laufende Folge.** iCloud-Sync und Backup-Import schreiben nur UserDefaults beziehungsweise `CDFeedProperty`. Der PlaybackManager beobachtet deshalb `PlayerSilenceTrimEnabled`, `PlayerSilenceTrimLevel` und die Feed-Property des spielenden Podcasts und wendet die Änderung koalesziert an.
- **„gespart“ zählt pro Folge, nicht pro Engine.** Jede Engine-Instanz beginnt bei 0 (Ein-/Ausschalten, fertiger Download, Fehler). Der PlaybackManager trägt die Summe deshalb für die spielende Folge weiter (`silenceTrimSavedTime`). Am 21.11.2026 zeigte das Menü nach Aus- und Einschalten nur noch 2 s, und die Funktion wirkte deshalb kaputt.
- **Pause heisst „keine Sprache“, nicht „leise“ (Vorgabe 21.11.2026).** „Pausen erkennen“ (`PlayerSilenceTrimDetection`, Standard 1) wählt zwischen Silero VAD (`ICSileroVAD.swift`) und der reinen Pegelerkennung (0), die als Option bleibt.
  - Silero erkennt ganze Äusserungen und überbrückt Wortlücken; es entscheidet deshalb nur über Geräusche zwischen zwei stillen Stellen. Wortgrenzen kommen weiter aus der Pegelerkennung. Silero nie die Grenzen setzen lassen, sonst verlieren Wortanfänge ihre Schutzzone.
  - Die Pegel-Schwellen nicht verschieben, um mehr Atmer zu erwischen. Dafür bräuchte es einen Atem-Klassifikator.
  - Messwerte, Musik-Regel (−15 dB) und Prüfungen stehen in `Tools/SilenceTrim/README.md`. Apples `SpeechDetector` lieferte keine Ergebnisse.
- **Der Wechsel auf den präzisen Decoder geschieht nur in echter Stille** (`nextHopIsSilentPause`), nicht in jeder gekürzten Pause. Mit Silero kann eine gekürzte Pause ein Geräusch enthalten, und ein MP3-Frame Versatz war dort hörbar.
- **Die Stufenwerte sind gemessen, nicht geschätzt.** Vor jeder Änderung an Algorithmus oder Werten `Tools/SilenceTrim/silence_trim_analyze --verify` auf mehreren ganzen Folgen laufen lassen (siehe `Tools/SilenceTrim/README.md`). Sprache muss sample-genau unverändert bleiben.
- Prüfungen (Befehle in `Tools/SilenceTrim/README.md`):
  - E2E: `Tools/silence_trim_simulator_test.py`.
  - Tiefen-E2E: `Tools/silence_trim_deep_simulator_test.py`, für Pause in Pausen, Stream und Download parallel, Einstellungen von aussen, Backup und echte UI-Taps.
  - Glitch-Probe: `Tools/SilenceTrim/silence_trim_glitch_probe.swift`. Sie vergleicht das tatsächlich eingereihte Audio sample-genau mit der Offline-Referenz, mit `SILENCE_TRIM_STREAM=<Bytes/s>` auch als Stream, einschliesslich eines Streams unter der Bitrate. Die Prüfungen hängen vom Timing ab; nach Änderungen an der Engine mehrere Läufe machen (am 21.11.2026 fiel ein Fehler erst in 1 von 4 Läufen auf).
  - Den Simulator nur ohne iCloud-Konto verwenden, weil die Tests Podcasts anlegen. Den Sync-Anteil decken die Tests über dieselben Schreibwege ab, die der Sync-Apply verwendet.

## Listen und Swipe

**Es gibt nur ein Swipe-System:** UIKits `UISwipeActionsConfiguration`. Der Legacy-Pan in `EpisodesTableViewCell` ist über `cell.usesNativeSwipeActions = YES` abgeschaltet, das in jedem `cellForRow` gesetzt werden muss — sonst kollidiert er mit UIKit.

**Während eine Swipe-Aktion offen ist, gehört das Zell-Layout UIKit.** Jedes `reloadData` und jeder Durchlauf über `visibleCells` reisst die Geste mitten im Ziehen ab. Alle Episodenlisten setzen deshalb in `willBeginEditingRowAtIndexPath:` ein Gate, sammeln die stärkste Aktualisierung und spielen sie in `didEndEditingRowAtIndexPath:` nach; die Action-Handler geben das Gate zusätzlich explizit frei, weil UIKit `didEndEditing` nicht zuverlässig vorher liefert.

**Die iOS-26-Geste `interactiveContentPopGestureRecognizer` kollidiert mit Zell-Swipes** und poppt die ganze View statt die Row-Action zu zeigen. Auf Episodenlisten in `viewWillAppear` deaktivieren und in `viewWillDisappear` wieder aktivieren; Edge-Swipe (`interactivePopGestureRecognizer`) und Back-Button bleiben unangetastet.

**Die Liste sprang beim Refresh an den Anfang.** `updateEpisodes` darf die sichtbare paginierte Tabelle nicht leeren: UIKit klemmt sonst den Offset auf 0. Ein Refresh lädt deshalb einen separaten Ersatz in Hintergrund-Batches und übernimmt ihn erst mit genügend Zeilen für die aktuell sichtbare Episode und den bisherigen nachfolgenden Bereich. Beim Austausch werden Episode und relativer Bildschirmabstand erhalten; ein gespeicherter Pixeloffset reicht bei neuen Folgen oberhalb nicht. Während Scrollen, Swipe oder Kontextmenü bleibt der sichtbare Stand erhalten; die Übernahme prüft den Interaktionszustand erneut. Lokale Zeilenaktionen müssen einen laufenden Ersatz invalidieren, sonst erscheinen entfernte Folgen kurz wieder. E2E: `Tools/list_refresh_scroll_simulator_test.py` mit echtem RSS-Refresh und Frame-Nachweisen.

**Swipe- und Scroll-Performance nur im Release-Build ohne Debugger beurteilen.** In Debug ist `DebugLog` ein synchrones `NSLog` und am Debugger nochmal rund zehnmal teurer; die App wirkt dort unbenutzbar, während der Release-Build flüssig läuft.

## Refresh

Der Merge-Context ist ein Child des Main-Contexts, also ist jeder Merge-Fetch Main-Thread-Zeit (nachvollziehbar über `feed-refresh-profile`-Events). Während eines Refresh darf deshalb nichts zusätzlich synchron auf Main laufen:

- Feed-Setter nur über den Diff-Check `ICFeedValueDiffers` schreiben. Core Data markiert Objekte auch bei identischem Wert als geändert, und jeder dirty Feed löst die Kaskade aus FRC-Reload, Widget-Export, Spotlight und FTS aus.
- `ICSpotlightIndexer` macht nur den Roh-Snapshot synchron, alles Teure läuft auf `indexQueue`. Der Feed-Trigger ignoriert bewusst `lastUpdate`, sonst re-indexiert jeder Pull die ganze Abo-Liste.
- `ICFTSController`: `FMDatabaseQueue inDatabase:` ist synchron, deshalb laufen Writes und HTML-Stripping über die serielle `writeQueue`.
- `_feedNeedsDurationMetadataRefresh` darf pro Feed nur einmal einen Voll-Parse erzwingen (`kFeedPropertyDurationRefreshAttempted`), sonst verlieren alle Feeds ohne `itunes:duration` dauerhaft ihr etag-Caching. Der Check ist ein SQL-Count und nie eine Iteration über `feed.episodes`, die alle Faults auf Main feuert.
- Reloads koaleszieren: Widget-Export 2 s, Listen- und Abo-Reloads 1 s.

Auto-Refresh läuft bei Start und Foreground mit 30-Minuten-Cooldown. Auf iOS ignoriert `refreshAllFeedsForce:` das force-Flag; die per-Feed-Intervalle existieren nur im alten Nicht-iOS-Pfad.

## Apple Watch

- Das ausführbare Bundle `InstacastWatch.app` (nicht die iOS-App) braucht `UIBackgroundModes = audio`. `WKBackgroundModes/audio` lehnt App Store Connect mit Fehler 90362 ab.
- `WatchPlayerController` muss die `AVAudioSession` als `.playback` mit `policy: .longFormAudio` konfigurieren und asynchron per `activate(options: [])` aktivieren. Scheitert die Aktivierung (keine Kopfhörer), darf die Download-Datei nicht gelöscht werden.
- `WatchDownloadManager` markiert eine Datei erst nach HTTP-Status, Grösse und AVFoundation-Playability als `.downloaded`. HTTP 206, leere Dateien und Dateien kleiner als `countOfBytesExpectedToReceive` müssen fehlschlagen.
- **Trunkierte Downloads ohne Content-Length** waren die Ursache für „bricht nach 6–8 s ab": Ein 120-KB-Prefix einer 90-Minuten-Datei besteht alle HTTP-Checks und `isPlayable`, spielt kurz, endet „erfolgreich" und markierte die Folge als gehört. Drei Schichten müssen bestehen bleiben: ohne Transport-Grösse gegen die Feed-Enclosure-Grösse prüfen (unter 50 % fehlschlagen), gemessene Dauer unter 50 % eines `durationHint` ab 600 s fehlschlagen, und ein `audioPlayerDidFinishPlaying` mit zu kurzer Dauer als trunkiert behandeln statt als gehört. Die erste Schicht hält nur, wenn `didWriteData` `expectedBytes` ausschliesslich bei `totalBytesExpectedToWrite > 0` schreibt — der Transport meldet sonst -1 und löscht die Enclosure-Grösse, bevor die Validierung sie braucht.
- Ohne Datei-Extension (Tracking-Redirects) kann AVFoundation den Container nicht erkennen: `isPlayable` liefert dann optimistisch true bei Dauer 0. Deshalb Extension aus dem Response-MIME-Type ableiten und `duration <= 0` als harten Fehler werten.
- **Freien Speicher als roher `NSNumber.int64Value` aus `volumeAvailableCapacityKey` lesen.** Der typisierte Swift-Wert ist auf watchOS (`arm64_32`) Int-gross und wird bei Multi-GB negativ, was jeden Download blockiert. `volumeAvailableCapacityForImportantUsageKey` ist auf watchOS nicht verfügbar. Pin `Tools/watch_download_storage_eviction_regression_test.py`.
- **Swift 6 im Watch-Target:** Closures, die in `@MainActor`-Kontext gebildet und an nicht als sendable annotierte ObjC-APIs übergeben werden, erben MainActor-Isolation und trappen, sobald das Framework sie auf seiner eigenen Queue aufruft. Das betraf den `WCSession.sendMessage`-errorHandler, alle `MPRemoteCommandCenter`-Handler, `MPMediaItemArtwork` und die `AVAudioSession`-Aktivierung. Jeder solche Closure muss `@Sendable` sein und für Actor-State explizit auf den MainActor hoppen. Pin `Tools/watch_swift6_callback_isolation_regression_test.py`.
- **Downloads laufen sequentiell** in Abspielreihenfolge (Entscheid 06.07.); parallel kämpften sie um das langsame Watch-Funk und keiner wurde fertig. Ein Nutzer-Tap startet weiterhin sofort. `didFinishDownloadingTo` staged die Datei nur, nach Task-Identifier statt nach Hash; Validierung und Queue-Fortschaltung laufen aus `didCompleteWithError`, sonst startet der nächste Download, bevor die fertige Folge registriert ist, und blockiert Speicher als Nicht-Eviction-Kandidat.
- Der Downloadstatus auf dem iPhone ist bewusst aggregiert („x MB von total") und überspringt sowohl `evicted` als auch `failed`, sonst bleibt die Anzeige bei einer fehlgeschlagenen Folge für immer stehen.
- Auf der Phone-Seite: `watch.diagnostic` vor dem Save/Notify-Tail behandeln (nach Unreachable-Phasen kommt ein Burst, der den Main-Thread einfriert), speichern nur bei `hasChanges`, und der Playback-Tick (1×/s) sendet nur bei tatsächlich geänderter Position.
- Im watchOS-Simulator funktionieren Background-URLSessions nicht, deshalb nutzt der Simulator-Pfad die Default-Session. Das Watch-Target hat kein `SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG`, das muss man beim Sim-Build mitgeben.
- Bei Watch-Themen nie nur Source-Tests: immer das gebaute Bundle prüfen.

```bash
python3 Tools/apple_watch_integration_regression_test.py
xcodebuild -project Instacast.xcodeproj -scheme InstacastWatch -destination 'generic/platform=watchOS' CODE_SIGNING_ALLOWED=NO build
```

## iOS 26 Liquid Glass

- `edgesForExtendedLayout` muss `UIRectEdgeBottom` sein, nicht `UIRectEdgeNone`; einzige Ausnahme ist `PlayerController` wegen seiner Höhenberechnung. Opake Navigation Bars über `UINavigationBarAppearance` mit `backgroundImage`, nicht über opake Views hinter der Bar.
- `FloatingBarHostingView` blockiert eine 86 pt hohe Touch-Zone über der Toolbar-Pill. Dafür gibt es keinen API-Fix und Swizzling ist ausgeschlossen. Lösung: `toolbarHidden = YES` und eigene `UIButton` mit `glassButtonConfiguration` auf `navigationController.view`.
- **`toolbarHidden` darf niemals getoggelt werden (YES→NO→YES).** Ein `NO` erzeugt eine `FloatingBarContainerView`, die nach erneutem `YES` bestehen bleibt und Touches blockiert. Temporäre Toolbars (z.B. beim Editieren) als eigene `UIToolbar` bauen.
- Lifecycle der Glass Buttons: in `viewDidLoad` erstellen und `toolbarHidden = YES` setzen, in `viewWillAppear` erneut verstecken, einblenden und nach vorn holen, in `viewWillDisappear` umgekehrt. Bei modaler Präsentation erben sie `overrideUserInterfaceStyle` nicht zuverlässig, das muss explizit gesetzt werden.
- Für iOS 25 und älter bleibt der System-Toolbar-Pfad parallel bestehen.

## iCloud Sync (`ICiCloudSyncManager`, iOS 17+)

Die Engine läuft mit `automaticallySync = false`. Sie synct also nie von selbst und wiederholt vor allem **nichts** von selbst: Jeder Fehlerpfad muss `scheduleSyncRetryAfterFailure` aufrufen (Backoff 15 s bis 300 s, kein Retry bei notAuthenticated oder quotaExceeded). Getriggert wird über Push, lokale Änderungen, manuellen Sync und den Foreground-Sync mit 15-Minuten-Throttle. Der Manager ist auf mehrere Dateien verteilt; seine Member sind bewusst `internal`, weil Swift-`private` file-scoped ist.

- **Pro Send-Batch nur ein Fetch** (`objectHash IN` bzw. `sourceURL_ IN`, mit properties-Prefetch). Ein Context plus Fetch pro Record erzeugt SQLite-Lock-Contention und friert beim Umschalten das UI ein.
- **Echo-Prävention über die tatsächlich mutierten ObjectIDs.** Zeitfenster-Flags reichen nicht, weil ObjectsDidChange gebatcht zugestellt wird, oft erst nach dem Flag-Reset. Eigene, direkt nach einem Send zurückkommende Records dürfen nur verworfen werden, wenn recordName, der exakte `recordChangeTag` dieses Prozesses und das `deviceID` übereinstimmen — ein `deviceID` kann per Backup auf zwei Geräten identisch sein. Settings laufen immer durch den Apply-Pfad.
- **Beim Apply nur echte Diffs schreiben** und den Fingerprint nachführen. Die Settings-Hash-Baseline muss persistent sein (`ICiCloudSyncSettingsSyncedHash`), sonst lädt jeder App-Start die Settings mit frischem Datum hoch und bricht Last-Writer-Wins. FeedProperty-Applies schreiben alle vier Wertfelder direkt und raten nie den Typ; uid-präfixte Keys haben keine UserDefaults-Defaults, und die Heuristik lieferte „bool" für Doubles.
- **Podcast-spezifische Settings sind dauerhafte `CDFeedProperty`.** Neue Keys müssen durch Backup-Export/Import und den Subscription-Sync laufen und dürfen nicht in `internalFeedPropertyKeys` stehen. Dazu gehören `PlayerNearChapterEndForwardSkipMode` und `PlayerNearChapterEndForwardSkipWindow`.
- **Eine ausgeschaltete Kategorie ist eingefroren:** Es wird nichts mehr angewendet, und Pendings bleiben liegen, weil die Engine bereits gefetchte Records nie erneut liefert. Beim Ausschalten wird der Device-Record final gesendet. Backfill-Start und -Completion hängen an der verifizierten CloudKit-Account-ID und am final bestätigten Cursor.
- **Das Einschalten des Abo-Syncs darf niemals Abos löschen.** Deletions werden bis zum ersten vollständigen Fetch unterdrückt (an `didFetchChanges` gebunden, nicht an den Abschluss eines Backfill-Laufs, der send-only ist); Nachhol-Deletions aus der Aus-Phase werden verworfen, die lokale Kopie gewinnt.
- **Das Einschalten des Settings-Syncs published nie sofort.** Kommen Cloud-Settings, wird der Payload geparkt und der Nutzer gefragt („aus iCloud übernehmen / meine für alle verwenden / später"). Kommt nichts, werden die lokalen published.
- **Der Erstabgleich einer Folge merged inhaltlich** statt nach Zeitstempel: gehört schlägt ungehört, die grössere Position gewinnt, Favorit schlägt nicht-Favorit; ein lokaler Gewinn wird mit frischem Datum zurückgepusht. Sobald ein Sync-Datum existiert, gilt reines Last-Writer-Wins, damit bewusste Edits propagieren.
- **Das Cloud-Inventar muss per recordName-Set dedupliziert werden**, weil ein Change-Stream-Fetch Records doppelt liefert. Gezählt werden nur Nutzer-Objekte (Abos, Folgenstatus, Settings), nie Hilfsrecords.
- **Stub-Feeds nie über `refreshFeed:` füllen.** Der Merge kennt kein Limit und legt bei leerem Feed alle Episoden in einem Main-Context-Push an, was das iPad unbenutzbar macht. Stattdessen `hydrateStubFeed:` mit initialen 50 Episoden und dem Rest über den `EpisodeLoadingManager`, pro Feed auf dessen Abschluss warten. Fehlgeschlagene Stubs müssen im Fehler-Set bleiben, sonst loopen tote Feeds endlos.
- **Keine fixen Pacing-Delays** (Vorgabe): Der `EpisodeLoadingManager` skaliert die Batch-Grösse an der gemessenen Main-Thread-Dauer, zwischen Batches gibt es nur Queue-Hops.
- **Die Abspielposition synct live und wird nie wieder gedrosselt** (Entscheid 12.06.). Die früher dafür verantwortlich gemachten CPU-Kills kamen aus dem Widget-Export. Wird dieser Pfad je wieder teuer, ist die Ursache zu fixen, nicht die Sync-Frequenz.
- Beim Statustext gilt: Aktivität ohne bewegte Records zeigt nichts an, und während eines Backfills bleibt „Lädt hoch… X/Y" stabil und monoton — die Grösse eines einzelnen Fetch-Callbacks ist nie der Nenner.
- `.invalidArguments` gilt beim Speichern als dauerhaft und wird verworfen, sonst blockiert ein einziger nicht speicherbarer Record dauerhaft alle anderen Typen.

## Widget-Export

Der Export war zweimal die Ursache für `cpu_resource_fatal`-Kills im Hintergrund-Playback und einmal für UI-Freezes. Vier Dinge halten das in Schach:

- **Ein eigener `NSPersistentStoreCoordinator`** (`DMANAGER.newExportBackgroundContext`) auf dieselbe SQLite-Datei, read-only benutzt. Ein normaler `newBackgroundContext` teilt den Main-Coordinator, hält bei langen Reads den Store-Lock und blockiert damit jede Core-Data-Operation auf Main.
- **Ein Gate pro Widget-Art:** Exportiert wird nur, was ein installiertes Widget auch liest (Cache über `WidgetKitHelper`, refresh bei Init und Foreground, unbekannt gilt als installiert).
- **Ein Background-Gate:** Voll-Export und Stats-Scan werden aufgeschoben, solange die App im Hintergrund abspielt, und beim Foreground geflusht. Playback-Transitionen bleiben bewusst ungegated, damit die Widgets die beendete Folge sofort zeigen.
- **Dedupe nach `uid`.** Der Store enthält historisch Duplikat- und Waisen-Listen (157 statt rund 6); ohne Dedupe bläht das sowohl den Export als auch den Widget-Picker auf. Beim Start räumt eine Migration auf.

Ausserdem: kein Vollcount pro Liste (der gezählte Wert ist die Anzahl tatsächlich exportierter Episoden, gekappt bei 14), und der Voll-Pass schreibt eine Datei nur bei echter Änderung der Episoden-Payload. WidgetKit weckt die App nicht für einen Export — fehlt die Snapshot-Datei, zeigt das Widget selbst einen Hinweis, dessen URL die App öffnet und den Export auslöst. Nachvollziehen lässt sich alles über die `widget-export`-Events im Diagnostics.jsonl.

## Transkription

- **End-to-End ist die Prüfeinheit.** Servertranskription braucht keinen Download auf dem Gerät (Vorgabe 03.10.): Folgen-URL → dauerhaft gespeicherter Auftrag → bestätigte Annahme → Serverdownload → Verarbeitung → quellgebundener Import → lesbarer Text. `audio_source=server` bindet den Auftrag beim ersten Serverdownload an dessen SHA. Bereits vorhandene vollständige Geräteaudio kann einen `client`-Auftrag mit unveränderlichem SHA erzeugen; nur für diesen Modus ist der Hashvergleich vor ASR Voraussetzung. Quellenmodus und SHA dürfen unter derselben UUID nie wechseln. Gemeinsame Serverarbeit muss passende und abweichende Nutzeraufträge getrennt behandeln. Lesen benötigt keine lokale Audioprüfung; generierte Zeitsprünge und Auto-Skip benötigen die nachweislich passende abgespielte Audioquelle. Abbruch, Dateiaustausch, Offlinephasen, Neustart und verlorene Antworten an jedem asynchronen Übergang prüfen, ausdrücklich auch Start und Ergebnisabruf ohne Geräteaudio. Ein bestandener Importtest oder Build ist kein End-to-End-Nachweis; Abschluss braucht Tests der Übergänge und die tatsächlich geprüfte Geräte-/Serverdarstellung. Offene Teile ausdrücklich als offen benennen.
- **Playergesten hängen nicht vom Transkriptstatus ab.** Cover-Aufziehen, Scrollen, Schließen und Wiedergabesteuerung müssen während Download, Hashprüfung, Parsing, Import und Fehlerzuständen bedienbar bleiben. Keine synchrone Datei-/Analysearbeit in Gesten-, Layout- oder Darstellungspfaden; Hänger mit dem tatsächlichen UI-Pfad reproduzieren und messen.
- Serverzugriff, produktive Pfade, Queue-Limits und Prüfungen: `Tools/transcription-server.md`. Zugangsdaten liegen nur im Git-ignorierten `.codex/private/`; vor Serveränderungen immer den aktuellen Produktivstand prüfen.
- **Die Queue ist zweigeteilt** in lokale und Server-Aufträge; jeder abgeleitete Zustand (Sidebar-Eintrag, Badge, Toolbar) muss `displayItems` lesen, sonst sind reine Server-Aufträge und deren Fehler unerreichbar. Ein abgeschlossener oder fehlgeschlagener Eintrag bedeutet keinen Besitz der Episode: abgelehnt werden darf nur bei laufendem Auftrag, und die Ablehnung braucht UI-Feedback.
- **Server-SRT wird strikt und alles-oder-nichts geparst** (LF-only, genau ein `-->` pro Zeitzeile, Pflicht-Stunden, keine Überlappung, kein leerer Cue). Der Parser wird nicht aufgeweicht; er benennt die Verletzung im `transcript-parse`-Log, damit der Server gefixt wird.
- **Die Wildcard-Registrierung von `BGContinuedProcessingTask` wird abgelehnt**, obwohl der Eintrag im gebauten Info.plist steht. Registriert wird deshalb direkt der konkrete Identifier, und das Ergebnis muss geprüft werden, sonst fehlt der Fallback auf `BGProcessingTask`.

## Lokalisierung DE/EN

Vier voneinander unabhängige Mechanismen, alle gepinnt in `Tools/localization_coverage_regression_test.py` und `Tools/ios_integration_metadata_regression_test.py`:

- **`.ls` strippt ein abschliessendes „…" oder „:" vor dem Lookup** (`VemedioKit/Foundation+Localization.m`) und hängt es danach wieder an. Ein Key, der auf eines dieser Zeichen endet, wird deshalb nie gefunden, und der Originaltext leckt ins UI. Key ohne das Zeichen speichern, der Wert darf es behalten. `NSLocalizedString` verhält sich anders, dort ist der Key exakt — beide Formen können nebeneinander nötig sein.
- **Siri-Phrasen der App Shortcuts gehören in `AppShortcuts.strings`**, mit `${applicationName}`-Platzhaltern statt Swift-Interpolation. In `Localizable.strings` sind solche Keys wirkungslos. Prüfen lässt sich das an der `root.ssu.yaml` im gebauten Bundle, die je Locale die trainierten Sätze listet.
- **Die `.intentdefinition` muss über eine Variant Group lokalisiert sein**, sonst lehnt App Store Connect mit ITMS-90626 ab. Die Strings-Keys sind die ID-Werte aus der Definition, und alle 22 müssen in jeder Sprache stehen.
- **Bei doppelten Keys in einer `.strings`-Datei gewinnt der letzte** (gegen Foundation verifiziert, nicht nur mit `plutil`). Frühere Zeilen sind wirkungslos und verstecken abweichende Übersetzungen.
- Jedes Target hat seine eigene Tabelle: Keys für Widgets oder Watch müssen im jeweiligen Bundle liegen, das gilt auch für AppIntents-Metadaten. Berechtigungstexte brauchen `InfoPlist.strings` je Sprache, der Basiswert in der Plist ist englisch.

## Icons und Haptik

Swipe-Aktionen, Context-Menüs, Popup-Menüs, Toolbars, CarPlay und die Tab-Icons müssen für dieselbe Aktion dasselbe Symbol und dieselbe Farbe verwenden; die Wahrheit dazu steht in `_imageForSwipeAction:episode:` und `_tintColorForSwipeAction:episode:`. Destruktive Aktionen sind `systemRedColor`, inaktive Zustände `[UIColor colorWithWhite:0.5f alpha:1.0f]`, alles andere `ICTintColor` — nie hardcodiertes RGB.

Icon-only-Buttons brauchen ein `accessibilityLabel` mit demselben Wortlaut wie das Context-Menü. Swipe-Aktionen haben dafür kein API, dort wird das Label am Image gesetzt.

Haptik immer über `PlayHapticFeedback` (respektiert die Einstellung), leicht für Toggles und Skip, mittel für Play und Pause. Die Generatoren sind statisch und werden warm gehalten; pro Event einen zu allozieren bedeutet eine kalte Taptic-Engine mitten im Gesten-Commit und verursachte extremes Ruckeln. **Swipe-Aktionen bekommen keine App-Haptik**, weil UIKit dort bereits eine nicht abschaltbare System-Haptik spielt — auch nicht indirekt über geteilte Helper.

## macOS (Mac Catalyst)

- **`isiOSAppOnMac` ist bei Catalyst immer `false`**, es meldet nur „Designed for iPad"-Apps. Jedes Gate, das nur darauf prüft, greift auf dem Mac nicht — betroffen sind unter anderem `requestAuthorizationWithOptions:`, der Widget-Exporter und die Fenstergrösse. Ein echtes Mac-Gate prüft `TARGET_OS_MACCATALYST` bzw. `ProcessInfo.isMacCatalystApp`. **Ob der aktuelle Zustand Absicht ist, ist ungeklärt — vor einer Umstellung mit Chris klären.**
- **Catalyst mit Xcode 27.2 verwendet hier das macOS-SDK.** Die `[sdk=macosx*]`-Einstellungen greifen: Bundle `com.iteconomy.instacastplus.mac`, Entitlements aus `InstacastMac.entitlements`. CloudKit, App Group und die eigene Keychain-Gruppe gehören ins signierte Bundle; CloudKit und Keychain zusätzlich gegen das Apple-Profil prüfen. Ohne CloudKit trappte der Erststart; ohne Keychain-Gruppe führte das Öffnen der iCloud-Einstellungen nach Fehler `-34018` zu rekursiven Reloads und Stack Overflow. Immer das gebaute Bundle prüfen.
- `llama.xcframework` hat keine Catalyst-Slice, weshalb die Build-Files auf iOS gefiltert sind: **auf dem Mac gibt es kein lokales GGUF-Kapitelmodell.** `TranscriptionEngine` blendet diese Modelle deshalb aus dem Katalog aus und muss dabei den Default-Kapitelmodell-Identifier mitziehen, sonst trappt die Modellauswahl auf einem fehlenden Default. WhisperKit, FoundationModels und Speech laufen auf dem Mac.
- `BGContinuedProcessingTask` gibt es auf Catalyst nicht; die betroffenen Stellen sind ausgeklammert und der Mac nutzt den normalen `BGProcessingTask`-Pfad.
- Watch-App und Widget-Extension werden über Platform-Filter aus dem Mac-Build gehalten.

## iOS 27 Siri / Apple Intelligence

- `ICAudioIntents.swift` bildet Podcasts/Episoden auf `AppSchema.AudioEntity.podcastShow` / `AppSchema.AudioEntity.podcastEpisode` und Wiedergabe auf `AppSchema.AudioIntent.playAudio` ab. Alle Schema-Typen sind ab iOS 27 verfügbar; die alten Entity-Typen bleiben für gespeicherte Kurzbefehle erhalten.
- Dieselben Core-Spotlight-Einträge sind ab iOS 27 mit den Audio-`IndexedEntity`-Typen verknüpft, inklusive vorhandener Kapitel-/Transkript-Metadaten. Die versionsgebundene Neuindizierung liest über den separaten Export-Coordinator und markiert erst nach erfolgreicher Indexbestätigung den Abschluss.
- Zell- und Detailansicht-Annotationen setzen nur IDs; bei Wiederverwendung/Leeren muss auch die Annotation gelöscht werden. Keine Fetches oder Bild-/Transkriptarbeit in diesem UI-Pfad.
- `python3 Tools/ios27_audio_schema_regression_test.py <InstacastPlus.app>` prüft die exportierten App-Intents-Metadaten des gebauten Bundles; für den Laufzeittest dient Apples `AppIntentsTesting`. Die Verfügbarkeit der neuen Siri hängt zusätzlich von Apples Sprach-/Regionsfreigabe ab.

## Nicht fixen (False Positives)

Observer-Leaks in Singletons (die leben ohnehin ewig), unsynchronisierte Reads, die nur auf Main passieren, `performBlockAndWait` in der `mergeQueue`, `reloadData` in `viewDidAppear` und das bewusste `dispatch_after` in der Import-Completion.

## Crash-Forensik

Über devicectl installierte Debug-Builds behalten die TestFlight-Receipt, `distributor_id` sagt also nichts über den Build aus — nur die slice_uuid zählt. Der App-Code liegt in `InstacastPlus.debug.dylib` mit eigener UUID, Frames werden mit `atos` gegen dieses dylib und das dSYM aus DerivedData symbolisiert. CPU-Kills erzeugen nicht pro Kill einen Report, drei Reports pro Tag können also viel mehr Kills bedeuten.
