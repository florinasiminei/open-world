# OpenGlobe · arhitectura motorului nativ

[Lista fizicii și simulării](PHYSICS-SCOPE.md) păstrează cele 60 de cerințe inițiale, cerințele adăugate și starea integrărilor. [Prototipurile native și integrarea](NATIVE-PROTOTYPES.md) descriu prima legătură C++ și indicatorii de măsurare.

Prima scenă de integrare este sectorul nordic Bâlea al DN7C. Validarea pornește de la 6,51 km de traseu real, un Audi Q3 F3 35 TDI și trei condiții repetabile de suprafață. Extinderea la restul globului folosește aceleași contracte de hartă, salvare și simulare.

## Structură și responsabilitate

| Zonă | Loc în proiect | Responsabilitate |
| --- | --- | --- |
| Renderer | `transfagarasan/sector_vk.cpp`, `sector.hlsl`, `asphalt.hlsl` | Vulkan și HLSL, PBR uscat și ud, captură offscreen, umbre hardware opționale și marcaje dintr-un instantaneu al traficului. |
| Hartă și traseu | `transfagarasan/import_sector.py`, `transfagarasan/road_route.h`, `transfagarasan/route_network.h` | Import OSM/Copernicus, date DN7C comune și proiecția progresului pe legături orientate în poziție locală. |
| Teren și persistare | `world/terrain_tile.h`, `world/surface_revision.h`, `world/terrain_snapshot.*` | Săpare, compactare, apă, revizii de tile și codec OGT v1/v2 reutilizabil. |
| Coliziuni generale | `physics/jolt/` | Inițializare Jolt comună în probe, matrice pentru teren, obiecte, vehicule, personaje, senzori și proxy-uri externe. Raycast-ul și deplasarea formelor convexe împart același rezultat. [Contractul coliziunilor](physics/jolt/COLLISIONS.md) |
| Mecanică | `vehicles/q3/chrono_rig.cpp`, `vehicles/hydraulic_actuator.h` | În arhitectura țintă Chrono deține Q3. Proba folosește patru elemente TSDA și contacte SMC/Bullet. Răspunsul presiunii și forța pe piston sunt comune cu laboratorul de teren. |
| Artă vehicul | `vehicles/q3/build_q3.py` | Sursă parametrică Blender, profil măsurat, geometrie exterioară și pivoti de roți. |
| Aspect personaj | `character/appearance_profile.gd` în prototipul Godot | Resursă editabilă pentru corp, față, culori și stil. Țintele de deformare și previzualizarea fac parte din etapa următoare. [Matricea personajului](../character/APPEARANCE.md) |
| Asset pipeline | `assets/openusd/`, `assets/meshoptimizer/` | OpenUSD pentru compoziție și variante. meshoptimizer pentru ordinea indicilor, fetch și apoi LOD și compresie offline. |
| Simulare lume | `world_sim.h`, `world/road_network.h`, `world/district_economy.h`, `world/weather.h` | Ceas fix, rețea injectabilă pentru trafic și NPC, inventar care consumă sosirile și mostre de vreme la 1 Hz. |
| Audio | `audio/fmod/` | Contract de telemetrie pentru FMOD Studio. Bank-urile și SDK-ul sunt externe. |
| Laborator adițional | `physics/newton/` | Comparații pe scenarii offline. Backendul GPU oficial Newton folosește CUDA și cere GPU NVIDIA. |

