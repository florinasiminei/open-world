# OpenGlobe · priorități

## Primele 10 module pentru Bâlea nativ

Ordinea urmărește dependențele pentru primul sector jucabil pe Windows. Ținta este 60 FPS la un profil grafic fix, cu latența inputului măsurată separat. Starea de mai jos descrie sursa curentă și criteriile de integrare.

| # | Modul | Schimbare în această etapă | Criteriu pentru următoarea integrare |
| ---: | --- | --- | --- |
| 1 | Coliziuni comune Jolt | Probele folosesc aceeași inițializare și aceeași matrice pentru teren, personaje, vehicule și obiecte. | Un sector încarcă colliderul unei revizii și probează aceeași suprafață prin raycast, capsulă și contact de roată. |
| 2 | Drum și coordonate | Pozițiile de pe graf se transformă în stații DN7C și poziții locale în cadrul camerei Vulkan. Proiecția ține cont de poziția laterală și de bombament. | Stația și sensul se păstrează după recentrare. Raycastul pe carosabil confirmă înălțimea pozițiilor proiectate. |
| 3 | Teren deformabil și apă | Codul de persistare este independent de laborator. Proba leagă în sursă săparea, umezeala, compactarea și reviziile de tile. | O groapă la granița a două tile-uri păstrează adâncimea și bilanțul de apă. SCM și DEM publică patchuri prin același contract. |
| 4 | Renderer Vulkan/HLSL | Teren cu albedo de sol și rocă și selecție după pantă și elevație. Terenul, asfaltul și marcajele WorldSim folosesc aceeași ceață în funcție de altitudine și distanță. | Geometria, materialul ud și coliziunile publică același ID de revizie. Profilarea în fereastră separă timpul GPU, uploadul și pregătirea CPU. |
| 5 | Mecanică Audi Q3 | Laboratorul de teren și bancul Chrono împart formula de presiune și de forță a actuatorului. | Un Q3 controlabil produce telemetrie pe roată pentru sarcină, cursă, alunecare și cuplu pe ud și uscat. |
| 6 | Ceasul lumii și vreme | Frecvențele traficului, pietonilor, inventarului și subpașilor din proba legată decurg din 120 Hz. | O stare de vreme alimentează iluminarea, aderența și hidrologia la aceeași oră simulată. |
| 7 | Trafic și rutare | Cele două sensuri au legături orientate și poziții de referință separate la dreapta axului. | Intersecții și distanță între vehicule. Pozițiile apropiate trec în Jolt și revin în reprezentarea pe graf. |
| 8 | NPC și personaj | Pietonii de laborator se proiectează aproape de marginea drumului. Profilul editabil de aspect rămâne punctul de intrare pentru personaj. | Capsula Jolt parcurge marginea drumului. NPC-urile au trasee pietonale, iar avatarul păstrează parametrii de aspect după reluare. |
| 9 | Economie și activități | Modulul de inventar consumă evenimente de sosire și actualizează stocul separat de deplasare. | Destinațiile reale emit cerere. Inventarul este per district și se reproduce după salvare. |
| 10 | Persistență și măsurători | Codec OGT reutilizabil, cu scriere v2 și citire v1/v2. Laboratorul are intrări separate pentru reluarea snapshotului și proba integrată. | Restaurarea reproduce starea jucătorului, Audi, terenului, vremii și traficului. Captura consemnează p95/p99 pentru aceeași rută pe RX 6750 XT. |

[Arhitectura nativă](native/ARCHITECTURE.md) · [Probele și comenzile](native/NATIVE-PROTOTYPES.md) · [Lista completă de fizică și simulare](native/PHYSICS-SCOPE.md)

## Backlog de 30 de funcționalități pentru prototipul Godot

Ordinea urmărește dependențele dintre sisteme. Numerele din coloana „Cerere” corespund listei inițiale. Funcțiile deja existente la nivel de prototip apar aici doar dacă au nevoie de o extindere concretă.

