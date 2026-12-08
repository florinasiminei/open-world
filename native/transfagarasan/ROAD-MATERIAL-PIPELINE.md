# Materiale de drum și defecte în jocuri open-world

Phil Baxter, din echipa Roads a Playground Games, descrie materiale, decaluri, rețete procedurale în Houdini și măști de amestec pe o rețea rutieră. [Phil Baxter, Playground Games](https://philbaxter.artstation.com/projects/QxmnXE)

| Strat | Flux de producție |
|---|---|
| Material repetabil | Capturezi suprafața, elimini iluminarea din albedo și pregătești normală, rugozitate și înălțime. Repeti materialul pe UV în metri. Normala păstrează granulația la distanță mică, iar variația la scară mare rupe repetiția. [Adobe Substance 3D Sampler](https://experienceleague.adobe.com/en/docs/substance-3d-sampler/using/filters/tools/image-to-material) |
| Asamblare pe traseu | O spline stabilește poziția, lățimea, panta și bombamentul. Folosești un mesh pentru carosabil și măști de amestec la contactul cu terenul. În Unreal, RVT este o cale de a compune vizual materialele pe teren. [Epic, Landscape Splines](https://dev.epicgames.com/documentation/en-us/unreal-engine/landscape-splines-in-unreal-engine) · [Epic, Runtime Virtual Texturing](https://dev.epicgames.com/documentation/en-us/unreal-engine/runtime-virtual-texturing-in-unreal-engine) |
| Urme și defecte superficiale | Marcajele uzate, urmele de pneuri, peticele și fisurile fine pot modifica local culoarea, normala sau rugozitatea prin măști și decaluri. Un decal poate reda aspectul unei fisuri. [Epic, Decal Materials](https://dev.epicgames.com/documentation/en-us/unreal-engine/decal-materials-in-unreal-engine) |
| Groapă simțită la roată | Modelezi o depresiune și o publici și în collider sau în profilul de contact al anvelopei. Culoarea de la muchie, agregatul vizual și fisurile pot rămâne straturi de randare. Aceasta este alegerea OpenGlobe pentru proba de 92 mm. Un mesh decal schimbă aspectul, iar documentația Epic descrie explicit lipsa scrierii sale în adâncime. [Epic, Using Mesh Decals](https://dev.epicgames.com/documentation/en-us/unreal-engine/using-mesh-decals-in-unreal-engine) |
| Film umed și apă acumulată | Schimbi albedo și rugozitate pentru asfaltul ud. Apa acumulată primește propriul nivel și propriile reflexii. Răspunsul optic și uscarea diferă în funcție de adâncime. [Sébastien Lagarde, studiu pentru Remember Me](https://seblagarde.wordpress.com/2013/04/14/water-drop-3b-physically-based-wet-surfaces/) |

## Aplicarea pe Bâlea

Studiul `build/Balea-Pothole-Study` folosește fotografia furnizată pentru contur, marginea concavă, agregatul expus și aspectul tulbure al apei. Forma și cotele sunt modelate procedural, cu hărți PBR de asfalt existente. Triunghiurile dense se termină la marginile zonei de defect, cu legături între rândurile dense și cele rare. Testul verifică incidența muchiilor și conturul exterior al carosabilului. Nivelul apei este limitat de punctul de revărsare, iar marginea apei este trasată pe geometria triangulată.

`Balea-Road.blend` și `Balea-Road.usdc` conțin straturile vizuale. Proba Vulkan folosește geometria carosabilului și shaderul său HLSL. Apa și fisurile din scena Blender rămân de conectat la rendererul nativ. Colliderul folosit de Jolt și Chrono conține suprafața portantă. LOD-urile vizuale, streamingul decalurilor și proba unei anvelope în mers rămân deschise.

Subdivizarea locală a redus carosabilul din această revizie de la 108.680 la 21.802 triunghiuri. Geometria exportată pentru Vulkan și colliderul au aceeași topologie. Jolt și Chrono au găsit punctul din groapă la o abatere sub 1 mm. Coloana de apă modelată la acel punct este de 47,7 mm. Captura Vulkan cu terenul și carosabilul a trecut pe RX 6750 XT la 1.600 × 1.000, cu 0,698 ms GPU p95 în 40 de cadre offscreen.

```powershell
& $blender --background --python-exit-code 1 --python native/transfagarasan/build_road_study.py -- build/Transfagarasan build/Balea-Pothole-Study
```
