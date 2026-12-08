# Surse CAD și scanări pentru OpenGlobe

Verificare din 1 decembrie 2026. Criteriul pentru primul ansamblu modular este geometria exterioară la scară verificabilă, cu rosturi vizibile și corpuri care pot fi asociate individual portierelor, capotei, aripilor, plafonului, barelor și hayonului. Pivoții și balamalele se verifică separat. Un fișier STEP sau un număr de corpuri nu demonstrează singur acoperirea panourilor.

## STEP descărcat și importat

Politecnico di Torino a publicat patru fișiere STEP în setul Vehicle4em. Articolul confirmă că licența MIT acoperă setul cu fișiere CAD. Modelele sunt adaptate simulărilor electromagnetice, cu simplificări precum îndepărtarea mânerelor și a ștergătoarelor. Am descărcat cele patru fișiere, am verificat semnătura STEP și le-am importat cu OCCT/XDE, folosind inventarul proiectului. [Proiectul Vehicle4em](https://github.com/cadema-PoliTO/vehicle4em) · [Articolul și licența setului](https://iris.polito.it/handle/11583/3016928) · [Dosarul public STEP](https://drive.google.com/drive/folders/1SFbAmb3avoGVh910AFh3TFxhxooZt2_5)

| Fișier | Dimensiune | Intrări la nivel de piesă în XDE | SHA-256 |
| --- | ---: | --- | --- |
| [FIAT_500.stp](https://drive.google.com/file/d/1mnnZQuSQwUTqSqg867lDo0HKjg-X1vEz/view) | 146.837.706 B | 17 intrări și 17 solide, toate cu eticheta `SOLID` | `de4bc128f2a71583c02a5b6456903508787cb1bc765e703300d4c6c3ca654293` |
| [IVECO_DAILY.stp](https://drive.google.com/file/d/1kOCKm4LZ2Y3OQF9d4XD1K60SBModUFmn/view) | 4.128.793 B | 42 de intrări și 42 de solide, toate cu eticheta `SOLID` | `6df38c3421f38b7137975534c5fa3369dbc63a411304a18ec265604d0815ee72` |
| [BMW_X6.STEP](https://drive.google.com/file/d/1jfIyC-FEgwJ3AyTw26VpaKvXacxKZmQj/view) | 9.866.638 B | O intrare `Bmw`, cu 20 de solide topologice în interior | `bcb92bd809e783ea05b9d69698cf0d1b1fb4c0775897282a2114596a1cc05879` |
| [MINI_COOPER.STEP](https://drive.google.com/file/d/1ene53Dq9CcHHlyQDuDYQ97RMHxMwn49D/view) | 30.462.844 B | O intrare `Mini_cooper`, cu 45 de solide topologice în interior | `581ca6ff4ae03bca937a01ef4957f37fde95e2271c2e7bc07c5280d3143faaeb` |

Fiat 500 este candidatul de autoturism pentru identificarea manuală a corpurilor din STEP. Iveco Daily oferă 42 de intrări pentru verificarea fluxului de ansamblu. Importul de inventar verifică lizibilitatea și ierarhia, iar identificarea suprafețelor vizibile, a rosturilor și a reperelor de montaj se face pe geometrie.

Verificarea dimensională în OCCT a găsit o problemă de scară la Fiat și Iveco. STEP-urile declară unitatea metru, iar dimensiunea maximă după import rezultă de aproximativ 3,56 km pentru Fiat și 5,67 km pentru Iveco. Factorul candidat de corecție este `0.001` pentru aceste două fișiere. El trebuie confirmat pe cotele variantei înainte de export, inclusiv lungimea și ampatamentul. BMW și Mini au dimensiuni maxime de 4,909 m și 3,723 m după import.

## Modelele trimise de Florin

| Model | Verificare în catalog | Implicație pentru OpenGlobe |
| --- | --- | --- |
| [Audi A6 Sedan 2025 Replica](https://grabcad.com/library/2025-audi-a6-sdean-replica-1) | João de Carvalho a publicat `General assembly - Perspective view.step`. Previzualizarea autorului arată caroseria, geamurile și roțile asamblate din mai multe unghiuri. [Video de prezentare](https://youtu.be/4OA3aVsuXgE) | Candidatul mai promițător dintre cele două pentru import. Cererea anonimă de acces la fișier a primit HTTP 403. Structura STEP, panourile și dimensiunile rămân de verificat. |
| [BMW Z4 BODY](https://grabcad.com/library/bmw-z4-body-1) | Sudish Kumar descrie o caroserie modelată în Fusion 360 cu unelte de suprafețe. Singurul fișier geometric listat este `bmw z4 body v1.f3d`. | Referință de modelare. Fluxul STEP are nevoie de un export din Fusion 360. Descărcarea anonimă a primit HTTP 403, iar structura panourilor rămâne neconfirmată. |

Licența implicită GrabCAD acoperă utilizarea locală privată și necomercială. Pentru utilizarea comercială, ghidul platformei cere permisiunea autorului. [Ghidul GrabCAD privind utilizarea modelelor](https://help.grabcad.com/article/246-how-can-models-be-used-and-shared?locale=en)

## Scanări și modele de simulare

| Sursă | Date și limitări |
| --- | --- |
| [Trabant, 3dhdscan](https://sketchfab.com/3d-models/trabant-bakelite-car-d907bcd7b796449eb8d00615357445af) | Fotogrammetrie din 1.143 de fotografii, 93.323 de fețe, descărcare listată și licență CC BY 4.0 confirmate în metadate. Autorul menționează zone lipsă în interior. Scara și separarea panourilor nu au fost validate. |
| [Lada 2103 din 1973, Mike_McLaren](https://sketchfab.com/3d-models/lada-2103-73-d8d559af1fdc4381b8811bcf1f586631) | Scanare listată cu aproximativ 40.300 de triunghiuri și licență CC BY. Candidat pentru referință de formă, cu scara neconfirmată. |
| [Porsche 911 modificat, racecarscans.com](https://racecarscans.com/downloads/porsche-911-full-body-scan/) | Scanare brută a caroseriei într-o singură bucată, 9.905.228 de triunghiuri. Licența afișată limitează utilizarea la realizarea de piese pentru propria mașină. |
| [Toyota Yaris 2010, NHTSA/NCAC](https://www.nhtsa.gov/crash-simulation-vehicle-models) | Arhiva oficială a fost descărcată și inventariată. Modelul LS-DYNA în milimetri conține piese denumite pentru foile exterioare și interioare ale celor patru portiere, balamale, geamuri, capotă, aripi, plafon, bare și panourile din spate. README-ul exclude ansambluri de interior precum bordul, scaunele și direcția. Modelul este o sursă de cercetare pentru structură și deformare, iar drepturile de redistribuire în joc nu au fost confirmate. |
| [7V-Scanario](https://github.com/UniBwTAS/7V-Scanario) | Set de scanări care include Audi A6 break, Audi Q8 și BMW Seria 1 E87. Autorii precizează că licența se acordă la cerere. |

Importul în Blender și conversia în GLB sunt documentate în [fluxul Vehicle4em](vehicle4em/README.md). Verificarea unui vehicul pentru joc cere atribuirea panourilor la locașurile runtime și confirmarea pozițiilor de montaj. Pașii de măsurare sunt consemnați în [studiul geometriei](q3/GEOMETRY-STUDY.md).
