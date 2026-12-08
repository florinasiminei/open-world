# Vehicle4em în OpenGlobe

Studiile au ca sursă modelele STEP ale lui Fabio Freschi, Luca Giaccone, Vincenzo Cirimele și Luigi Solimene, publicate sub licență MIT. Datele au fost simplificate pentru simulări electromagnetice. Studiile Blender și GLB sunt generate în `build/Vehicle4em` pentru inspecție. [Setul de date](https://github.com/cadema-PoliTO/vehicle4em) · [Licența MIT](LICENSE)

## Fiat 500

Manifestul mapează 17 corpuri CAD la 13 locașuri. Caroseria, parbrizul, luneta, cele patru geamuri laterale și inserțiile din spate au locașuri distincte. Fiecare locaș de roată conține janta și anvelopa ca două mesh-uri fiu. Pivoții roților provin din centrele limitelor jantelor în STEP. Panourile metalice, inclusiv portierele, capota și hayonul, sunt integrate în corpul comun. Pivoții lor și geometria detașabilă rămân indisponibile.

Manifestul corectează cu `0.001` unitatea declarată de fișier. După conversie, limitele exacte ale modelului dau aproximativ 3.555 mm lungime și 2.292 mm între centrele roților. Fișa Fiat dă 3.546 mm și 2.300 mm pentru varianta de comparație. Datele justifică unitatea de lucru în metri și oferă o verificare a mărimii generale. Abaterile locale ale panourilor rămân necunoscute. [Fișa tehnică Fiat](https://www.media.stellantis.com/em-en/download-model-document/165#page=1)

## Portiere din versiunea jucabilă

BMW X6, Mini Cooper și Iveco Daily folosesc panourile din exportul CAD. La Fiat, `stage_fiat_doors.py` așază un contur pe proiecția laterală a caroseriei integrate, decupează triunghiurile de pe ambele laturi, interpolează normalele la decupaj și adaugă grosime panourilor mobile. Exportul jucabil `fiat-500-doors.glb` folosește geamurile laterale din același STEP. Forma conturului și axa balamalei sunt calibrate pe geometria disponibilă.

```powershell
& $blender --background --factory-startup --python-exit-code 1 --python native/vehicles/vehicle4em/stage_fiat_doors.py -- build/Vehicle4em/fiat-500.glb build/Vehicle4em/fiat-500-doors.glb
```

`cad_front_door.gd` rotește piesele în jurul balamalei și furnizează punctele de trecere către scaun și sol. Panourile și geamurile se mută pe balamale în coordonatele locale ale caroseriei. `check_cad_door_alignment.gd` compară poziția și orientarea pieselor închise cu exportul CAD și confirmă revenirea la acea poziție după deschidere. Comenzile de condus revin după închiderea portierei.

## Import și export

Rulați din rădăcina `OpenGlobe`. `$step` indică originalul `FIAT_500.stp` din [dosarul public STEP](https://drive.google.com/drive/folders/1SFbAmb3avoGVh910AFh3TFxhxooZt2_5). Comenzile folosesc Python 3.12 cu `cadquery-ocp-novtk==7.9.3.1` și Blender 4.5. Alegeți un director de ieșire cu nume noi pentru fiecare export necesar.

```powershell
$env:PYTHONPATH = Join-Path $env:LOCALAPPDATA 'OpenGlobeToolchain/q3-ocp'
$blender = Join-Path $env:LOCALAPPDATA 'OpenGlobeToolchain/blender-4.5.15-windows-x64/blender.exe'
$out = New-Item -ItemType Directory -Force 'build/Vehicle4em-review'
$geometry = Join-Path $out.FullName 'fiat-500-geometry.json'
$blend = Join-Path $out.FullName 'fiat-500.blend'
$glb = Join-Path $out.FullName 'fiat-500.glb'
$report = Join-Path $out.FullName 'fiat-500-comparison.json'
python native/vehicles/q3/stage_cad_geometry.py $step --manifest native/vehicles/vehicle4em/fiat-500.json --output $geometry --linear-mm 1 --angular-deg 10
& $blender --background --python-exit-code 1 --python native/vehicles/q3/review_cad_geometry.py -- $geometry $blend --glb $glb --render
& $blender --background --python-exit-code 1 --python native/vehicles/q3/compare_cad_geometry.py -- $geometry $glb $report --samples-per-slot 500 --max-p95-mm 0.1
```

- `length_scale` convertește coordonatele importate de Open Cascade la milimetri corectați. `origin_mm` este în sistemul sursei după această corecție. `pivots_mm` este în sistemul vehiculului, cu `+X` spre dreapta, `+Y` spre față și `+Z` în sus.
- `--split-compounds` expune separat copiii geometriei compuse, păstrând orientarea și transformarea din STEP. Folosiți aceeași opțiune la inventar și la export când manifestul folosește identificatori cu `#`. BMW X6 și Mini Cooper folosesc această opțiune. Iveco Daily are deja instanțe de ansamblu individuale.
- `allow_partial_mesh` este o opțiune explicită pentru inspecția surselor cu fețe pe care OCCT nu le discretizează. Numărul de fețe omise se consemnează în JSON, Blender și GLB. Importul strict rămâne implicit. O trecere la verificarea GLB măsoară transferul față de aceleași triunghiuri, fără a evalua fețele CAD omise.
- Locașurile sunt noduri denumite sub `VehicleCAD`, cu mesh-uri locale. Numele de locaș se păstrează la export. Locașurile fără pivot în manifest sunt marcate în metadate, pentru a putea fi tratate separat dacă intră în sistemul `VehicleMounts`.

## Rezultatele conversiei

| Model | Mesh-uri în GLB | Locașuri | Fețe CAD omise |
| --- | ---: | ---: | ---: |
| Fiat 500 | 17 | 13 denumite, patru cu pivoți | 3, în `BodyCore` |
| BMW X6 | 20 | 20 de identificatori de inventar | 2 |
| Mini Cooper | 45 | 45 de identificatori de inventar | 0 |
| Iveco Daily | 42 | 42 de identificatori de inventar | 0 |

GLB-ul Fiat a fost reimportat în Blender și comparat în ambele sensuri cu geometria discretizată, cu 500 de eșantioane pe locaș și pe sens. Cel mai mare p95 pe locaș a fost de aproximativ 0,00017 mm. Proba sintetică existentă pentru Q3 a trecut același flux pe toate cele șapte locașuri.

## Probă de condus pe DN7C

Din rădăcina `OpenGlobe`, `./Porneste-Balea.cmd` pornește scena curentă la 2560 × 1440, pe Vulkan, pe DN7C. **B** sau **Esc → Alege mașina** deschide selectorul pentru Fiat 500, BMW X6, Mini Cooper și Iveco Daily. **F1–F4** schimbă direct vehiculul. La schimbare, mașina nouă pornește în staționare pe carosabilul din apropiere, în sensul de mers al mașinii vechi. Când nu există un punct de traseu suficient de aproape, revine la punctul de plecare al sesiunii. **W** accelerează, **S** frânează și trece în marșarier la viteză mică, **A/D** virează și **Space** acționează frâna de mână. **V** schimbă unghiul, iar **C** sau rotița schimbă distanța camerei. **R** resetează poziția. **M** deschide atlasul.

`cad_drive_vehicle.gd` poziționează corpurile originale în jurul axelor măsurate din geometrie. Roțile independente sunt montate pe butucii controllerului Bâlea, cu direcție, rotație și cursa suspensiei. La Iveco, două solide fixe care includeau geometrie de roată sunt ascunse în proba de condus pentru a evita afișarea dublă. Tracțiunea este configurată față pentru Fiat și Mini, integrală cu distribuție fixă pentru BMW și spate pentru Iveco.

## Calibrare din fișele constructorilor

| Referință din catalog | Masă simulată | Cuplu maxim | Putere maximă | Bracaj | Reper 0–100 km/h | Viteză maximă de catalog |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Fiat 500 1.2 FIRE 69 Dualogic | 975 kg | 102 N·m la 3.000 rpm | 51 kW la 5.500 rpm | 9,3 m | 12,9 s | 160 km/h |
| BMW X6 F16 xDrive30d | 2.140 kg | 560 N·m la 1.500–3.000 rpm | 190 kW la 4.000 rpm | 12,8 m | 6,7 s | 230 km/h |
| Mini Cooper R56 1.6, manuală | 1.150 kg | 160 N·m la 4.250 rpm | 90 kW la 6.000 rpm | 10,7 m | 9,1 s | 203 km/h |
| Iveco Daily MY2012 2.3 Euro 5 | 2.500 kg estimat | 350 N·m la 1.500 rpm | 107 kW la 3.600 rpm | — | — | — |
| Audi Q3 F3 35 TDI S tronic, profil separat | 1.655 kg | 360 N·m la 1.600–2.750 rpm | 110 kW la 3.000–4.200 rpm | 11,8 m | 9,3 s | 203 km/h |

- Pentru Fiat am adăugat 75 kg la masa DIN a hatchback-ului Dualogic (900 kg). Fișa europeană furnizează motorul, masa și bracajul, iar catalogul japonez furnizează rapoartele Dualogic. [Fiat Europa](https://www.media.stellantis.com/em-en/download-model-document/165) · [Fiat Japonia](https://dl.stellantisjapan.jp/data/fiat/catalog/FIAT500-500C.pdf#page=13)
- Mini și X6 folosesc masele UE și `CdA` din fișe, 0,64 și 0,9056 m². Mini folosește rapoartele cutiei manuale cu schimbare automată în joc. Distribuția fixă a cuplului pentru X6 aproximează sistemul xDrive. [MINI Cooper, septembrie 2010](https://www.press.bmwgroup.com/global/article/attachment/T0085035EN/130566#page=49) · [BMW X6, iunie 2014](https://www.press.bmwgroup.com/south-africa/article/attachment/T0182787EN/269051#page=30) · [Fișa BMW X6, arhivă PDF](https://www.australiancar.reviews/_pdfs/BMW_X6_F16_PressKit_201406.pdf#page=30)
- Iveco folosește șase rapoarte FPT 2840.6 / ZF 6AS400 și raportul de marșarier al cutiei. Raportul punții de 3,55, masa, capătul superior al platoului de cuplu și limita de viteză sunt estimări ale prototipului. [Iveco Daily MY2012, pp. 21–23](https://www.iveco.com/-/media/IVECOdotcom/France/Press/PressKits/Daily_2012.pdf?rev=-1#page=21)
- La Audi, curba atinge puterea nominală la începutul intervalului publicat. Rapoartele totale existente păstrează asocierea estimată între trepte și cele două reduceri finale. [Audi Q3 35 TDI FWD, iulie 2024](https://uploads.audi-mediacenter.com/system/production/car_motorizations/1328/file_en/f338c5804a816bb6a4aa238aee097bf6af049296/eTD-Audi-Q3-35-TDI-S_tronic-110kW_240725.pdf?1721896543=&disposition=attachment)

Rapoartele CAD înscrise în profil sunt produsul dintre raportul treptei și raportul final, inclusiv în marșarier. Curba la sarcină maximă interpolează cuplul între punctele publicate și îl plafonează prin `P / ω`. Turația de cuplare la plecare rămâne un reglaj separat. Bracajul folosește geometria Ackermann cu ampatamentul, ecartamentul și lățimea pneului din model, interpretând diametrul de catalog ca traseul marginii exterioare a pneului. Unghiul rezultat este o estimare de parcare. Diametrul la sol depinde și de alunecarea reală din simulare. Masele pe punți, inerțiile, amortizoarele și caracteristicile anvelopelor rămân estimări.

Timpii de mai sus sunt repere OEM. Revizia a trecut verificarea de compilare a scripturilor în Godot 4.5.1. Comportamentul noilor profile pe traseu și timpii din joc rămân de măsurat.

## Rezultate istorice de rulare

Proba Jolt pe plan a verificat contactul, accelerația, virajul și oprirea. După trei secunde cu accelerația la 75%, Fiat a ajuns la 11,3 km/h, BMW la 35,2 km/h, Mini la 17,3 km/h și Iveco la 16,1 km/h. Toate au avut patru contacte, au răspuns la viraj și s-au oprit sub 0,03 km/h în probă. Sesiunea Bâlea a pornit la 120 Hz fizică, pe RX 6750 XT cu Vulkan Forward+.

## Accelerația în viraj și camera

Profilele CAD folosesc cuplarea la plecare și turații de schimbare configurate pe vehicul. La Fiat și Mini, motorul aspirat livrează cuplul fără întârzierea generică de supraalimentare. Distribuția pe punte folosește sarcina și aderența fiecărei anvelope, forța laterală din pasul precedent și alunecarea pe fiecare roată. Solverul anvelopei limitează forțele longitudinale și laterale combinate.

La 3 m/s, pe asfalt plan, slalomul durează 3 s cu accelerație apăsată și inversarea direcției la fiecare 0,25 s. Înainte și după corecția din controlul tracțiunii, viteza finală măsurată a fost următoarea.

| Mașină | Înainte | După |
| --- | ---: | ---: |
| Fiat 500 | 4,57 m/s | 7,44 m/s |
| BMW X6 | 14,31 m/s | 16,72 m/s |
| Mini Cooper | 4,39 m/s | 7,33 m/s |
| Iveco Daily | 9,86 m/s | 11,30 m/s |

Verificarea `check_vehicle_contact.gd` include manevra de viteză mică alături de frânarea combinată, transferul de sarcină și slalomul la viteză mai mare.

## Banc de probe pentru masă, aderență și transmisie

`check_vehicle_matrix.gd` exportă două fișiere. `reference.csv` are 4.200 de combinații calculate pe baza profilurilor. Acoperă turația la viteză dată, viteza de schimbare pentru fiecare raport, forța de tracțiune la cuplu maxim, limita laterală, distanța minimă teoretică de frânare și pragul static aproximativ de răsturnare. Sunt repere de calcul, bazate pe coeficienții din modelul de anvelopă. `jolt.csv` măsoară separat 384 de manevre la 120 Hz pe asfalt uscat, ud, pietriș și zăpadă, cu pante de −8%, 0% și +8% și două stări de încărcare.

În probe, sarcina opțională se plasează în spatele cabinei. Motorul fizic recalculează centrul de masă și inerția în jurul celor trei axe prin teorema axelor paralele, apoi recalculează fracția statică pe puntea față din pozițiile punților. Schimbarea treptelor în DN7C se bazează pe viteza mașinii. Viteza roților contribuie în continuare la turația motorului și la calculul cuplului. Raporturile furnizate de fișele constructorilor intră direct în calcule. Masa, înălțimea centrului de greutate și raportul final pentru Iveco rămân estimări unde lipsesc măsurători.

```powershell
& $godot --headless --path . --fixed-fps 120 --script res://native/transfagarasan/check_vehicle_matrix.gd
python native/transfagarasan/compare_vehicle_matrix.py $currentCsv --baseline $baselineCsv
```

Opțiunile scriptului se dau după `--`. `--quick` rulează 64 de manevre Jolt, `--reference-only` generează formulele, iar `--output=<director>` stabilește destinația.

Rularea completă a validat 384 de manevre. Dintre cele 64 de cazuri comune cu rularea de dinaintea corecției de transmisie, slalomurile BMW X6 au avut două schimbări mai puțin, iar cele Iveco patru schimbări mai puțin. Pe plat, sarcina de probă de 400 kg a ridicat centrul de masă al Iveco de la 0,740 la 0,779 m și a redus sarcina măsurată pe puntea față de la 54,1% la 47,2%. Pragul de rotație folosit pentru viraj pe zăpadă depinde de aderența disponibilă.

Tastele de condus actualizează intrarea fără să repoziționeze camera. Modul CAD interpolează mișcarea mașinii între pașii fizici de 120 Hz, iar camera urmărește poziția interpolată la fiecare cadru. Resetarea și schimbarea vehiculului reașază camera și reinițializează interpolarea. [Documentația Godot 4.5](https://docs.godotengine.org/en/4.5/tutorials/physics/interpolation/2d_and_3d_physics_interpolation.html)

Am comparat setările anterioare cu cele noi pe plan, la trei secunde de accelerație 75%. Pentru viraj, fiecare pereche pornește cu aceeași viteză și aceeași intrare de direcție. Toate valorile din tabel sunt în km/h.

| Model | După 3 s de la plecare | Intrare în viraj | După 3 s în viraj |
| --- | ---: | ---: | ---: |
| Fiat 500 | 11,3 → 24,6 | 28 | 37,3 → 40,1 |
| BMW X6 | 35,2 → 40,7 | 46 | 59,2 → 61,5 |
| Mini Cooper | 17,3 → 31,5 | 35 | 46,4 → 48,1 |
| Iveco Daily | 16,1 → 24,3 | 36 | 47,1 → 47,1 |

Verificarea automată a confirmat patru roți în contact în fiecare viraj și a verificat că apăsările W, A, S și D nu schimbă transformarea camerei în handlerul de tastatură. Efectul vizual al corecției rămâne de verificat interactiv pe DN7C.

Audi A6 rămâne candidat pentru același flux după obținerea fișierului STEP. Rezultatele inventarului GrabCAD sunt în [lista surselor](../CAD-SOURCES.md).
