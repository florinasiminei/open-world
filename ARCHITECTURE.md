# Arhitectura prototipului Godot OpenGlobe

Scena jucabilă rulează în Godot. Pentru migrare, păstrăm Godot pentru fereastră, input și UI unde acestea sunt utile. OpenGlobe dezvoltă în C++20 randarea Vulkan cu HLSL, streamingul, terenul, simularea lumii și orchestrarea Jolt și Chrono. Rendererul nativ își inițializează propriul dispozitiv Vulkan și funcțiile hardware, inclusiv ray tracing. [Arhitectura nativă](native/ARCHITECTURE.md)

## Contracte

| Modul | Responsabilitate |
| --- | --- |
| `planet.gd` | Forma planetei, altitudinea naturală, suprafața terasată și contactul carosabil. Aici se aplică funcția de relief la aceeași direcție pentru randare și simulare. |
| `terrain_stream.gd`, `terrain_baker.gd` | Selectează plăcile cube-sphere după distanță, generează geometria și distribuția vegetației pe un worker și publică o placă pe cadru pe firul principal. |
| `routes.json`, `route.gd` | Datele traseului, spline-ul închis, profilul de altitudine, indexul spațial și pozițiile porților. |
| `vehicle_dynamics.gd`, `vehicle_profile.tres` | Comenzi normalizate, stare, accelerație, frânare, aderență, orientare și contact. Modelul folosește geometria bicicletei pentru viraj. |
| `rally_car.gd` | Interpolează ultimele două stări ale vehiculului pentru randare și afișează roțile și stopurile. |
| `walk_avatar.tscn`, `walk_avatar.gd` | Afișează personajul, proporțiile și culorile din profil. Primește poziția, direcția și starea de mișcare de la controler. |
| `character/appearance_profile.gd`, `appearance_editor.gd` | Date reutilizabile pentru aspect, previzualizare 3D și salvare independentă de sesiunea de condus. |
| `native/transfagarasan/balea_on_foot.gd` | Mișcare pietonală cu Jolt, căutarea spațiului lângă mașină și camera orbitală. În sectorul DN7C folosește gravitația locală verticală. |
| `build_catalog.json`, `construction.gd` | Catalog de piese, grilă, validare, previzualizare, coliziune pietonală și salvare. |
| `graphics_profile.gd` | Parametrii grafici ai scenei, independenți de simulare. |
| `native/transfagarasan/drive.tscn`, `preview.gd` | Scena de pornire, selecția vehiculului, camera, contactele cu carosabilul și HUD-ul. |
| `native/world/earth_geodesy.gd`, `earth_routes.gd`, `earth_atlas.gd` | Elipsoidul WGS 84, catalogul de sectoare, coordonatele UTM și proiecția poziției în atlas. |

Unitățile de bază sunt metrul, secunda, m/s și m/s². Poziția globală provine dintr-o direcție unitară `d` și o altitudine în metri. Poziția carteziană este `d * (RADIUS + h)`, iar gravitația acționează pe `-d`. Traseele și grila de construcție din regiunea inițială folosesc coordonate locale `[est, nord]` în metri. Plăcile GPU folosesc coordonate locale față de centrul plăcii. Cheia stabilă a unei plăci este `[față, nivel, x, y]`.

În scena Meridian, accelerația radială este `9,80665 × (RADIUS / (RADIUS + h))²`. Personajul folosește aceeași funcție pentru cădere și pentru calculul vitezei de lansare la o țintă de 0,92 m. Modelul vehiculului preia valoarea locală pentru pantă, rezistență la rulare și transfer de sarcină. Audi-ul din vizualizatorul Bâlea folosește gravitația efectivă a corpului din Godot pentru sarcina de referință a anvelopelor și rezistența la rulare.

## Bugetul de lucru

- Simularea rulează la **120 Hz**, cu un pas de **8,33 ms**. Evenimentele de mouse sunt livrate fără acumularea din Godot. Pentru comparația cu și fără sincronizare verticală există **F9**. Latența tastă–ecran cere o măsurătoare fizică.
- Firul principal eșantionează comanda, avansează simularea și pregătește cadrul. Workerul de teren produce doar matrice CPU și transformări. Are propriile instanțe de zgomot și citește trasee înghețate după inițializare. Arborele scenei și încărcarea mesh-urilor pe GPU rămân pe firul principal. [API-urile sigure pentru fire de execuție din Godot](https://docs.godotengine.org/en/4.5/tutorials/performance/thread_safe_apis.html)
- O placă părinte acoperă zona până când sunt disponibile toate cele patru plăci copil. Cache-ul reciclează plăcile ieșite din plan. Vegetația folosește instanțe și se generează numai pe plăcile apropiate. Materialele reutilizează aceleași texturi cu mipmaps.
- Scena Bâlea folosește Godot Windows x64, rendererul Vulkan Forward+ și Jolt. `project.godot` declară scena activă pentru lansator și editor. Atlasul se încarcă la prima deschidere și recalculează markerul cât harta este vizibilă.

## Extindere prin date

**Trasee orientative.** `routes.json` păstrează datele de referință pentru modulul de spline și contact radial. Fiecare traseu conține un nume distinct, lățime, tip de suprafață și puncte ordonate. Sectoarele conduse din OpenGlobe se configurează în catalogul geografic.

**Sectoare georeferențiate.** Pentru scena de pornire, înregistrează traseul în `assets/world/earth_routes.json` împreună cu originea UTM și datele pentru mesh-urile locale. Vizualizarea exactă la scară planetară și scena Jolt la scară de metru folosesc același identificator de traseu. [Contractul atlasului](native/world/EARTH-ATLAS.md)

**Vehicul.** Editează `vehicle_profile.tres` pentru raza roții, ampatament, ecartament, viteze, aderență și frânare. Un sistem cu suspensie individuală, forțe de pneu și deformare ar înlocui sau extinde simularea, păstrând comenzile și stările separate de mesh. Modelul curent are contact radial, tracțiune simplificată și o aproximare a orientării șasiului din patru eșantioane de teren.

**Personaj.** Scena implicită folosește un personaj rigged, cu model și texturi în GLB la scară metrică. Pentru un model alternativ, setează `character_visual` în `walk_avatar.tscn` la o scenă cu originea la tălpi și direcția înainte pe `-Z`. Controlerul folosește Idle, Walk, Run și Jump pentru deplasare și eșantionează animația Board în ambele sensuri pentru urcare și coborâre. [Profilul de aspect](character/APPEARANCE.md)

**Construcții.** Catalogul acceptă ID-uri stabile, un slot și dimensiuni în metri. Schema inițială permite o fundație și o structură pe celulă. Modelul salvează ID-ul și rotația fiecărei piese. Piesele au coliziune pietonală, iar coliziunea vehiculelor cu ele rămâne de implementat.

**Grafică.** Materialele și vegetația curente definesc un buget de referință. O direcție fotorealistă va necesita materiale, iluminare și modele finale, cu măsurare înainte și după pe traseul de test. Lumea globală este procedurală, iar regiunea Meridian Coast conține cele două trasee și mecanicile jucabile.

## Surse pentru materialele de referință

- [Asphalt 01 · Poly Haven · CC0](https://polyhaven.com/a/asphalt_01)
- [Forest Ground 01 · Poly Haven · CC0](https://polyhaven.com/a/forrest_ground_01)
- [Rocky Terrain · Poly Haven · CC0](https://polyhaven.com/a/rocky_terrain)
