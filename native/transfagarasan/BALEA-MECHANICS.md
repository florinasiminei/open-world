# Bâlea · compunerea mecanicii vehiculului

## Alunecare combinată și camera de urmărire

Controllerul Jolt folosit de Fiat 500, BMW X6, Mini Cooper și Iveco Daily primește comenzile la 120 Hz, inclusiv rampele digitale ale pedalelor, direcția, Auto Hold și cuplarea marșarierului. Camera păstrează ceasul de randare. Profilurile folosesc date publicate pentru motor, transmisie și, unde există, masă și bracaj. Aderența la limită, amortizarea și inerțiile sunt încă estimări. Valorile din probele de mai jos provin din revizii anterioare calibrării OEM. [Fișe și valori folosite în profiluri](../vehicles/vehicle4em/README.md#calibrare-din-fișele-constructorilor)

Raportul longitudinal folosește diferența `ωr − Vx`, normalizată la maximul dintre viteza periferică, viteza longitudinală și 1,8 m/s. Semnul este în cadrul roții, iar ABS și diferențialul îl interpretează relativ la sensul de rulare. Unghiul lateral pornește din `atan2(Vy, |Vx|)` cu prag la viteză foarte mică și relaxare pe o lungime de 0,38 m. Saturația netedă combină tracțiunea, frânarea și virajul sub aceeași limită de aderență. `wheel_slip_ratios` și `wheel_slip_angles_rad` expun valorile în ordinea față stânga, față dreapta, spate stânga, spate dreapta.

Amprenta roții folosește o semilungime de 11 cm și umeri rotunjiți. Umbra mică urmează punctul de contact și se estompează când roata se descarcă. Orbita coborâtă cu mouse-ul apropie și strânge ușor cadrul, cu o degajare de aproximativ 36 cm peste carosabil plan.

Rigiditatea longitudinală folosește forța pe unitate de raport de alunecare. Solverul include o lungime de relaxare longitudinală de 0,18 m în calculul implicit al roții și revine progresiv la răspunsul direct sub 2,5 m/s pentru manevre și menținerea la oprire. La alunecare mare, limita scade spre frecarea de alunecare. Temperatura și uzura modifică aderența per roată. Uzura are un efect mai mare la contactul cu apa. Pe sol, umezeala face trecerea progresivă la aderența și rezistența la rulare a noroiului. În apă stătătoare, pierderea de aderență citește pragul de viteză și limita profilului vehiculului. [Modele de anvelope în Project Chrono](https://api.projectchrono.org/wheeled_tire.html) · [Relaxarea anvelopei, DLR](https://elib.dlr.de/114217/1/thesis.pdf#page=156)

Proba `--headless --path . --fixed-fps 120 --script res://native/transfagarasan/check_vehicle_contact.gd` a trecut în Godot 4.5.1 cu Jolt. În proba de pneu, frânarea moderată a produs 3.216 N, iar blocarea a produs 2.739 N. Cu frânare în viraj, forța laterală a scăzut de la 3.248 N la 1.285 N. Cele patru vehicule au accelerat, frânat și girat în sensul comandat. La BMW X6, fracția sarcinii pe față a fost 51,9% la echilibru, 46,9% sub accelerație și 79,3% sub frânare, iar roțile exterioare au preluat 73,6% într-un viraj la dreapta. Proba este pe asfalt plan și verifică relațiile fizice. Calibrarea pe date măsurate ale anvelopelor rămâne deschisă.

## Verificarea șasiului și a rezistențelor

Aceeași probă compară masa Jolt, suma reacțiunilor la sol, distribuția pe punți, răspunsul la impuls pe toate cele trei axe, transferul de sarcină și mersul liber pe asfalt și pietriș. O treaptă de 65 mm sub o singură roată a comprimat suspensia acelei roți cu 61,9–62,6 mm în primele trei cadre de fizică. Celelalte roți au răspuns ulterior prin caroserie și bara antiruliu. Anvelopa alege acum primul sprijin dintre asfalt, acostament și teren, iar sarcina normală este aplicată perpendicular pe suprafața de contact.

Pe BMW X6 s-au măsurat 269 N rezistență la rulare pe asfalt, 444 N pe pietriș și 535 N rezistență aerodinamică la 30 m/s, în aer standard. În DN7C, forța aerodinamică folosește viteza relativă față de vânt și o densitate estimată din temperatură și altitudine. Verificarea a obținut raportul de 4× la dublarea vitezei. Coeficienții sunt valori de prototip, iar etalonarea cu mase pe punți, inerții, pneuri și probe de rulare liberă măsurate pe fiecare vehicul rămâne deschisă. [Metoda de rulare liberă SAE J1263](https://brxd.fullsight.org/site/binaries/content/assets/sae-org/content/standards/reading-room/j1263_201003.pdf#page=7)

`balea_chase_camera.gd` folosește poziția interpolată a mașinii, stabilizează orizontul și mărește progresiv câmpul vizual și anticiparea în direcția deplasării. O probă sferică Jolt scurtează brațul camerei la obstacole și îl lasă să revină gradual. **C** păstrează cele două unghiuri suplimentare de inspecție.

## Ruliu, tangaj și amortizare

Modelele CAD folosesc înălțimi estimate ale centrului de greutate de 0,51 m pentru Fiat, 0,52 m pentru Mini, 0,66 m pentru X6 și 0,74 m pentru Iveco. Reglajul păstrează limita nominală de aderență laterală sub reperul cvasi-static `T / (2h)`, unde `T` este ecartamentul și `h` este înălțimea centrului de greutate. Pneul folosește o elipsă de aderență cu limite longitudinale și laterale distincte. Suspensia primește cursă suplimentară la compresie, iar bara antiruliu păstrează o rezervă din sarcina roții interioare înainte de pierderea contactului. Jolt primește în continuare forțele în punctele de contact, inclusiv la impact și pe muchii. [Factorul static de stabilitate NHTSA](https://crashstats.nhtsa.dot.gov/Api/Public/ViewPublication/812444#page=12)

La schimbarea completă a direcției la 22 m/s pe asfalt plan, proba a găsit ruliu maxim între 1,4° și 2,6° și alunecare laterală maximă între 10,6° și 13,3°. Toate cele patru mașini au păstrat patru contacte. Valorile sunt din simulare și depind de suprafață, geometria obstacolelor și sarcină.

Pentru modelele CAD, poziția longitudinală a centrului de greutate se calculează din pozițiile punților și distribuția de masă. Estimarea inerției ține cont și de înălțimea caroseriei. Pe teren continuu, centrul amprentei rămâne punctul de sprijin când se brachează roata. Razele exterioare pot prelua sprijinul la o muchie sau când centrul amprentei pierde contactul. La viteză de manevră, pneul acumulează forța laterală mai progresiv, iar ruliul vine din accelerația laterală efectivă și din teren.

Cu patru roți sprijinite, diferențele de cursă ale amortizoarelor se transformă în ruliu și tangaj folosind ecartamentul și ampatamentul. Referința de tangaj include comprimarea statică a fiecărei punți. Reglajul păstrează cursă longitudinală pentru frânare și accelerație, țintește o rigiditate laterală de cel puțin 1,12 ori mai mare decât cea longitudinală și adaugă rezistență progresivă când tangajul și ruliul apar împreună. Transferurile între roți păstrează suma sarcinilor normale și se estompează spre pierderea sprijinului. Ordinea rigidităților este o țintă de calibrare pentru joc. [Smith și Walker, modurile unei suspensii interconectate](https://journals.sagepub.com/doi/10.1243/095440705X6578)

Valorile din probele de mai jos provin din reglajul anterior.

Fiat 500, BMW X6, Mini Cooper și Iveco Daily au frecvențe țintă distincte pentru punțile față și spate. Rigiditatea efectivă la roată pornește de la `k = m × (2πf)²`, unde `m` este masa statică estimată pe colț. Amortizarea pornește de la `c = 2ζm × 2πf`, cu reglaj separat la compresie și extensie. Frecvențele sunt ținte ale modelului simplificat. Modurile reale ale caroseriei cu patru roți depind și de inerție, barele antiruliu și sarcină. [OptimumG, frecvența verticală a suspensiei](https://optimumg.com/wp-content/uploads/2020/01/SpringsDampers_Tech_Tip_1.pdf)

Amortizorul folosește o curbă degresivă pentru ca reacția la o muchie scurtă să crească mai lent decât reacția unui amortizor liniar. Viteza de cursă ține cont de normala carosabilului, rotația caroseriei și variația filtrată a lungimii între două contacte. Tamponul intră progresiv în ultimii 35 mm de cursă, înainte de limita mecanică. Forțele rămân aplicate prin contacte în Jolt. Modelul aproximează masa pe colț și nu rezolvă separat masa nesuspendată sau cinematica brațelor. [Project Chrono, amortizor degresiv](https://api.projectchrono.org/9.0.0/classchrono_1_1vehicle_1_1_degressive_damper_force.html)

Proba la 120 Hz aplică un impuls vertical echivalent cu 0,75 m/s și un impuls de ruliu echivalent cu 0,60 rad/s, după stabilizare pe asfalt plan. Coloana de revenire măsoară depășirea poziției de echilibru după prima comprimare.

| Vehicul | Frecvență țintă față / spate | Revenire înainte / după | Ruliu spre exterior în viraj | Tangaj la frânare |
|---|---:|---:|---:|---:|
| Fiat 500 | 1,43 / 1,50 Hz | 17,6 / 4,5 mm | 3,53° | −3,13° |
| BMW X6 | 1,36 / 1,46 Hz | 17,0 / 3,2 mm | 2,85° | −2,61° |
| Mini Cooper | 1,53 / 1,63 Hz | 17,6 / 1,5 mm | 2,84° | −2,22° |
| Iveco Daily | 1,41 / 1,51 Hz | 17,5 / 1,7 mm | 2,70° | −1,93° |

În aceeași revizie, BMW X6 a oprit de la 100 km/h în 35,25 m pe uscat și 41,75 m pe ud. Cursa rămasă, masa pe colț și curbele amortizorului sunt calibrări de prototip.

## Pierderea contactului și camera pe denivelări

Cursa de extensie este limitată la 2,4 m/s, adică 20 mm la 120 Hz. Fiecare roată caută carosabilul până la lungimea pe care o poate atinge în pasul curent. Când nu îl atinge, roata continuă extensia cu sarcină și forță de pneu zero. La revenirea contactului, suspensia poate comprima până la punctul de sprijin din același pas. Parametrul este reglabil și aproximează răspunsul roții la extensie. Modulul reutilizează parametrii de raycast pe mașină și un rezultat pe roată, cu cinci raze per probă. [Documentația Godot 4.5 pentru interogările cu raze](https://docs.godotengine.org/en/4.5/classes/class_physicsrayqueryparameters3d.html)

La 32,4 km/h, proba trece peste două muchii alternante de 95 și 120 mm. Roțile față au pierdut contactul 3–6 pași pe muchia lor și toate cele patru au revenit în contact după obstacole. Proba verifică extensia maximă și forțele zero cât timp roata este în aer. Denivelările lungi și suprafețele deformabile rămân de validat pe DN7C.

Camera urmărește mai prompt mișcarea orizontală. Pe verticală, filtrul critic amortizat atenuează vibrațiile și limitează decalajul de înălțime la 32 cm. În proba separată, o mișcare verticală de 100 mm la 6 Hz a produs maximum 13,6 mm la cameră. Cu un obstacol la 2,5 m, camera s-a retras imediat la 1,99 m și a revenit treptat la 5,58 m după eliberarea spațiului.

## Accelerația în viraj și urmărirea mașinii

Pe tastatură, comanda de accelerație pornește la 50% și ajunge la 100% în 0,22 s. Direcția pornește la 42% și ajunge la comanda maximă în 0,19 s. Ambele folosesc o curbă lină. La eliberare, comanda se retrage, iar caseta revine cu propria rată. Valorile sunt configurabile în proprietățile scenei `preview.gd`. Frânarea prin comandarea sensului opus rămâne imediată. Viteza efectivă în curbă depinde de forțele combinate din pneuri, alunecare, pantă și rezistențe.

Limita casetei la viteză păstrează un adaos pentru unghiul de alunecare. Diferențialul deschis trimite cuplu egal pe planetare. Profilurile cu bias permit transfer limitat spre roata cu rezervă de aderență și păstrează suma cuplurilor de la intrarea în punte. TCS reduce propulsia separat, după patinarea măsurată. Frâna de motor intră după reducerea propulsiei. Solverul pneului alocă împreună forțele longitudinale și laterale în pasul curent, iar ESP intervine când eroarea de girație crește.

La schimbarea rapidă a direcției, referința de girație a ESP urmărește comanda cu o întârziere scurtă, adaptată la aderență. Dacă șasiul încă rotește în sensul precedent și alunecarea laterală rămâne mică, ESP reduce cererea de frână și restabilește cuplul mai repede. În proba de slalom la 79,2 km/h pe asfalt plan, toate cele patru vehicule au accelerat. Cererea maximă de frână ESP a scăzut de la 494–715 Nm la 70–355 Nm. Proba cu alunecare laterală mare a aplicat 571 Nm de frână corectivă.

Proba pleacă de la 61,2 km/h pe asfalt plan și ține accelerația și direcția dreapta complet apăsate o secundă. Valorile de mai jos sunt vitezele la final și fracția minimă a cuplului cerut transmisă de puntea monitorizată.

| Vehicul | Viteză înainte / după (km/h) | Cuplu minim înainte / după |
|---|---:|---:|
| Fiat 500 | 62,4 / 66,3 | 38% / 100% |
| BMW X6 | 63,5 / 67,7 | 33% / 95% |
| Mini Cooper | 63,3 / 68,3 | 35% / 83% |
| Iveco Daily | 60,8 / 63,3 | 9% / 72% |

Orientarea orizontală a camerei de condus vine din rotația interpolată a caroseriei. Direcția roților și deviația vitezei laterale nu rotesc camera. Unghiul de urmărire revine progresiv în spatele mașinii. În proba la viteză constantă, camera a schimbat orientarea cu 0° înaintea caroseriei. La 0,2 s după un pas de 18,33° al caroseriei, brațul o urmase cu 14,16°. Proba verifică ordinea și întârzierea, iar senzația pe traseu rămâne de verificat.

## ABS și distribuția frânării pe punți

Frâna de serviciu distribuie presiunea între punți după sarcină, simetric stânga–dreapta. ABS și ESP pot regla frânarea fiecărei roți. Frâna de mână adaugă mecanic cuplu de frânare numai pe spate. ABS poate elibera doar contribuția frânei de serviciu, iar roata reacționează la suma cuplurilor de propulsie și de frânare. Jolt primește forțele în punctele de contact. Reglajul actual necesită o probă rutieră pe uscat și pe ud.

Fiecare roată are propria stare ABS. Controllerul reduce presiunea simulată la alunecare de frânare peste 17% și o reface sub 11%. Limita folosește aderența rămasă după forța laterală din pasul precedent și frâna de motor. Între 1,4 și 3 m/s, modulația trece gradual la comanda normală. La frânare intensă, distribuția pe punți urmărește sarcina normală filtrată, păstrând suma limitelor nominale pe punți. Pragurile și vitezele de modulare sunt calibrări de prototip. [Studiul NHTSA privind ABS](https://www.nhtsa.gov/sites/nhtsa.gov/files/absperformancefinalreport.pdf#page=63)

Proba la 72 km/h, asfalt în stânga și pietriș în dreapta, compară ABS activ și dezactivat cu ESP oprit în ambele cazuri. Contorul numără pașii cu cel puțin o roată peste 80% alunecare la frânare, cât timp viteza depășește 4 m/s, în primele 220 de cadre de fizică la 120 Hz. Tabelul păstrează măsurătorile din revizia ABS, anterioară reglajului suspensiei.

| Vehicul | Pași cu blocare, ABS pornit/oprit | Vârf de girație, ABS pornit/oprit (rad/s) |
|---|---:|---:|
| Fiat 500 | 40 / 160 | 1,46 / 2,81 |
| BMW X6 | 0 / 216 | 0,24 / 1,97 |
| Mini Cooper | 0 / 175 | 0,50 / 2,64 |
| Iveco Daily | 0 / 215 | 0,17 / 1,35 |

Proba plană dedicată `balea_brake_probe.gd` folosește BMW X6. La 100–0 km/h a măsurat 35,11 m pe uscat și 41,73 m pe ud. Modul ud setează umezeala uniform la 0,86. Rezultatele provin din simulare și rămân de calibrat pe date reale. [Lista completă de fizică și simulare](../PHYSICS-SCOPE.md)

## Matricea componentelor

| Modul | Intrare | Ieșire | Legătură cu celelalte piese |
|---|---|---|---|
| `balea_steering.gd` | Comandă stânga/dreapta, viteză, ampatament și poziția roții | Unghiul fuzetei fiecărei roți față | Direcția Ackermann folosește unghiuri diferite pe interiorul și exteriorul virajului. Același unghi orientează interogarea terenului, forța pneului și roata afișată. |
| `balea_contact_patch.gd` | Poziția cupei amortizorului, direcția roții, raza, lățimea, cursa disponibilă și două straturi Jolt | Punctul, normala, lungimea efectivă a suspensiei și categoria suprafeței | Trei raze longitudinale și două laterale aproximează amprenta pneului. Primul sprijin accesibil poate fi pe asfalt, acostament sau teren. |
| `balea_chassis_setup.gd` | Compresie, viteză de compresie, diferența dintre cursele de pe o punte | Forța arcului și a amortizorului, transferul pe bară | Arcul, amortizorul și limitatorul sunt reglabile. Bara redistribuie sarcina între stânga și dreapta cu forțe egale și opuse. |
| `balea_surface_grip.gd` | Material de contact, umezeală, adâncimea apei, viteză și sarcină | Coeficientul de aderență la contact | Carosabilul, rigola, acostamentul și terenul au identificatori expliciți pe colizoare. Noroiul și zăpada au profiluri disponibile. |
| `vehicle_powertrain.gd` | Pedală, sens, viteză și feedback opțional de la roțile față | Treaptă, RPM și cuplu disponibil la punte | Curba de cuplu, ambreiajul de lansare și schimbarea treptelor rămân comune cu prototipul planetar. La Bâlea, turația folosește și viteza periferică a ambelor roți motoare. |
| `balea_drive_axle.gd` | Cuplul la intrarea punții, capacitatea de contact și raportul de bias | Cuplu per planetară | Cuplul total se păstrează. TCS reduce separat propulsia pe baza patinării, cu intervenție mai rapidă decât revenirea. |
| `balea_stability.gd` | Unghiul de direcție, vitezele longitudinală și laterală, rata de girație și roțile sprijinite | Cereri de frânare per roată și fracție de cuplu motor | Corecția ESP acționează prin cupluri de frânare și reducerea propulsiei. Șasiul primește momentul rezultat prin forțele pneurilor. |
| `balea_brakes.gd` | Pedală, frână de mână, cerere ESP, viteză, alunecare și aderență disponibilă | Cuplul per roată în `wheel_brake_nm` și starea ABS | Arbitrează frâna de serviciu, ESP și frâna de parcare. ABS modulează cuplul independent la fiecare roată. |
| `balea_tire.gd` | Sarcină, limită de aderență, viteză la contact, cuplu motor și cuplu de frânare | Forță longitudinală și laterală, rotație, alunecare și putere disipată | Ambele direcții consumă aceeași capacitate de aderență. Reacția forței schimbă viteza unghiulară a roții. La viteză redusă, cuplul rămas în frână poate ține roata blocată până la limita statică. |
| `balea_tire_condition.gd` | Viteză, sarcină, putere disipată, umezeală și temperatura aerului | Temperatură, uzură, distanță și multiplicator de aderență per roată | Starea influențează capacitatea de contact la pasul următor și rămâne disponibilă la repoziționarea vehiculului. Coeficienții sunt valori de prototip. |
| `balea_car.gd` | Starea corpului rigid, comenzi, colizorul carosabilului și zona bălții | Forțe aplicate șasiului Jolt și telemetrie pe roată | Coordonează modulele la pas fix. Vectorii `wheel_loads` și `damper_travel` folosesc ordinea față stânga, față dreapta, spate stânga, spate dreapta. `axle_torque_nm` păstrează cele două cupluri față. |

## Ordinea în pasul de fizică

1. Comenzile stabilesc pedala, frâna, sensul și unghiul de direcție.
2. Cele patru roți interoghează suprafața înainte de rezolvarea forțelor.
3. Arcurile și amortizoarele calculează sarcinile. Bara fiecărei punți transferă sarcină între roțile aflate în contact.
4. ESP compară girația cerută cu girația și alunecarea șasiului. Trimite cereri către frâne și transmisie. Motorul și cutia calculează cuplul folosind vitezele celor două roți din pasul precedent, ponderate cu viteza șasiului. Diferențialul repartizează cuplul.
5. Sarcinile filtrate ajustează distribuția frânării pe punți, apoi ABS modulează cuplul fiecărei roți. Pneurile rezolvă alunecarea și rotația, apoi actualizează starea termică și uzura. Șasiul primește forțele în punctele de contact. Starea nouă a roților devine feedback pentru pasul următor.

## Parametri și rezultate anterioare

Arcurile, barele antiruliu, inerția roții și coeficienții de frecare sunt parametri de prototip. Proba de frânare pe plat inițializează același șasiu la 100 km/h după așezarea suspensiei. Publicația auto motor und sport a măsurat 34,8 m pe uscat pentru Q3 F3 35 TDI quattro cu altă transmisie și anvelope. Este un reper de ordin de mărime pentru această configurație cu tracțiune față. [Măsurătorile auto motor und sport](https://www.auto-motor-und-sport.de/test/audi-q3-diesel-oder-benziner/technische-daten/)

| Stadiu măsurat înaintea separării modulelor | Uscat, 100–0 km/h | Ud, 100–0 km/h |
|---|---:|---:|
| Configurația inițială | 51,59 m | 57,82 m |
| După modificarea aderenței, repartizării frânei și ABS | 37,17 m | 42,28 m |

Proba rutieră din aceeași etapă s-a încheiat pe ud în D4, cu 57,8 km/h maxim și contact cu balta confirmat. Pe uscat a ajuns la 61,5 km/h în D4. Ambele au verificat direcția, frânarea și marșarierul. Versiunea grafică verificată atunci a inclus teren triplanar, detaliu instanțiat la marginea drumului, apă cu ondulații și cameră oblică cu profunzime de câmp. Aceste rezultate nu validează integrarea ulterioară a modulelor.

## Verificări amânate

- În modulul de contact se măsoară răspunsul celor trei raze la un rost, o denivelare scurtă și la groapa de 92 mm. Se verifică evitarea trecerii de pe asfalt pe teren când asfaltul încă susține roata.
- La suspensie se verifică conservarea sarcinii în transferul stânga–dreapta, răspunsul la viraj și efectul barelor față și spate.
- La pneu se verifică forța de la alunecare mică până la derapaj, distanța de frânare, roata blocată aproape de zero și contactul în apă.
- La transmisie se verifică treptele și sensul în accelerație, frână de motor și marșarier. Calibrarea ar trebui să compare turația, viteza roților și cuplul livrat.
- La ESP se verifică semnul momentului corectiv în ambele direcții, retragerea intervenției la pierderea contactului și arbitrajul ESP–ABS pe aderență diferită stânga–dreapta. [Bosch, principiul ESP](https://www.bosch-mobility.com/en/solutions/braking-systems/electronic-stability-program/)
- La temperatura și uzura pneului se verifică energia disipată, încălzirea în viraj, răcirea pe ud și păstrarea stării după repoziționare.

Chrono Vehicle rămâne o integrare separată. Modelele TMeasy și contactul de tip envelope sunt repere pentru calibrare. Aproximarea cu trei raze este implementată în sursele OpenGlobe pentru controllerul Jolt, cu un singur proprietar al corpului rigid. [Chrono Vehicle, modele de anvelope](https://api.projectchrono.org/10.0.0/wheeled_tire.html) · [Chaos Modular Vehicles](https://dev.epicgames.com/documentation/en-us/unreal-engine/chaos-modular-vehicles-quickstart)
# Calibrarea răspunsului în viraje pentru vehiculele CAD

Fiat 500, BMW X6, Mini Cooper și Iveco Daily au distribuții de masă pe punți, înălțimi ale centrului de greutate și arii aerodinamice `CdA` distincte. Datele de masă, poziție și geometrie determină un tensor diagonal de inerție estimat, în kg·m². Caroseria rigidă Jolt primește forțele suspensiei, tracțiunii și frânării în punctele de contact ale celor patru roți. Rezultă tangaj, ruliu și variația sarcinii de la o roată la alta. Barele antiruliu redistribuie sarcina în interiorul fiecărei punți. `cad_drive_vehicle.gd` folosește masele de catalog pentru Fiat, Mini și X6, iar distribuțiile pe punți și înălțimile centrului de greutate sunt calibrări de prototip.

Direcția păstrează unghiul de parcare și geometria Ackermann. La viteză, poziția maximă a casetei urmărește curbura modelului bicicletă și aderența estimată din sarcina și forța maximă a anvelopelor. Solverul pneului împarte aderența între forțele longitudinale și laterale, iar ESP intervine diferit la subvirare și supravirare. Frânarea de serviciu și frâna de motor rămân transmise prin roți.

Rezistența aerului este `0,5 × densitate × CdA × v²`. Rezistența la rulare se aplică individual, în direcția contactului, proporțional cu sarcina și cu materialul. Valorile de aderență și rezistență sunt estimări care pot fi calibrate separat.

