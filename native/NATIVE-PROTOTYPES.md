# OpenGlobe · prototipuri native și integrare

Obiectivul este o lume deschisă pe glob, explorabilă pe jos și cu mașina. Bâlea este primul sector de integrare. Nucleul critic folosește C++, cu Vulkan și shadere HLSL, Jolt pentru lumea rigidă și Chrono pentru mecanică, suspensie, pneuri și sol. Traficul, NPC-urile, deciziile AI, economia și vremea vor evolua pe același ceas de simulare. [Lista de funcționalități](PHYSICS-SCOPE.md) · [Arhitectura](ARCHITECTURE.md)

## Prima legătură C++

`terrain_lab --linked` definește un scenariu sintetic de 180 de secunde pe o grilă de 256 × 256 celule la pas de 0,25 m. WorldSim publică starea vremii o dată pe secundă. Ploaia intră în modulul de hidrologie, iar vântul ajustează evaporarea. Pe același ceas, traficul și pietonii citesc umezeala regională pentru ritmul deplasării. Călătoriile generează cerere pentru districtele din laborator.

1. Terenul este excavat. Grila păstrează înălțimea, umezeala în sol, compactarea și adâncimea apei la suprafață.
2. Apa intră prin ploaie și se pierde prin infiltrare sau evaporare. Fluxul orizontal citește diferențele de nivel dintre celule. Fiecare schimb scade dintr-o celulă volumul adăugat celeilalte. Marginile tile-ului sunt închise în acest scenariu.
3. Un vehicul cu traiectorie prescrisă trece peste groapă. Fiecare roată citește suprafața locală. Bancul hidraulic folosește înălțimea și trimite sarcina înapoi la editarea solului. Aderența locală și adâncimea apei rămân telemetrie.
4. Tile-ul emite un dreptunghi compact cu numărul reviziei și revizia de bază. Replica CPU acceptă patchul dacă baza ei coincide. Proba pregătită compară toate celulele replicii cu sursa după publicare.
5. Cu opțiunea CMake Jolt activată, proba construiește colliderul din replica publicată pentru un raycast la punctul de control. Shaderul HLSL primește originea și dimensiunea dreptunghiului și scrie separat adâncimea apei. Dispatch-ul Vulkan pentru acest shader rămâne de conectat.

| Modul | Unități și frecvență | Indicatori pregătiți pentru măsurare |
|---|---|---|
| Vreme și lume | Ploaie în mm/h, vânt în m/s, aer în °C. Ceasul de bază are 120 Hz, vremea 1 Hz, traficul 10 Hz, pietonii 2 Hz, economia 0,5 Hz. | Starea vremii la reluare, călătorii satisfăcute, p95 pentru pasul activ în proba WorldSim. |
| Hidrologie | Metri de apă la suprafață, fracție de umezeală în pori. Pas de 1 s în probă. | Volum de ploaie, infiltrare, evaporare, apă în groapă, eroare de bilanț în m³ și p95 de calcul. |
| Contact și suspensie | Contacte pe patru roți la 120 Hz, cu patru subpași de suspensie la 480 Hz și tasare la 10 Hz. | Adâncime de contact, sarcină maximă, compactare, aderență minimă, apă sub roată și p95 pe pas. |
| Publicare teren | Parametri de revizie, dreptunghi în indici de celulă și celule de 16 octeți. | Număr de patchuri, octeți copiați și egalitatea replicii cu sursa. |
| Jolt opțional | Înălțimi în metri, în cadrul local X est, Y sus, Z sud. | Costul construirii colliderului plus raycast și abaterea la punctul comun față de revizia CPU. |
| Vulkan/HLSL | Buffer compact și destinație în tile, câte 8 × 8 fire pe grup. | După legarea dispatch-ului se măsoară octeții încărcați, timpul GPU și diferența față de patchul CPU. |

Modulul `world/terrain_snapshot.*` gestionează codec-ul OGT. V2 persistă adâncimea apei în al patrulea `float` al celulei. Decodorul acceptă și v1, unde acel câmp este zero. Revizia și checksum-ul sunt în snapshot.

Actuatorul din `vehicles/hydraulic_actuator.h` integrează analitic variația presiunii către comandă, cu o constantă de timp configurabilă. Forța este aria pistonului înmulțită cu diferența de presiune. Bancul Chrono și terenul folosesc același calcul în SI și păstrează parametrii proprii de arc, amortizare și cuplaj.

### Date de trafic DN7C

`terrain_lab --linked` păstrează rețeaua sintetică. Comanda `terrain_lab --linked <cale-către-dn7c.csv>` folosește distanța din stațiile aceluiași CSV pe care îl citesc validatorul și camera Vulkan. Adaptorul împarte traseul în secțiuni de cel mult 250 m, adaugă câte o legătură în fiecare sens și inversează sensul la capete pentru scenariul de laborator. Fiecare legătură are un inventar de probă. Groapa și roțile rămân pe grila sintetică.

Proiecția din `SectorRoute` transformă legătura orientată și progresul în metri în stație, poziție locală și direcție. Interpolează profilul și tangentele precalculate pe ax. Vehiculele se poziționează la 1,75 m în dreapta sensului, pietonii la 3,05 m. Ambele distanțe sunt parametri de prototip pentru carosabilul de 7 m. Înălțimea include bombamentul de 7,5 cm din import. Proba cu CSV afișează stația și poziția primului vehicul. Opțiunea `--traffic` din `sector_vk` redă aceeași populație WorldSim sub formă de volume de diagnostic, la un moment ales. [Captura Vulkan](transfagarasan/README.md)

## Următoarele legături

- **Renderer nativ**. Proba Vulkan existentă afișează carosabilul offscreen. Urmează ca rendererul să consume patchurile prin `terrain.hlsl`, apoi să le prezinte într-o fereastră pe același ceas cu simularea.
- **Vehicul**. Bancul hidraulic cu reacție verticală este legat în sursă de terenul nativ. Motorul, transmisia și pneurile intră în C++ împreună cu un contract de stare pe roată. Vehiculul controlabil întreg în C++ rămâne deschis.
- **Chrono SCM și DEM**. Tasarea curentă folosește o regulă locală. Un patch SCM sau DEM va publica diferențe de înălțime și va avea autoritate unică asupra solului respectiv. Prima probă Chrono pentru sol rămâne o bandă joasă de noroi cu măsurarea forței și a urmelor.
- **Lume vie**. Integrarea pe Bâlea continuă cu distanța între vehicule, intersecții, trasee pietonale, destinații economice și publicarea pozițiilor către Jolt și o fereastră Vulkan interactivă.

În configurația cu `OPENGLOBE_JOLT_SOURCE`, `terrain_lab` include proba opțională Jolt. `terrain_lab --linked` este comanda pregătită pentru măsurători. **Această revizie de surse nu a fost compilată sau executată.**
