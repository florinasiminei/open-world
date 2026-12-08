# Audi Q3 F3 · studiul geometriei

Obiectivul este o caroserie la scară 1:1, cu suprafețe verificabile pentru Audi Q3 F3 SUV și panouri independente. Prima probă este perechea de portiere din stânga, împreună cu aripa față, montantul B, pragul, plafonul și panoul de sfert. Această etapă documentează referințele și verificările pentru modelare.

## Identitatea mașinii și sursele

Varianta de lucru este **Q3 F3 SUV, an de model 2025, 35 TDI S tronic 110 kW**. Înainte de modelare se fixează și pachetul exterior după o mașină-donor sau după identificarea ansamblului CAD. Fotografiile furnizate arată finisaje și configurații diferite. Sunt utile pentru verificarea vizuală și pentru localizarea detaliilor, iar conturul final al barelor și ornamentelor se verifică pe varianta aleasă. [Lista Audi pentru anul de model 2025](https://www.audi-mediacenter.com/de/publikationen/preislisten/preisliste-audi-q3-audi-q3-sportback-modelljahr-2025-801/download)

| Reper | Q3 35 TDI, fișă Audi din iulie 2024 |
| --- | ---: |
| Lungime | 4.485–4.495 mm |
| Lățime fără oglinzi | 1.849–1.853 mm |
| Lățime cu oglinzi | 2.024 mm |
| Înălțime | 1.594–1.633 mm |
| Ampatament la sarcină maximă | 2.677–2.679 mm |
| Ecartament față / spate | 1.584 / 1.576 mm |

Aceste intervale sunt verificări de scară. Se consemnează separat înălțimea și starea de încărcare a exemplarului ales. Planșa Audi din iulie 2018 indică 2.680 mm între axe și servește la verificarea profilului generației. Diferența dintre referințe face necesară înregistrarea sursei și a condițiilor fiecărei cote. [Fișa Audi 35 TDI, p. 2](https://uploads.audi-mediacenter.com/system/production/car_motorizations/1328/file_en/f338c5804a816bb6a4aa238aee097bf6af049296/eTD-Audi-Q3-35-TDI-S_tronic-110kW_240725.pdf#page=2) · [Planșa Audi din 2018](https://www.audi.com/en/publications/dimensions/dimensions-q3-1413/download)

| Sursă verificată | Ce susține pentru proiect |
| --- | --- |
| [QinTie CAD, pachet Audi Q3](https://qintie.gumroad.com/l/veifxz) | Candidat pentru inspecția unui extras. Listarea nu precizează generația și echiparea. Vânzătorul descrie fișierul 3DXML drept complet, versiunile CATIA și STEP drept parțiale și licența drept studiu personal și referință. Pentru integrare trebuie confirmate generația, suprafețele exterioare și dreptul de utilizare. |
| [3D Scan Garage, Audi Q3](https://www.3dscangarage.com/de/vehicles/audi/q3) | Furnizor de scanări la cerere. La verificare, pagina nu lista un scan Q3 disponibil. |
| [Studiul actual al portierei](FRONT-DOOR-STUDY.md) | Ansamblu Blender reconstruit din profil și fotografii. Adâncimea, profilul transversal și grosimile sunt estimări. Rigidizarea montajului păstrează forma studiului, deci păstrează și erorile sale de formă. |

În proiect nu a fost găsit un STEP, IGES, CATIA, 3DXML sau E57 pentru această mașină. Cotele și fotografiile publice nu stabilesc curbura 3D completă a portierei. Pentru validarea dimensională este necesar un CAD cu suprafețele exterioare sau o scanare metrică a exemplarului corect.

## Fluxul de modelare după confirmarea datelor

1. **Fixăm reperele comune.** Folosim planul median, axele roților și planul de sprijin al exemplarului închis. Înregistrăm poziția balamalelor și a zăvorului pe caroserie. Aliniem întregul vehicul rigid. Dacă intrarea e o scanare, semnalăm zonele fără acoperire, mai ales geamurile și suprafețele lucioase, și măsurăm independent câteva secțiuni și distanțe. [NIST, surse de eroare la scanerele 3D cu lumină structurată](https://www.nist.gov/publications/sources-errors-structured-light-3d-scanners)
2. **Construim suprafețele în ansamblu.** Importăm suprafețele CAD păstrând ierarhia, unitățile și transformările. Pentru un scan, refacem suprafețele NURBS de la secțiunile măsurate și curbele de caracter. Urmărim împreună linia umărului, coroana portierelor, pragul și rama geamurilor. Verificăm continuitatea tangentei și a curburii în zonele netede și păstrăm muchiile stilistice acolo unde reperul le arată. Folosim lumină neutră și dungi zebra pentru control vizual. [Autodesk Alias, suprafețe Class A](https://help.autodesk.com/cloudhelp/2020/ENU/Alias-Tutorials/files/GUID-64611955-D2CC-44F2-98F0-D4F1FE931D8B.htm)
3. **Separăm piesele pe rosturile măsurate.** Panoul exterior al portierei, rama, geamul, chederele, mânerul și structura interioară rămân piese proprii. Aripa, pragul, plafonul și panoul de sfert rămân vecini independenți. Controlăm lățimea rostului și diferența de nivel dintre suprafețele celor două panouri, inclusiv în colțurile ramei. Verificăm cursa balamalei pentru intersecții înainte de integrare. [Politecnico di Torino, măsurarea rostului și a diferenței de nivel pe caroserii](https://qualityengineering.polito.it/content/download/782/4340/file/2022_Kholkhujaev_IEEE_gap_flushness.pdf)
4. **Livrăm geometria verificabilă.** Păstrăm CAD-ul editabil, toleranța de discretizare și proveniența fiecărei piese. STEP se importă cu structura ansamblului prin OCCT/XDE, iar mesh-ul rezultat se discretizează cu limite liniare și unghiulare consemnate. Exportul Blender/GLB păstrează pivoții și locașurile existente, inclusiv `DoorFront_L`. [OCCT, import STEP](https://occt3d.com/dev/doc/overview/html/occt_user_guides__step.html) · [OCCT, discretizarea B-rep](https://occt3d.com/dev/doc/overview/html/occt_user_guides__mesh.html)

## Ce măsurăm înainte de texturi

- **Formă.** Comparăm suprafața vizibilă cu referința metrică în sistemul comun. Raportăm abaterea mediană, p95, maxima pe zone definite și procentul de suprafață acoperit de măsurători. Repetăm comparația după discretizare și export.
- **Aliniere.** Comparăm secțiuni transversale la montantul B, la umăr și la prag. Raportăm separat lățimea rostului și diferența de nivel de-a lungul muchiilor. Pragurile numerice se stabilesc după verificarea rezoluției și incertitudinii sursei, cu ținte de proiect consemnate separat de cotele Audi.
- **Aspect geometric și montaj.** Controlăm profilul, fața, spatele și îmbinările de aproape în randări neutre fără texturi. Verificăm montajul închis și pe cursa de deschidere. Prima acceptare acoperă portierele și panourile adiacente. Apoi aplicăm metoda barelor, capotei, plafonului și hayonului.

Texturile intră după acceptarea formei și montajului.

## Importul CAD și scena de inspecție

Instrumentele de mai jos lucrează într-un director de inspecție. STEP/XDE inventariază instanțele după calea de etichete și păstrează transformările ansamblurilor imbricate. Manifestul mapează explicit piesele, deoarece numele și etichetele diferă între surse.

```powershell
$cadTool = Join-Path $env:LOCALAPPDATA 'OpenGlobeToolchain/q3-ocp'
$env:PYTHONPATH = $cadTool
python native/vehicles/q3/stage_cad_geometry.py $step
python native/vehicles/q3/stage_cad_geometry.py $step --manifest $manifest --output $geometry
& $blender --background --python-exit-code 1 --python native/vehicles/q3/review_cad_geometry.py -- $geometry $reviewBlend --glb $reviewGlb --render
& $blender --background --python-exit-code 1 --python native/vehicles/q3/compare_cad_geometry.py -- $geometry $reviewGlb $report
```

Mediul Windows folosește Python 3.12 și `cadquery-ocp-novtk==7.9.3.1` instalat în directorul `q3-ocp`. Manifestul JSON conține `vehicle` cu valoarea `Audi Q3 F3 SUV`, `source_kind` cu `vehicle_cad` sau `synthetic_fixture`, descrierea `reference`, `origin_mm`, `axes` și `slots`. Originea trebuie indicată în coordonatele CAD. `axes` conține trei axe sursă distincte, date ca vectori semnați, cheile fiind `right`, `forward` și `up`. La orientare identică se folosesc vectorii `[1,0,0]`, `[0,1,0]` și `[0,0,1]`. `slots` asociază fiecăruia dintre cele șapte locașuri din inventar o listă de identificatori `id`.

Exportul de inspecție folosește metri și păstrează piesele pe locașuri separate. Scena neutră poate fi randată din profil și din două unghiuri oblice. Raportul compară în ambele sensuri suprafețele care au același `slot`, prin eșantionare după arie. Acceptă o a doua transcriere JSON, o scenă Blender sau un GLB cu proprietățile `slot` păstrate. Referința raportului este mesh-ul discretizat din STEP. Valoarea maximă este maxima din eșantioane. Opțiunea `--max-p95-mm` poate impune pragul după alegerea referinței. Măsurarea rosturilor și diferența de nivel cer repere suplimentare de-a lungul muchiilor.

**Verificare efectuată.** Un STEP sintetic cu șapte instanțe curbate, un subansamblu, translații și o schimbare de axe a parcurs OCCT → Blender → GLB → Blender. Comparația a folosit 4.000 de eșantioane pe locaș și pe sens, cu o abatere maximă eșantionată de aproximativ 0,003 mm. Deplasarea deliberată cu 5 mm a unei instanțe a depășit pragul sintetic de 1 mm numai pentru locașul modificat. Rezultatele verifică transferul și detecția abaterii pe geometrie sintetică. Fișierele din joc folosesc încă modelul publicat anterior și așteaptă geometria Q3 măsurabilă.

## Vehicule alternative cu STEP listat online

Pentru fișiere gratuite verificate local și pentru modelele trimise ulterior, vezi [sursele CAD și scanările pentru OpenGlobe](../CAD-SOURCES.md).

| Model | Ce declară furnizorul | Ce trebuie verificat în fișier |
| --- | --- | --- |
| Tesla Model 3 | Reconstrucție după scanarea unui vehicul real. STEP cu suprafețe și solide. Sunt listate portierele, capota, aripile, barele și luminile. | Versiunea exactă, structura ansamblului și drepturile de utilizare în joc. [QinTie CAD](https://qintie.gumroad.com/l/mleutr) |
| Toyota Hilux VIGO | Pachet cu fișiere STP, CATIA și ansamblu 3DXML complet. Furnizorul listează șasiul și finisajele interioare și exterioare. | Care panouri exterioare sunt prezente în STEP, structura lor și licența pentru assetul derivat. [QinTie CAD](https://qintie.gumroad.com/l/cnxfgo) |
| Suzuki Jimny | Reconstrucție după scanare, cu STP, portiere, capotă, aripi și hayon. Corpul principal al barei față lipsește. | Setul poate fi studiat conform licenței afișate. Aceasta limitează utilizarea la studiu personal și referință. [QinTie CAD](https://qintie.gumroad.com/l/swayd) |

Listările au fost consultate la 1 decembrie 2026. Arhivele comerciale nu au fost importate sau măsurate. Tesla Model 3 are cea mai explicită descriere a suprafețelor STEP și a panourilor relevante pentru prima inspecție.
