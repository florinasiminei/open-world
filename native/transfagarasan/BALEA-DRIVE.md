# Bâlea · studiul de mecanică Audi Q3 F3

[Matricea mecanicii vehiculului](BALEA-MECHANICS.md) descrie separarea pe module și păstrează rezultatele măsurate înainte de ultima integrare.

Acest document consemnează integrarea Q3 pe care o reutilizează controllerul Bâlea. Scena curentă se deschide cu `Porneste-Balea.cmd`, folosește vehiculele Vehicle4em și afișează poziția din sector în atlas. [Varianta curentă](../vehicles/vehicle4em/README.md)

## Ce rulează

- `balea_car.gd` aplică forțele pe un singur șasiu rigid Jolt la 120 Hz. Fiecare roată are cursă, arc, amortizare diferită la comprimare și revenire, limitator de cursă, sarcină verticală și viteză unghiulară. Roata citește carosabilul triangulat cu groapa de 92 mm. În afara asfaltului interoghează terenul.
- Modelul de anvelopă calculează alunecarea longitudinală și laterală și limitează forța combinată după sarcină și umezeală. Roțile din față primesc cuplul. Frâna de serviciu are repartizare față-spate, modulare ABS și fricțiune statică aproape de oprire. Frâna de mână acționează pe spate.
- `vehicle_powertrain.gd` este folosit și de prototipul planetar. Livrează cuplu după turație, răspunsul turbinei și cuplarea ambreiajului. Are șapte rapoarte efective, treaptă de marșarier și reducere temporară a cuplului în timpul schimbării. Direcția are geometrie Ackermann și limită în funcție de viteză.
- Caroseria și roțile se încarcă din `assets/vehicles/q3`, cu portierele, farurile, luneta și piesele spate montate în Blender. Launcherul oprește lansarea probei de condus și indică fișierul dacă un GLB necesar lipsește. [Exportul ansamblului](../vehicles/q3/README.md#ansamblul-pentru-proba-bâlea)

## Piese interschimbabile

`vehicles/q3_parts.gd` definește identificatorii de montaj și datele pentru roți. Catalogul este comun cu Meridian. Pe loc, **4** montează jantele cu pneuri **215/65 R17**, iar **5** montează setul **235/50 R19 S line**. Comanda înlocuiește ansamblul 3D de la fiecare butuc și actualizează raza, lățimea și inerția în modelul de rulare. Se resetează starea anvelopei montate, inclusiv uzura și temperatura. Lățimea mută punctele laterale de contact, iar inerțiile rămân estimări de prototip.

**O** deschide portiera șoferului când mașina stă pe loc. Geamul, chederele și panourile se mișcă odată cu balamaua din ansamblul Blender. Pilotul include schimbul roților și mișcarea vizuală a portierei. Celelalte locașuri sunt identificate în model, iar editorul pentru ele și coliziunile elementelor mobile rămân de conectat.

**6** comută între profilurile de motor standard și de laborator. **7** comută între cele două calibrări de arc și amortizor. **8** înlocuiește capota la punctul de montaj cu ansamblul din carbon sau cu cel vopsit. Setările sunt aplicate când mașina stă pe loc. Profilul de 125 kW este pentru laborator, iar variantele mecanice folosesc transmisia și caroseria prototipului.

## Chrono și Chaos

Chaos Modular Vehicles documentează aceeași separare între motor, ambreiaj, transmisie, roți și suspensie, inclusiv cursele prin raycast. Proba OpenGlobe folosește un controller propriu cu Jolt și Godot. [Epic, Chaos Modular Vehicles](https://dev.epicgames.com/documentation/en-us/unreal-engine/chaos-modular-vehicles-quickstart) · [Godot, Jolt Physics](https://docs.godotengine.org/en/4.5/tutorials/physics/using_jolt_physics.html)

Chrono rămâne etalonul separat pentru coliziunea cu șoseaua și pentru bancul de suspensie cu TSDA la 480 Hz. Chrono Vehicle oferă modele de motor și transmisie, TMeasy pentru manevrabilitate pe asfalt și contactul de tip envelope pentru traversarea obstacolelor. Integrarea Chrono Vehicle și calibrarea pe datele anvelopelor Q3 rămân de făcut. Parametrii actuali de arc, amortizare, ABS și aderență sunt valori de prototip. [Chrono Vehicle, anvelope](https://api.projectchrono.org/10.0.0/wheeled_tire.html) · [Chrono Vehicle, transmisie](https://api.projectchrono.org/10.0.0/vehicle_powertrain.html)

## Reproducerea probei

```powershell
& $godot --headless --path . --fixed-fps 120 --quit-after 2600 -- --drive-test --wet
& $godot --headless --path . --fixed-fps 120 --quit-after 2600 -- --drive-test
```

Proba automată folosește aceeași geometrie și același model de fizică. Verifică atingerea unei trepte superioare, virajul, frânarea, marșarierul și contactul cu balta în testul ud. Testul headless nu măsoară latența de la tastă la ecran.

Rezultatele de mai jos provin din prima versiune a testului de condus. Revizia ulterioară și măsurătorile de 100–0 km/h sunt în matricea mecanicii.

| Suprafață | Viteză maximă în probă | Treaptă maximă | Viteză după frânare | Marșarier |
|---|---:|---|---:|---:|
| Udă, contact cu balta confirmat | 50,4 km/h | D3 | 0,14 km/h | 24,4 km/h |
| Uscată | 56,2 km/h | D4 | 0,13 km/h | 23,5 km/h |

Ambele teste au trecut pe Windows. Fereastra interactivă a fost pornită pe RX 6750 XT, cu Godot Forward+ pe Vulkan.
