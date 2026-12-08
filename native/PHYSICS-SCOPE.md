# OpenGlobe · lista de fizică și simulare

Lista originală de 60 de sisteme este păstrată aici, împreună cu cerințele adăugate ulterior. „În sursă” indică implementarea. „Probă anterioară” indică o rulare dinaintea separării recente a modulelor. Testele, rebuildurile și lansările sunt suspendate la cererea utilizatorului.

## Lista originală

| Fază | Punctele din listă |
|---|---|
| 1 · Vertical slice | **1** glob sferic, **2** generare teren, **3** gravitație, **4** coliziuni, **5** mers personaj, **6** cameră third-person, **7** vehicul de bază, **8** accelerație, **9** frânare, **10** direcție, **11** aderență, **12** suspensie, **13** transfer de greutate, **14** zi/noapte, **15** streaming lume, **16** sistem rutier, **17** GPS și coordonate globale, **18** pieton NPC, **19** trafic AI simplu, **20** salvarea poziției. |
| 2 · Comportament realist | **21** tipuri de asfalt, **22** pietriș, **23** noroi, **24** zăpadă, **25** ploaie, **26** vânt, **27** anvelope, **28** ABS, **29** ESP, **30** motor și turații, **31** cutie de viteze, **32** consum, **33** alimentare, **34** daune vehicul, **35** daune personaj, **36** ragdoll, **37** intersecții, **38** semafoare, **39** sensuri giratorii, **40** trafic avansat. |
| 3 · Lume vie | **41** rutine NPC, **42** poliție, **43** ambulanță, **44** pompieri, **45** transport public, **46** magazine, **47** economie, **48** parcări, **49** clădiri accesibile, **50** AI comportamental. |
| 4 · Realism auto | **51** temperatura anvelopelor, **52** uzură, **53** acvaplanare, **54** ambreiaj, **55** diferențial, **56** AWD/FWD/RWD, **57** temperatura motorului, **58** supraîncălzire, **59** baterie, **60** defecțiuni. |

## Modulele de fizică și unde se află

| Domeniu | Implementare și limită curentă |
|---|---|
| Lume, personaj, obiecte | Prototipul planetar și probele Jolt există. Coliziunile native au o matrice și interogări comune pentru teren, obiecte, vehicule și personaje. Pe Bâlea, șasiul rigid este încă în prototipul Godot/Jolt. Conectarea avatarului și a Audi-ului la stratul C++, ragdoll și daune rămân de integrat. [Contractul coliziunilor](physics/jolt/COLLISIONS.md) |
| Propulsie | Controllerul jucabil folosește profiluri FWD, AWD și RWD, cuplu motor și frână de motor, răspuns la accelerație, ambreiaj de lansare aproximat, schimbare automată și marșarier. Diferențialul deschis sau cu bias repartizează cuplul pe punte, iar TCS modulează separat propulsia. Tipurile de transmisii și calibrările sunt aproximări. Consumul, alimentarea, răcirea, bateria și defecțiunile rămân module distincte. |
| Suspensie și șasiu | În sursă sunt suspensia cu cursă individuală, amortizarea la comprimare și revenire, limitatorul, barele antiruliu, transferul dinamic de sarcină și direcția Ackermann. Suspensia hidraulică are o aproximație TSDA în bancul Chrono. Geometria completă a articulațiilor și rețeaua hidraulică rămân de integrat. |
| Anvelope și frâne | În sursă sunt contactul cu cinci raze, alunecarea combinată cu relaxare longitudinală și laterală, ABS, distribuția de serviciu între punți și frânarea selectivă ESP. Temperatura și uzura modifică aderența per roată. Apa, noroiul și zăpada modifică limitele de contact. Persistarea uzurii și calibrarea cu date reale de pneu, inclusiv acvaplanarea, rămân deschise. |
| Asfalt și teren | Șoseaua Bâlea folosește un mesh cu gropi și collider triunghiular. Asfaltul, betonul, pietrișul și solul au identificatori de contact în scenă. Noroiul și zăpada au parametri de material pregătiți pentru utilizare. Laboratorul C++ are săpare, compactare, apă și salvare. Solul din scena de condus rămâne rigid. |
| Sol deformabil și granular | În laboratorul C++ există o revizie comună pentru umezeală, apă de suprafață, înălțime și compactare. Proba pregătită leagă sarcina bancului de tasare și publică patchurile către o replică CPU, cu interogare Jolt disponibilă opțional. Cuplarea Chrono SCM pentru noroi și urme, DEM pentru particule, transferul de forțe în joc și sincronizarea între tile-uri rămân de implementat. |
| Deformare structurală | Coliziunile curente ale vehiculului folosesc un șasiu rigid. Deformarea, daunele pe componente și defecțiunile cauzate de impact cer un model structural separat. Chrono FEA rămâne direcția de laborator. |
| Vreme și simularea lumii | Ploaia și umezeala sunt deja intrări în scenele de prototip. Vântul, acumularea și înghețul apei, interacțiunile cu traficul, NPC-urile și economia se urmăresc separat de rezolvarea fizicii unui vehicul. |

## Tehnologii și responsabilități

- **C++** pentru nucleele critice, **Jolt** pentru coliziuni și corpuri rigide, **Project Chrono** pentru mecanică, modele de anvelope și simularea solului. Un corp are un singur solver proprietar.
- **Vulkan și HLSL** pentru randare, **OpenUSD** pentru compoziția asset-urilor și **meshoptimizer** pentru geometria pregătită pentru runtime.
- **FMOD** citește telemetrie audio după pasul de fizică. **Newton** rămâne o opțiune de laborator pentru compute GPU. Starea integrărilor este în arhitectura nativă.

[Matricea mecanicii Bâlea](transfagarasan/BALEA-MECHANICS.md) · [Prototipuri native și integrare](NATIVE-PROTOTYPES.md) · [Aspectul personajului](../character/APPEARANCE.md) · [Arhitectura nativă](ARCHITECTURE.md) · [Chrono Vehicle, modele de teren](https://api.projectchrono.org/development/vehicle_terrain.html)
