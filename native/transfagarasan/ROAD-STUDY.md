# Bâlea · probă de carosabil

[Fluxul de producție al materialelor de drum și al gropilor](ROAD-MATERIAL-PIPELINE.md) documentează sursele publice și revizia bazată pe fotografia de referință.

Proba acoperă stațiile 2.920–3.280 m pe DN7C, în fereastra de 360 m din jurul unei curbe. Fișierul Blender grupează carosabilul, marcajele, acostamentele, rigola, parapetul și apa. Terenul din fereastra de lucru este remodelat în jurul drumului din DEM-ul existent. Lățimea asfaltului este 7 m, iar panta și bombamentul provin din profilul importat. Pozițiile elementelor de siguranță și defectele sunt construite pentru test.

Asphalt 033 de la ambientCG furnizează albedo, normală, rugozitate și înălțime pentru materialul Blender. Worn Asphalt de la Poly Haven furnizează culoarea patchului de reparație. Ambele au scară în metri. Trecerea dintre materiale folosește un atribut de acoperire interpolat. Groapa are 92 mm adâncime măsurată în mesh. Apa stă la aproximativ 23 mm deasupra punctului de referință, sub pragul la care s-ar scurge pe pantă. Hărțile provin din capturi independente de Bâlea. [ambientCG](https://ambientcg.com/view?id=Asphalt033) · [Poly Haven](https://polyhaven.com/a/worn_asphalt) · [Proveniența traseului și a DEM-ului](README.md)

## Contractul de geometrie

`carriageway-collision.obj` conține aceleași triunghiuri de asfalt ca modelul Blender, recadrate local cu Y în sus. `carriageway-render.obj` folosește originea sectorului nativ, aceeași topologie, normale și UV în metri. `geometry-results.json` păstrează conversia de origine, iar `contact-reference.txt` definește un punct comun pentru probe. Marcajele, apa și acostamentele vizuale sunt excluse din colliderul carosabilului.

| Tehnologie | Verificare în această probă |
|---|---|
| C++ / Vulkan / HLSL | Rendererul nativ randează mesh-ul asfaltului modificat cu asfaltul PBR HLSL. Scena completă cu parapete, rigolă și baltă se inspectează în Blender/OpenUSD. |
| Jolt | Collider triunghiular încărcat din OBJ. Un raycast verifică punctul de referință din groapă la o toleranță de 1 mm. |
| Project Chrono | Un test static SMC/Bullet încarcă același collider și verifică același punct. Fiecare solver rulează separat. Frânarea, acvaplanarea și contactul unui pneu în mers cer o integrare suplimentară. |
| OpenUSD | Fișierul `Balea-Road.usdc` conține modulele de drum pentru compoziție. Scena Blender păstrează întreaga ramificație procedurală a materialului. |
| meshoptimizer | Executabilul opțional aplică optimizarea cache-ului de vârfuri și a ordinii de citire. |
| FMOD | Contractul de telemetrie pentru umezeală și alunecare este în `native/audio/fmod/`. Sunetul și bank-urile de rulare rămân de conectat. |
| Newton, Chrono SCM/DEM | Newton rămâne laborator CUDA. SCM și DEM rămân pentru solul deformabil și granular. Asfaltul acestei probe folosește un collider static. |

## Reproducere

Comenzile pornesc din folderul `OpenGlobe`. Directorul `build/Transfagarasan` trebuie să conțină exporturile importatorului, materialul nativ și modulele SPIR-V.

```powershell
& $blender --background --python-exit-code 1 --python native/transfagarasan/build_road_study.py -- build/Transfagarasan build/Balea-Road-Study
& $sectorVk build/Transfagarasan build/Balea-Road-Study/native-wet.ppm 1485 0.83 build/Balea-Road-Study/carriageway-render.obj
& $joltProbe build/Balea-Road-Study/carriageway-collision.obj build/Balea-Road-Study/contact-reference.txt
& $chronoProbe build/Balea-Road-Study/carriageway-collision.obj build/Balea-Road-Study/contact-reference.txt
```

Variabilele indică executabilele Blender, `sector_vk`, `jolt_world_probe` și `q3_chrono_rig`. CMake păstrează opțiunile `OPENGLOBE_JOLT_SOURCE`, `OPENGLOBE_CHRONO` și `OPENGLOBE_MESHOPT_SOURCE`. Timpii Vulkan sunt pentru cadre offscreen pe GPU. Scena nu are încă prezentare interactivă sau un vehicul controlabil.

## Rezultatele pe Windows

- OpenUSD a deschis 129 de mesh-uri. Cele două exporturi ale carosabilului au 41.164 triunghiuri identice și o abatere maximă de 0,008 mm după conversia originii.
- Jolt 5.3.0 și Chrono 10.0.0 au găsit punctul din groapă la o abatere sub 1 mm față de mesh. Probele existente de deformare a terenului și suspensie au trecut separat.
- RX 6750 XT a randat carosabilul și terenul nativ la 1.600 × 1.000, cu 143.234 triunghiuri și două apeluri de desenare. În proba udă, p95 GPU a fost 0,603 ms în 40 de cadre offscreen.
- meshoptimizer a redus ACMR pentru asfalt de la 1,024 la 0,634. Un câștig în timp GPU rămâne neconfirmat.