[Jolt Physics](https://github.com/jrouwe/JoltPhysics) · [Project Chrono](https://api.projectchrono.org/10.0.0/tutorial_install_chrono.html) · [OpenUSD](https://openusd.org/release/intro.html) · [meshoptimizer](https://meshoptimizer.org/) · [FMOD](https://www.fmod.com/docs/api/studio-api-getting-started.html) · [Newton](https://newton-physics.github.io/newton/stable/guide/compatibility.html)

## Host și renderer

Godot poate găzdui fereastra, inputul și UI-ul. OpenGlobe deține datele scenei, simularea, selecția și streamingul resurselor. Rendererul C++ deține dispozitivul Vulkan, cozile GPU, memoria, pipeline-urile și structurile de accelerare. Funcțiile Vulkan se negociază direct cu driverul. HLSL se compilează offline în SPIR-V. Adaptoarele către host transportă inputul și starea UI. Datele de teren și stările de simulare folosesc ID-uri stabile, coordonate locale și revizii fără tipuri din Godot. [Extensiile Vulkan pentru ray tracing](https://docs.vulkan.org/guide/latest/extensions/ray_tracing.html)

Captura Bâlea constituie prima cale de randare independentă. Încarcă geometria o dată în memoria locală GPU și schimbă camera între cadre. Rularea cu umbre hardware construiește o pereche BLAS/TLAS care acoperă traseul capturii și o reutilizează până la exportul ultimului cadru. Când scena are sectoare rezidente, structura BLAS va fi păstrată per sector și revizie. TLAS va referi sectoarele active, iar o cameră nouă va actualiza doar setul activ când acesta se schimbă. [Captura Vulkan](transfagarasan/README.md#umbre-hardware-în-proba-vulkan)

Lansatorul de condus rulează încă scena Godot. Următoarea integrare este prezentarea prin swapchain Vulkan fără copierea cadrelor prin RAM, cu input și transformări din simularea nativă. Costul GPU pe cadru și latența input–ecran se măsoară în acea cale de prezentare. Proba offscreen raportează doar timpii GPU ai randării și durata de pregătire a structurilor RT.

## Spațiu, timp și autoritatea unui corp

- Coordonatele geografice și originea globală folosesc precizie dublă. Fiecare sector publică poziții locale în metri. Bâlea păstrează coordonatele WGS84 și originea UTM 35N. Vulkan și Jolt folosesc local X est, Y sus, Z sud. Chrono folosește cadrul Z-up. Fiecare adaptor transformă explicit poziția, rotația, viteza și gravitația la granița sa. Recentrările trimit și un ID de origine, ca să putem respinge instantanee vechi.
- Simularea lumii are un pas fix de 120 Hz. Chrono testează subpași la 480 Hz pentru suspensii. Costul este măsurat separat. Rendererul citește două instantanee și interpolează. Audio citește telemetrie copiată. Mutarea în streaming sau interacțiunile din UI intră ca mesaje la granița dintre pași.
- Fiecare corp primește un ID și un singur proprietar fizic. Când Chrono deține Q3, Jolt primește un proxy cinematic pentru interogări și prezență. Filtrele de coliziune țin proxy-ul în afara rezolvării fizice a aceluiași contact. Vehiculele de trafic rămân Jolt până când comanda de preluare publică poziția și viteza la o graniță de pas.
- Interacțiunea între un corp Chrono și unul Jolt începe cu teste de contact unidirecționale și proxy-uri explicite. Pentru schimb bidirecțional este necesară o probă cu o singură pereche, impulsuri egale și opuse, manifest de proprietate și toleranțe măsurate. Acesta este criteriul de trecere înainte de contactele la viteze mari și deformarea în impact.

`physics/gravity.h` calculează gravitația normală WGS 84 și corecția verticală de ordinul al doilea. Proba `terrain_lab --linked` cu CSV folosește latitudinea și altitudinea estimată la originea sectorului pentru sarcina statică a roților. Probele sintetice Jolt și Chrono folosesc accelerația standard de 9,80665 m/s², pe axa verticală a fiecărui motor. Câmpul radial comun pe glob în C++ rămâne de conectat la actorii nativi. [NOAA NGS, ecuațiile 17 și 19](https://ngs.noaa.gov/GRAV-D/data/NGS_GRAV-D_General_Airborne_Gravity_Data_User_Manual_v2.0.pdf#page=20)

## Teren comun pentru randare, mecanică și salvare

Cheia unui tile planetar este `[face, level, x, y]`. Fiecare tile pornește dintr-o bază identificată prin hash. O editare produce un ID de revizie și un dreptunghi murdar, cu înălțime, apă, compactare și material. Publicarea folosește două faze.

1. Workerul pregătește patchul și coliziunile fără să modifice datele citite de fizică sau GPU.
2. Firul proprietar aplică revizia la o graniță de pas. Jolt actualizează colliderul, Chrono primește o suprafață compatibilă și Vulkan încarcă regiunea schimbată. Instantaneul de cadru publică ID-ul activ. Camera și fizica unui test folosesc același ID.

Jurnalul persistă dif-uri și seed-ul bazei. Snapshotul de teren trebuie să permită reconstruirea contactelor după relansare. Editările între tile-uri se tratează ca o tranzacție, inclusiv marginile comune. Poligonul rutier, terenul care îl susține și profilul de fricțiune provin din sursele lor versionate, cu unelte de construcție pentru gropi, noroi, compactare și bălți.

### Regimuri Chrono

| Material în contact | Model | Regulă pentru integrare |
| --- | --- | --- |
| Asfalt rigid | Chrono Vehicle, anvelopă handling calibrată sau anvelopă de contact | Starea de umezeală și apa din făgașe schimbă fricțiunea și parametrii de alunecare. Se măsoară frânarea, încărcarea și acvaplanarea. |
| Pământ, noroi, urme | Chrono SCM, anvelopă rigidă cu geometrie de contact sau FEA | SCM deține deformarea locală. Publică diferențele de înălțime către teren. |
| Material granular | Chrono DEM, anvelopă cu contact, volum local | DEM deține particulele doar în zonele unde granulele individuale contează. Se reproduce întâi în laborator, cu un buget de particule. |
| Deformare structurală | Chrono FEA, cazuri măsurate și model calibrat | Separă coliziunea de aspect. Mesh-ul vizual citește o aproximare a stării structurale. |

Un patch are un singur model activ de sol. Conversia SCM/DEM se validează prin volum, forțe și continuitatea contactelor. Modelele handling nu intră în patchuri de pământ deformabil ca și cum ar fi asfalt. [Modele de anvelope în Chrono](https://api.projectchrono.org/development/wheeled_tire.html) · [Modele de teren în Chrono](https://api.projectchrono.org/vehicle_terrain.html)

## Conținut și livrare

Îmbinarea propusă este `.blend` → `.usdc` pentru compoziție și `.glb` pentru verificare → mesh-uri cookuite pentru Vulkan. Asset-ul runtime conține LOD-uri, pivoti, subseturi de material și un proxy de coliziune simplu sau un collider propriu. Datele de cuantizare și cache se generează offline, pe chunk scurt. Suprafețele care se deformează păstrează o mapare stabilă către simulare. Texturile asfaltului păstrează UV în metri și albedo sRGB, cu normal/roughness/height liniar și mipmaps.

Ploaia, umezeala, traficul și sunetul folosesc același ceas al scenei. Foaia de parcurs pentru gameplay rămâne în [ROADMAP.md](../ROADMAP.md). Profilarea reține CPU per subsistem, GPU timestamp, dimensiuni de upload, I/O, rata coliziunilor și p95/p99. Un rezultat offscreen nu estimează FPS complet sau latența tastă–ecran.

## Probele de integrare

1. **Bâlea nativ**. Randează același segment în uscat și ud. Profilul static și shaderul nativ au fost rulate pe RX 6750 XT. Prezentarea într-o fereastră rămâne o etapă separată.
2. **Revizie comună**. Probe separate au citit aceeași revizie de 34 cm în Jolt și Chrono. Urmează publicarea către ambii solvere și Vulkan în aceeași sesiune. Criteriul este aceeași adâncime din raycast, mesh și probele roților.
3. **Q3 mecanic**. Validează viteză, RPM, frânare și cursele suspensiei. Bancul TSDA verifică modelul de bază. Adaugă Chrono Vehicle, un profil de pneu calibrat și asset-ul Blender în loop după validare.
4. **Sol și impact**. SCM pe o bandă mică, DEM într-un volum de test, FEA la impacturi controlate. Salvează și reia exact aceeași revizie. Profilarea acestor modele precedă activarea lor în regiuni deschise.
5. **Sector jucabil**. Fereastră Vulkan, input, Audi, trafic Jolt, FMOD și reluare din salvare. Test repetat pe RX 6750 XT cu același traseu, aceeași oră și aceeași vreme.

## Rezultatele probelor

Măsurători ale buildurilor de referință, înainte de consolidarea modulelor din foaia de parcurs curentă.

| Probă | Rezultat |
| --- | --- |
| Vulkan, asfalt ud, 1600 × 1000, RX 6750 XT | 154.150 de triunghiuri, două apeluri de desenare, 0,723 ms GPU p95 în 40 de cadre offscreen |
| Jolt 5.3.0, groapă, un corp dinamic, 120 Hz | Raycast 0 → −0,3395 m. Centrul sferei cu raza de 0,20 m s-a oprit la −0,1373 m. Pas CPU p95 53,5 µs. |
| Chrono 10.0.0, banc TSDA și un contact SMC/Bullet, 480 Hz | Citire de −0,34 m din revizia 2. Cursa maximă-minimă a caroseriei 117 mm și forță maximă pe amortizor 7,80 kN. Pas CPU p95 7,4 µs. |
| meshoptimizer 0.25, teren și asfalt | ACMR teren 1,006 → 0,626 și carosabil 1,000 → 0,625 la simularea unui cache de 16 vârfuri. Proba GPU izolată nu a arătat un câștig măsurabil. |

Probele au executabile și scripturi proprii. Timpii pentru coliziune și suspensie reflectă scenele lor mici. Rezultatele nu reprezintă un buget măsurat pentru traficul sau terenul deformabil complet.