| Prioritate | Cerere | Sistem | Criteriu de acceptare |
| ---: | ---: | --- | --- |
| 1 | 17 | GPS și coordonate globale | Jucătorul vede latitudinea, longitudinea și altitudinea de pe glob. |
| 2 | 20 | Salvare poziție | Buildul DN7C restaurează poziția, direcția, mașina, asfaltul și ora. Urmează starea personajului și a simulării lumii. |
| 3 | 14 | Zi și noapte | Ciclul solar și farurile automate funcționează în buildul DN7C. |
| 4 | 26 | Vânt | Direcția și intensitatea afectează ploaia și stropii. |
| 5 | 18 | Pietoni simpli | Apar și circulă în zonele apropiate, cu un buget măsurabil. |
| 6 | 19 | Trafic de bază | Mașinile AI urmăresc benzi și își păstrează pozițiile coerente când lumea se încarcă. |
| 7 | 4 | Coliziuni dinamice | DN7C activează coliziunile de asfalt, acostament și sol pe celule locale. Urmează interacțiunile cu personajul, obiectele și traficul. |
| 8 | 21 | Tipuri de asfalt | Fiecare material are aspect, rugozitate și curbă de aderență proprie. |
| 9 | 23 | Noroi | Pe DN7C, apa din gropi afectează forța fiecărei anvelope. Pentru sol moale urmează rezistența la înaintare și deformarea. |
| 10 | 24 | Zăpadă | Acumulează strat și schimbă aderența în funcție de condiții. |
| 11 | 13 | Transfer de greutate pe patru roți | Forțele longitudinale și laterale schimbă sarcina individuală a anvelopelor. |
| 12 | 29 | ESP | Intervine progresiv când rotația reală depășește comanda șoferului. |
| 13 | 55 | Diferențial | Distribuția cuplului are efect la pierderea de aderență pe o singură roată. |
| 14 | 51 | Temperatură anvelope | Temperatura răspunde la sarcină, alunecare și răcire. |
| 15 | 52 | Uzură anvelope | Uzura evoluează pe fiecare roată și schimbă aderența. |
| 16 | 32 | Consum de combustibil | Consumul depinde de sarcina motorului, iar combustibilul se salvează. |
| 17 | 33 | Alimentare | Poți opri la o pompă și alimenta până la limita rezervorului. |
| 18 | 37 | Intersecții | Rețeaua leagă trasee distincte și are culoare de viraj. |
| 19 | 38 | Semafoare | Traficul respectă fazele, cu stări reproductibile. |
| 20 | 39 | Sensuri giratorii | Traficul acordă prioritate și alege ieșirea. |
| 21 | 40 | Trafic avansat | Vehiculele păstrează distanța, anticipează și aleg rute. |
| 22 | 48 | Parcări | Vehiculele ocupă, eliberează și pot găsi locuri. |
| 23 | 41 | Rutine NPC | Pietonii urmează destinații și activități în funcție de oră. |
| 24 | 49 | Clădiri accesibile | Există intrări și interioare care se încarcă local. |
| 25 | 34 | Daune vehicule | Impacturile schimbă geometria locală și proprietățile mecanice. |
| 26 | 35 | Daune jucător | Căderile și impacturile au consecințe consistente. |
| 27 | 36 | Ragdoll | Personajul trece în simulare fizică și revine controlabil. |
| 28 | 57 | Temperatură motor | Modelul separă generarea și disiparea căldurii. |
| 29 | 58 | Supraîncălzire | Temperatura susținută limitează performanța. |
| 30 | 59 | Baterie | Consumatorii, încărcarea și pornirea folosesc starea bateriei. |

Terenul, gravitația radială, deplasarea pe jos, camera, conducerea de bază, traseele, ploaia și transmisia Q3 sunt deja puncte de plecare. ABS, acvaplanarea și ambreiajul au aproximări funcționale în simularea actuală. Măsurătorile se fac pe aceeași rută, cu profilul grafic, vremea, ora și rezoluția consemnate.

Primele șase rânduri din acest backlog au o primă versiune în buildul Godot de referință. Traficul și pietonii rulează lângă traseele existente. Coliziunile dinamice apar la rândul 7.
