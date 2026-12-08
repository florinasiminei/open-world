# OpenGlobe · Note de dezvoltare

## Lucrul curent

| Zonă | Implementare | Puncte de intrare |
| --- | --- | --- |
| Interfață | Meniu principal cu scenă 3D în timp real, reluare sau sesiune nouă, pauză pe categorii, setări persistente, comenzi reatribuibile și revenire cu Esc | [Inventar UI](native/transfagarasan/UI-INVENTORY.md), `expedition_menu.gd`, `expedition_theme.gd`, `preview.gd` |
| Navigare | Atlas global cu căutare după traseu, regiune sau coordonate; hartă locală cu curbe de nivel, repere, kilometru, zoom și teleportare | [Atlas](native/world/EARTH-ATLAS.md), `earth_atlas.gd` |
| HUD | Cifre cu șapte segmente desenate vectorial; minimapă transparentă cu proiecție înclinată, orientare după direcția jucătorului și marcaj nord; coordonatele rămân în atlas | `native/world/drive_minimap.gd` |
| DN7C | Marcaje cu stări persistente de uzură, pete și refaceri rare, filtrare a detaliului de la distanță, răspuns la umezeală și zăpadă; compensarea adâncimii reduce conflictul dintre vopsea și asfalt la privirea razantă | `native/transfagarasan/road_marking.gdshader`, `preview.gd`, `corridor_mesh.py` |
| Apă | Reflexii plane, refracție pe baza adâncimii, ondulații cu frecvențe filtrate după distanță, rafale locale, zone calme și cercuri de ploaie | `corridor_lake.gdshader`, `water_waves.gdshaderinc`, `water_transmission.gdshaderinc` |
| Personaj | Două modele adulte, 18 reglaje faciale, țesut adipos cu deformarea hainelor, ten cu microrelief, trei coafuri cu fire și luciu direcțional, fire pe antebrațe, cămașă sau tricou și previzualizare anatomică adultă cu două reglaje | [Editor, surse și regenerare](character/APPEARANCE.md), `appearance_profile.gd`, `appearance_editor.gd`, `fiber_asset.py`, `walk_avatar.gd` |

## Specificația editorului uman

Numerele sunt secțiunile din brief. Lista de mai jos păstrează scopul complet, inclusiv sistemele care cer geometrie sau date suplimentare. Un reglaj intră în editor când are un efect vizibil, un interval valid și o valoare care se poate salva.

| Brief | Punct de plecare | Lucrări următoare și verificare |
| --- | --- | --- |
| 1 · Identitate | Două baze adulte, înălțime, siluetă, proporții și țesut adipos continuu | Separă prezentarea masculină, feminină sau androgină de baza anatomică, adaugă vârstă aparentă, masă, musculatură, simetrie și măsurători calibrate. Verifică tranzițiile dintre valori neutre și extreme. |
| 2–3 · Craniu, frunte, linia părului | Lățimea capului și lungimea feței; trei profile de scalp | Morfuri pentru craniu, tâmple, occiput și frunte; riduri, densitate frontală și retragerea părului. Ghidurile de scalp trebuie să se deformeze împreună cu capul. |
| 4–5 · Sprâncene și ochi | Înălțimea sprâncenelor, distanța, dimensiunea și înclinarea ochilor; corecții la clipit | Formă și fire editabile pentru sprâncene și gene, pleoape, orbită, colțuri, iris, pupilă, cornee, detalii vasculare și asimetrie. Testează clipitul la fiecare extremă de morf. |
| 6–10 · Nas, obraji, mandibulă, gură și urechi | Morfuri pentru punte, vârf, pomeți, mandibulă, bărbie, gură, buze și mărimea urechilor | Extinde fiecare regiune conform brief-ului, inclusiv nări, depozite faciale, profiluri osoase, detalii ale buzelor și urechii și editarea independentă stânga/dreapta. Verifică ochii, dinții și buzele la expresii. |
| 11–12 · Gât și piele | Ten, texturi de bază, pori, rugozitate și dispersie sub suprafață în Vulkan | Gât și tendoane, pigmentare regională, scară și densitate pori, sebum, grosime, pistrui, alunițe, pete, cicatrici, riduri, acnee, striații, capilare și detalii pentru buze, palme și tălpi. Calibrează aspectul în lumină neutră, apus și interior. |
| 13–14 · Păr, barbă și mustață | Fire geometrice, trei coafuri, pigment, fire corporale pe antebrațe și geometrie simplificată la distanță | Parametri pentru lungime, densitate, ondulare, volum, grosime, vârtejuri, fire rebele, reflexie, umezeală și încărunțire. Adaugă barbă, mustață, perciuni și distribuție locală. Măsoară costul pe fiecare nivel de detaliu. |
| 15–18 · Trunchi, corp, mâini, picioare, anatomie suplimentară | Morfuri pentru umeri, trunchi, talie și șolduri; țesut adipos pe regiuni; anatomie adultă în editor | Proporții măsurate pe regiuni, lungimea oaselor, volum muscular și adipos independent, coloana, poziția bazinului, degete, unghii, vene, calozități, elasticitate și asimetrie. Testează pielea, hainele și încălțămintea în mers, șezut, la urcare și în înot. |
| 19–20 · Expresii, postură și biomecanică | Clipit și animații de deplasare și traversare pe schelet | Expresii faciale, intensitate și tranziții, posturi, mers și alergare alternative, oboseală, gesturi, echilibru, IK și centrul de greutate. Validează combinațiile cu morfurile structurale. |
| 21–22 · Voce, haine și accesorii | Două piese de sus, culori editabile și deformări împreună cu corpul | Voce, timbru, accent, rostire și stil; croieli, dimensiuni, materiale, uzură, simulare textilă, încălțăminte și accesorii; tatuaje, machiaj și piercinguri. Stochează alegerile independent și validează suprapunerile pieselor. |
| 23 · Sisteme tehnice | Morfuri GLB, materiale individuale, fire, animații și haine deformabile | Scalare de oase, textură pictabilă și decaluri, simetrie independentă, editor de poziții, expresii combinate, fizica firelor și materialelor textile și bugete de geometrie pe distanțe. |
| 24 · UX editor | Previzualizare în timp real, file, valori citibile, reset, vedere frontală/profil/trei sferturi, orbită și zoom | Introducere numerică, reset individual, undo/redo, randomizare limitată, comparare, căutare, favorite, moduri de detaliu, iluminări de probă, ghiduri anatomice, nume, duplicare și miniaturi. Verifică focusul, tasta Esc și rezoluții diferite. |
| 25–26 · Date și calitate | Profil Godot `.tres` persistent, valori implicite pentru câmpuri noi, surse reproductibile | Adaugă versiune formală, migrare, preseturi, mai multe personaje și import/export JSON sau format echivalent. Extinde testele pentru valori extreme și intermediare, coliziuni vizuale, profiluri vechi, expresii, stabilitatea cadrelor și round-trip după export. |

