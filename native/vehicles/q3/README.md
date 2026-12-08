# Audi Q3 F3 · model și banc mecanic

[Studiul geometriei](GEOMETRY-STUDY.md) documentează referințele dimensionale, datele CAD și criteriile de verificare înainte de texturare.

Piesele noi cu geometrie proprie, grosime și detalii pe ambele fețe sunt în [studiile independente](COMPONENT-STUDIES.md). Aceste studii au exporturi Blender și GLB proprii.

Asset-ul editabil este un model Blender al Q3 F3 SUV. Revizia folosește poza albastră din față și poza albă din spate furnizate în conversație. Referințele au ghidat curbura frontului, grila octogonală, semnătura farurilor, montantul C, stopurile care traversează îmbinarea hayonului, ștergătorul și difuzorul. Materialele și geometria sunt produse în Blender. Modelul rămâne o reconstrucție vizuală și are nevoie de retopologie manuală pentru fidelitate de scanare.

Cotele de lucru pentru varianta mecanică sunt 4,485 m lungime nominală, 1,849 m lățime nominală, 2,678 m ampatament, ecartament 1,584 / 1,576 m și anvelope 215/65 R17. Pivoții roților sunt separați. Fotografia din spate prezintă un ornament quattro. Configurația mecanică de referință rămâne 35 TDI cu tracțiune față. [Fișa Audi 35 TDI S tronic](https://uploads.audi-mediacenter.com/system/production/car_motorizations/1328/file_en/f338c5804a816bb6a4aa238aee097bf6af049296/eTD-Audi-Q3-35-TDI-S_tronic-110kW_240725.pdf) · [Planșă de dimensiuni Audi Q3 F3](https://www.audi-mediacenter.com/en/publications/dimensions/dimensions-q3-1413/download) · [Unghiul posterior furnizat](https://platform.cstatic-images.com/in/v2/stock_photos/c295678c-82e7-4eb2-9c07-2bfc62ff49ed/d02aedcb-0b3d-435d-97d1-88a896ca06d8.png)

## Export

```powershell
& $blender --background --python-exit-code 1 --python native/vehicles/q3/build_q3.py -- build/Audi-Q3-F3
& $blender --background build/Audi-Q3-F3/Audi-Q3-F3.blend --python-exit-code 1 --python native/vehicles/q3/export_q3_parts.py -- build/Audi-Q3-F3/parts --preview
Copy-Item native/assets/openusd/Balea.usda build/Audi-Q3-F3/Balea.usda
```

Fișierele exportate sunt `Audi-Q3-F3.blend`, `Audi-Q3-F3.glb`, `Audi-Q3-F3.usdc` și trei imagini de studio. Blender editează scena în metri, cu +Y înainte și +Z sus. Exportul glTF transformă coordonatele la Y-up. USD păstrează scena Z-up.

Al doilea pas exportă 25 de GLB-uri individuale în `parts/` la poziția lor de montaj. Verifică dimensiunile celor patru pneuri, ampatamentul și ecartamentul, numărul de mesh-uri exportate și mișcarea separată a portierelor și hayonului. `parts.json` listează obiectele și dimensiunile. Opțiunea `--preview` generează `Q3-exploded.png`. [Comparația pe piese cu COREVIS](COREVIS.md)

## Ansamblul pentru proba Bâlea

`assemble_q3_runtime.py` folosește caroseria Blender drept referință de montaj. Importează toate mesh-urile din fiecare studiu de portieră, inclusiv panoul ștanțat, rama, chederele, geamul, mânerele, balamalele și interiorul. Portiera din `source/Q3-Front-Door-Study/door-edge.png` intră pe balamaua față stânga. Transformarea potrivește punctele de montaj pe caroserie, păstrează obiectele separate și scrie fișierul-sursă și numele pieselor în metadatele GLB. Modulul `q3_front_detail.py` așază soclurile farurilor, lentilele, proiectoarele, grila și prizele de aer pe aceeași suprafață curbată. În spate, lămpile fixe sunt apropiate de segmentele de hayon la rostul dintre ele.

```powershell
& $blender --background --threads 2 --python-exit-code 1 --python native/vehicles/q3/assemble_q3_runtime.py -- build --preview
```

`source/Q3-assembled.blend` păstrează piesele și pivoții editabili, cu patru roți de 19″ montate la ampatamentul și ecartamentele nominale. `Q3-body.glb` conține caroseria la scară metrică. `Q3-wheel-17.glb` conține ansamblul de 17″ centrat pe butuc, pentru schimb în joc. Opțiunea `--preview` generează vederile din față, lateral și spate, plus detaliul cu portiera față stânga deschisă. Rosturile și proporțiile sunt ajustate vizual pe baza fotografiilor și a [planșei Audi](https://www.audi.com/en/publications/dimensions/dimensions-q3-1413/download).

Scriptul publică `body.glb`, `wheel-17.glb` și `wheel-19.glb` în `assets/vehicles/q3`. Bâlea și Meridian citesc aceste trei fișiere prin catalogul comun `vehicles/q3_parts.gd`. Executabilul Meridian le împachetează la export. Scenele și studiile Blender din `build` sunt surse de lucru pentru reexport.

### Panouri, materiale și montaj

| Componentă | În ansamblul Blender | În joc |
| --- | --- | --- |
| Capotă, aripi și panouri de sfert | Mesh-uri separate cu origini de montaj. Capota are grosime și rost la contur. | Capota vopsită și cea din carbon au exporturi GLB independente, la același pivot. Aripile și panourile de sfert au locașuri proprii. |
| Portiere, plafon, bare și hayon | Patru portiere din studiile Blender, plafon separat, bară față și spate separate, hayon cu lunetă. | Locașuri pentru fiecare ansamblu. Portiera șoferului se deschide la oprire. |
| Interior, faruri și stopuri | Interior separat, cu mocheta și scaunele în același grup. Farurile și lămpile fixe sunt ansambluri separate. | Locașuri pentru montaj. Stopurile preiau starea de frânare. Schimbul lor prin meniu rămâne deschis. |
| Roți, motor și suspensie | Două seturi GLB de roți. | Roțile folosesc `WheelSpec`. Motorul și suspensia au profiluri editabile `EngineSpec` și `SuspensionSpec` care schimbă simularea. Modelele 3D de motor și suspensie rămân de construit. |

Biblioteca Blender păstrează vopsea auto cu lac, sticlă, cauciuc, crom, plastic, piele și fibră de carbon. Capota din carbon exportă o textură twill și coordonate UV. `VehicleMounts` înlocuiește conținutul unui locaș păstrând transformarea de montaj. Pentru o altă mașină se furnizează propriile locașuri GLB și resurse de configurare. Variantele actuale sunt configurate pentru Audi.

Adaugă `--panel-preview` comenzii de export pentru vederea explodată `panels-preview.png`. Scena Blender salvată și GLB-ul pentru joc păstrează montajul închis.

La finisarea caroseriei, rama, chederul și geamul fiecărei portiere se ajustează împreună pentru un contur vizibil mai îngust. Bara față include racorduri 3D către aripi. Emblema și suportul plăcuței spate se așază pe suprafața efectivă a hayonului. Vederile cu mașina asamblată se regenerează cu `--preview`.

## Chrono

`chrono_rig.cpp` folosește core-ul 10.0.0 pentru a testa o masă suspendată de 1.655 kg, localizată de banc în planul orizontal. Patru elemente TSDA răspund la un obstacol de 96 mm și la o treaptă de presiune. Testul verifică separat un contact SMC/Bullet cu o sferă. Cotele mecanice și inerțiile estimate sunt parametri ai bancului. Următoarele componente sunt Chrono Vehicle, modelul de pneu calibrat, sol SCM/DEM și elementele structurale FEA.

```powershell
cmake -S native -B build/native -DOPENGLOBE_CHRONO=ON "-DChrono_DIR=$chronoCmake"
cmake --build build/native --config Release --target q3_chrono_rig
ctest --test-dir build/native -C Release -R chrono_q3_rig --output-on-failure
```

[Integrare CMake pentru Chrono](https://api.projectchrono.org/10.0.0/tutorial_install_project.html) · [Arhitectura motorului](../../ARCHITECTURE.md)
