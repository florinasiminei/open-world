# Coliziuni comune · Jolt

`collision_layers.h` definește matricea perechilor de simulare și gruparea broad phase. `collision_queries.h` oferă raycast și deplasarea continuă a unei forme convexe. `terrain_contact.h` construiește heightfield-ul din datele comune ale terenului. Proba Jolt existentă folosește aceste module, inclusiv după actualizarea gropii.

| Strat | Participare |
|---|---|
| Teren și obiecte statice | Contact cu obiecte dinamice, vehicule și personaje. |
| Obiecte dinamice, vehicule și personaje | Contact cu solidele și eligibilitate pentru evenimente de senzor. Tipul corpului Jolt determină dacă o pereche eligibilă generează efectiv contact. |
| Senzori | Interogare explicită și evenimente fără impuls pentru corpurile înregistrate ca senzori Jolt. |
| Proxy extern | Interogare explicită. Poate reprezenta un corp deținut de Chrono fără ca Jolt să rezolve încă o dată același impact. |

Interogarea obișnuită vede solidele și poate exclude corpul apelantului. Rezultatul copiază ID-urile de corp, subformă și entitate, poziția în metri, normala, fracția deplasării, penetrarea inițială pentru sweep și viteza suprafeței la contact în m/s. ID-ul entității este furnizat prin `BodyCreationSettings::mUserData`. Datele subformei pot identifica o piesă sau o zonă de material. Citirea se face pe firul proprietar între pașii de simulare, cu forma și transformarea stabile.

## Modele matematice reutilizate

- **Coliziune solidă.** Jolt calculează intersecția geometrică și rezolvă constrângerile normale și tangențiale cu masele și tensorii de inerție ai corpurilor. Masa, forma, frecarea și restituția aparțin fiecărui corp. [Solverul de contact Jolt 5.3.0](https://github.com/jrouwe/JoltPhysics/blob/v5.3.0/Jolt/Physics/Constraints/ContactConstraintManager.cpp)
- **Viteză relativă la contact.** Jolt furnizează viteza din `v + ω × r`, cu `r` față de centrul de masă. Rezultatul comun scade viteza suprafeței și proiectează viteza relativă pe normală și pe planul tangent. Aceleași proiecții pot alimenta pasul pe o platformă, alunecarea pneului și viteza de apropiere a două obiecte. [Implementarea Jolt](https://github.com/jrouwe/JoltPhysics/blob/v5.3.0/Jolt/Physics/Body/Body.h)
- **Modele specifice.** Contactul rigid se reutilizează pentru șasiu și obiecte. Pneurile au nevoie de un model de alunecare combinată și date de calibrare. Solul deformabil și structurile au propriile legi constitutive în Chrono SCM, DEM și FEA. Precizia se măsoară pentru fiecare scenariu, cu date de referință. [Chrono Vehicle, anvelope](https://api.projectchrono.org/10.0.0/wheeled_tire.html) · [Chrono Vehicle, teren](https://api.projectchrono.org/vehicle_terrain.html)

## Stare

`jolt_world_probe --shared` pregătește verificarea straturilor, a vitezei la contact, a excluderii corpului propriu și a sweep-ului cu capsulă. Sunt incluse un obiect dinamic, un vehicul, un personaj, un senzor și un proxy extern. Proba măsoară și abaterea fracției de impact față de geometria simplă a fixture-ului.

În joc, avatarul și Audi-ul rămân pe căile prototipului Godot. Migrarea lor către acest strat C++ și contactele bidirecționale Jolt–Chrono sunt etape ulterioare. Schimbările de aici sunt în sursă. Buildurile și probele rămân suspendate.