## Cum continuăm verificarea

### Următoarea bază anatomică

Avatarul jucabil folosește două corpuri adulte MakeHuman, cu haine și lenjerie legate prin mapări de suprafață. Pentru următoarea iterație, transferă geometria și textura unor scanări licențiate pe topologia corpului în poziția de repaus. Verifică măsurătorile, compresia musculară, pliurile și intersecțiile la ridicarea brațelor, flexarea șoldului, genuflexiune, mers și înot. Procedura curentă și sursele sunt în [documentația personajului](character/APPEARANCE.md).

1. Rulează scena reală DN7C și păstrează câte o captură pentru meniu, profil, hartă și HUD în Vulkan și OpenGL. Include un aspect 4:3 și unul ultrawide.
2. Pentru marcaje, repetă aceeași stație din camera de urmărire și aproape de nivelul carosabilului. Compară asfalt uscat, ud și cu zăpadă. Urmărește aceeași dungă în mișcare ca să distingi uzura fixă de pâlpâirea între cadre.
3. Pentru apă, păstrează aceeași lumină și mișcare de cameră la comparațiile pe calm, cu rafale și cu ploaie, la mal și în larg.
4. Pentru fiecare model adult, salvează și reîncarcă valori neutre, extreme și o combinație intermediară. Verifică morfurile în editor și după trecerea la mers, înot și urcare în vehicul.
5. Folosește `check_appearance_settings_lake.gd`, `check_sector_weather.gd` și `check_pedestrian_traversal.gd` pentru regresii. Notează rendererul, aspectul, stația, anotimpul, unghiul camerei și rezultatul lângă fiecare captură.

### Verificări efectuate

- Meniuri, atlas, salvare și reluare verificate în Godot 4.5.1. Testele au inclus 16:9, 4:3 și ultrawide, Vulkan și OpenGL.
- HUD și marcaje verificate pe DN7C în Vulkan și OpenGL, inclusiv capturi cu camera joasă din trei poziții și activarea umezelii.
- Ambele modele adulte au trecut verificările de deplasare, traversare și înot. În editor au fost testate schimbarea coafurii, densitatea firelor, îmbrăcămintea, morfurile anatomice și reîncărcarea profilului.
- Auditul Vidraru a reconfirmat sincronizarea reflexiei în 24 de cadre. Funcțiile de refracție primesc texturile ca argumente pentru a evita compilarea GLSL înainte de declararea bufferului de adâncime în OpenGL.
- Unele teste scriptate raportează la terminare un avertisment Godot `ObjectDB`. Verificările funcționale de mai sus au trecut.
