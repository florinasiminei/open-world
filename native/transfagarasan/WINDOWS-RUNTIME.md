# OpenGlobe pentru Windows

Pentru prototipul nativ, deschide direct `build/DN7C/OpenGlobe.exe`. Acesta consumă datele DN7C din același director și cere un driver cu suport Vulkan 1.2. Launcherul `Porneste-Balea.cmd` deschide buildul complet, cu vehiculele CAD și atlasul.

## Fluxul jocului

| Stare | Comportament |
|---|---|
| Meniu | Începe la punctul de plecare din `sector.json`, continuă din poziția salvată sau închide jocul. |
| Încărcare | Fereastra raportează etapa activă de lucru. Citirea geometriei, transferurile și inițializarea Vulkan au loc pe firul rendererului. Fereastra rămâne disponibilă pentru închidere. |
| Condus | Prima prezentare validă deblochează jocul. Tastatura este citită cât fereastra are focus. Simularea rulează la 120 Hz și progresul apare în bara de jos. |
| Pauză | Esc, minimizarea sau pierderea focusului opresc simularea și randarea. Revenirea continuă de la aceeași stare. |
| Eroare | Mesajul afișează cauza raportată, cu opțiuni pentru reîncercare și ieșire. |

`game_window.cpp` deține fereastra, fluxul sesiunii și inputul. `drive_runtime.h` actualizează viteza și poziția pe drum. `sector_vk.cpp` folosește aceleași materiale și aceleași pipeline-uri de teren și asfalt ca proba offscreen. Geometria statică este grupată în celule de 256 m și filtrată după distanță și câmp vizual. Rendererul prezintă prin swapchain și face transferul imaginii pe GPU. Proba `sector_vk` păstrează exportul PPM pentru măsurători.

Salvarea `%LOCALAPPDATA%\OpenGlobe\dn7c-native.save` conține poziția pe traseu. Pornirea unei sesiuni noi sau continuarea pornește de pe loc. Poziția se publică prin înlocuirea atomică a fișierului. `%LOCALAPPDATA%\OpenGlobe\runtime.log` înregistrează etapele și eroarea ultimei încercări.

## Build

Rulează următoarea comandă din rădăcina OpenGlobe, cu Zig, DXC și antetele Vulkan instalate în `%LOCALAPPDATA%\OpenGlobeToolchain`.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File native/Build-OpenGlobe.ps1
```

Scriptul compilează shader-ele HLSL pentru Vulkan 1.2 și executabilul Windows. Exporturile așteptate sunt `dn7c.csv`, `sector.json`, `terrain.obj`, `landscape.obj`, `verges.obj`, `tunnel.obj`, `road.obj`, `markings.obj`, `asphalt.oga` și `terrain.ogm`. Rețetele de export sunt în [documentația DN7C](README.md).

## Stadiul portării

Condusul nativ folosește mișcare longitudinală și laterală pe coridor, cu efect al pantei, accelerație progresivă și frânare. Caroseria afișată este un model de probă. Fizica cu coliziuni și suspensie, vehiculele CAD, personajul, atlasul, apa, vegetația și vremea din scena de referință necesită integrare în jocul Windows.

## Verificare pe Windows

Pe RX 6750 XT, primul cadru Vulkan a fost prezentat la aproximativ 5 secunde după alegerea traseului. Testul integrat a accelerat pe DN7C, a pus jocul în pauză, a verificat că poziția salvată rămâne fixă, a relansat jocul și a continuat deplasarea din acel punct. Cu `dn7c.csv` absent, fereastra a afișat opțiunea de reîncercare și a permis ieșirea normală. Verificarea a folosit ferestre ascunse și un director de salvare temporar.
