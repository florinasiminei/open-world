# OpenGlobe · prototipuri native

Fundația folosește **C++20** pentru teren, coliziuni și simulare. [Prototipul nativ Windows](transfagarasan/WINDOWS-RUNTIME.md) folosește prezentare Vulkan și HLSL compilat offline în SPIR-V. Launcherul principal deschide buildul complet al jocului prin scena Godot. [HLSL în Vulkan](https://docs.vulkan.org/guide/latest/hlsl.html)

Sectorul de referință al prototipului este [Transfăgărășan · Bâlea Nord](transfagarasan/README.md), cu date geografice reale, asfalt capturat din realitate și validator C++.

[Arhitectura nativă](ARCHITECTURE.md) · [Probele de integrare](NATIVE-PROTOTYPES.md) · [Primele zece priorități](../ROADMAP.md)

## Probele native și starea surselor

- **Teren local.** O placă de 256 × 256 eșantioane la pas de 0,25 m. Pensula îndepărtează sol și înregistrează volumul excavat. Roata compactează solul și adâncește urmele în funcție de sarcină și umiditate. Aderența scade în noroi. Editările urmăresc un dreptunghi modificat, raportat în octeți pentru a dimensiona ulterior uploadul.
- **Suspensie în laborator.** Patru amortizoare independente la 120 Hz folosesc altitudini din teren, rate diferite de amortizare la compresie și revenire și răspuns de ordinul întâi la comanda de presiune. Este un model pe sfert de mașină. Integrarea rigid-body și calibrarea pe datele Q3 fac parte din etapa următoare.
- **Persistență.** Modulul `world/terrain_snapshot.*` scrie OGT v2 și citește v1/v2, cu revizie, volum excavat, eșantioane și checksum. Scrierea Windows publică un fișier temporar în același director, apoi înlocuiește destinația. Proba verifică reîncărcarea și respingerea unei copii corupte. Laboratorul folosește un singur scriitor.
- **HLSL.** Primul compute shader transpune formula pentru noroi și aderență și se compilează offline în SPIR-V. Execuția Vulkan și verificarea CPU/GPU a rezultatului sunt următoarea probă de integrare.
- **Simularea lumii.** `world_sim.h` actualizează mașini la 10 Hz, pietoni la 2 Hz, vremea la 1 Hz și inventarul la 0,5 Hz. Vremea schimbă viteza de deplasare, iar sosirile produc cerere. Benchmarkul folosește 32 de legături sintetice. Scenariul `--linked` poate primi și CSV-ul DN7C pentru distanțele traficului și pietonilor.

## Măsurători de referință Windows x64

Capturi anterioare refactorizării, pe Ryzen 9 5900X și Zig 0.14.1 la `-O3`. Timpii sunt pentru operații izolate pe CPU și includ instrumentarea cronometrului. Sursele descrise mai sus așteaptă compilarea și măsurarea.

| Test | Rezultat |
| --- | ---: |
| Deformare, 6.000 de pași cu câte patru contacte | 0,80 µs p95 |
| Patru amortizoare, 6.000 de pași | 0,10 µs p95 |
| 4.096 mașini, 2.048 pietoni, 32 districte | 4,80 µs p95 pe pașii cu trafic activ |
| Regiune modificată, medie per pas | 3.289 B |
| Snapshot placă | 1.048.604 B |
| Serializare și scriere snapshot | 5,95 ms |
| Citire, verificare și re-serializare | 11,41 ms |

Salvarea de referință este `build/terrain-demo.ogt`, iar jurnalul e `build/terrain-lab-results.txt`. Rularea repetată a produs aceeași stare pentru vreme și mostrele verificate ale traficului, pietonilor și inventarului. Aderența de test a fost 0,88 pe uscat și 0,30 în noroi. Shaderul a compilat cu DXC 1.8.2505.1.

## Build și rulare

```powershell
cmake -S native -B build/native
cmake --build build/native --config Release
ctest --test-dir build/native -C Release --output-on-failure
```

Sau compilează fără CMake cu Zig 0.14.1 și DXC. Rulează comenzile din directorul OpenGlobe.

```powershell
zig c++ -std=c++20 -O3 -Wall -Wextra -Wpedantic native/terrain_lab.cpp native/world/terrain_snapshot.cpp -o build/terrain_lab.exe
& ./build/terrain_lab.exe ./build/terrain-demo.ogt
& ./build/terrain_lab.exe --inspect ./build/terrain-demo.ogt
dxc -spirv '-fspv-target-env=vulkan1.2' -T cs_6_0 -E main -Fo build/terrain.spv native/terrain.hlsl
```

## Ordinea integrării

1. **Renderer.** O scenă Vulkan citește aceeași placă. Măsoară timpi GPU cu timestamp queries, octeți transferați și timpul CPU pentru pregătirea comenzilor. Validează mai întâi compute-ul HLSL cu ieșire comparată cu formula CPU. Apoi randează plăci și actualizează doar regiunea modificată.
2. **Teren planetar.** Extinde modelul la plăci cube-sphere cu chei stabile. Salvează diferențele față de terenul procedural într-un jurnal. O editare produce o singură revizie de teren pentru geometrie, material și coliziune. Stabilește când devine vizibilă revizia și treci granița între plăci într-un test de săpare. Heightfield-ul acoperă gropi și șanțuri. Tunelurile și surplombele cer reprezentare volumetrică.
3. **Physics core.** Jolt pentru lumea generală. Project Chrono pentru Q3, anvelope, suspensie, SCM, DEM și deformare structurală. Testează adâncimea și frecarea citite de ambele module din aceeași revizie. [Arhitectura fizică](ARCHITECTURE.md)
4. **World simulation.** Fă un benchmark headless cu aceiași identificatori de entități și seed. Traficul apropiat folosește poziții și coliziuni locale. Traficul îndepărtat folosește progres pe rețeaua rutieră. NPC-urile, vremea și economia avansează la frecvențele lor. Măsoară costul unei actualizări și verifică tranziția între simularea apropiată și cea îndepărtată după salvare.

Pragurile inițiale sunt 8,33 ms pentru un pas fizic complet la 120 Hz și 16,67 ms pentru un cadru la 60 FPS. Costurile prototipurilor individuale se raportează separat de aceste bugete. Testele GPU folosesc RX 6750 XT la rezoluție fixă, cu aceeași rută și aceeași vreme. Timpii de cadru nu măsoară latența tastă–ecran.
