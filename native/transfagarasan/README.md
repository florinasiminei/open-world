# Transfăgărășan · DN7C

[Porneste-Balea.cmd](../../Porneste-Balea.cmd) încarcă traseul complet între Bascov și intersecția cu DN1 lângă Cârțișoara. Varianta curentă are aproximativ **149,8 km** de DN7C și **13,2 km** de legături locale. **Esc** închide atlasul sau deschide meniul de pauză. **M** sau **Hartă și teleportare** deschide harta traseului. Clickul te duce la porțiunea de drum cea mai apropiată de punctul ales. Rotița controlează zoomul, iar tragerea deplasează harta. **B** deschide selectorul de mașini, **F1–F4** schimbă direct vehiculul CAD, iar **Esc → Vreme și oră** deschide setările de vreme. [Vehiculele CAD](../vehicles/vehicle4em/README.md) · [Atlasul și sectoarele](../world/EARTH-ATLAS.md)

**V** parcurge urmărirea, unghiul oblic din față, unghiul oblic din spate și vederea de la capotă. **C** sau rotița aleg distanța. Ține **Q**, **E** sau **X** pentru privire laterală sau înapoi. Camera menține o sondă sferică pentru obstacole și revine progresiv la unghiul selectat.

## Surse și scară

- Axul DN7C urmează relația OSM 3432007, revizia 125. Legăturile urmează segmentele locale cartografiate pentru DN1, DN7 și DN73C, cu bretelele conectate la noduri comune. Lungimea jocului este măsurată pe axul reconstruit. [Relația DN7C](https://www.openstreetmap.org/relation/3432007) · [© OpenStreetMap contributors, ODbL](https://www.openstreetmap.org/copyright)
- Terenul folosește două dale Copernicus GLO-30, la o rezoluție de aproximativ 30 m. Dalele din jurul șoselei primesc mai multe triunghiuri. Importul ajustează spațiul dintre carosabil, teren și secțiunile de tunel. Suprafața de rulare, lățimile fără măsurători OSM, marcajele și geometria tunelurilor și podurilor sunt reconstruite. [Date Copernicus GLO-30](https://copernicus-dem-30m.s3.amazonaws.com/readme.html)
- `build/DN7C/dn7c.csv` păstrează coordonatele WGS 84 și geometria axului. `sector.json` păstrează reperele, porțiunile de tunel și legăturile folosite de atlas. Mesh-urile separă terenul, carosabilul, marcajele și căptușeala tunelului.
- `landscape.obj` continuă relieful Copernicus până la circa 6,7 km dincolo de terenul de lângă drum. În zona alpină, sectoarele până la 3,84 km de această margine folosesc o grilă de 60 m unde altitudinea la centrul dalei depășește 1.550 m. Restul fundalului folosește 120 sau 240 m în funcție de distanță și cotă, cu o rezoluție mai mare unde se îmbină cu terenul apropiat. `verges.obj` conturează muchiile asfaltului cu acostamente de pietriș în zonele deschise. Coliziunile se încarcă în jurul jucătorului și pe versanții îndepărtați, direct din triunghiurile vizibile. Poți continua după o ieșire în decor sau o săritură. Apasă **R** pentru recuperare manuală.

> produced using Copernicus WorldDEM-30 © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; all rights reserved

## Reconstrucția datelor

Comenzile pornesc din directorul `OpenGlobe`. Este necesar ca `python` să aibă NumPy, SciPy și Rasterio, iar `$godot` să indice Godot 4.5.1.

```powershell
$tiles = foreach ($latitude in 44, 45) {
    $tile = "Copernicus_DSM_COG_10_N${latitude}_00_E024_00_DEM"
    curl.exe -fL "https://copernicus-dem-30m.s3.amazonaws.com/$tile/$tile.tif" -o "$tile.tif"
    if ($LASTEXITCODE -ne 0) { throw "Download failed for $tile" }
    "$tile.tif"
}
python native/transfagarasan/import_corridor.py native/transfagarasan/source/DN7C-osm-3432007.json build/DN7C @tiles
& $godot --headless --path . --editor --import
& $godot --headless --path . --script res://native/transfagarasan/bake_corridor_render.gd -- res://build/DN7C
```

Fișierul OSM normalizat este furnizat în `source/`. `corridor_osm.py --help` descrie normalizarea relației OSM complete și a celor trei extrase din jurul intersecțiilor. Generarea este offline după descărcarea datelor, iar jocul încarcă pachetul local rezultat.

### Regenerarea offline a terenului

Pentru a procesa un eșantion real fără a publica un nou traseu jucabil, rulează din directorul OpenGlobe:

```powershell
.\native\Regenereaza-Teren.ps1 -Regiune .\assets\world\regions\balea-switchback.json
```

Rețeta selectează două noduri OSM, un graf și dale DEM. Rezultatul se găsește în `%LOCALAPPDATA%\OpenGlobeToolchain\Region-Cache`. Directorul afișat conține geometria, axul georeferențiat, metadatele și manifestul cu amprentele intrărilor. Repetarea comenzii reutilizează exportul complet. Modul regional acceptă un CRS proiectat în metri. Exportul păstrează coordonatele nodurilor, limitează curbura dintre ele și aplică înclinarea transversală acolo unde sursa o furnizează. `osm_features` poate adăuga contururi de clădiri, cursuri și suprafețe de apă. Poligoanele de apă protejează malurile de detalierea prin eroziune. Amprentele clădirilor cu înălțime necunoscută se păstrează pentru modelare ulterioară.

Rulează `native/Regenereaza-Teren.ps1` din PowerShell. Configurația implicită detaliază sectorul nordic Bâlea, inclusiv km 118,45–120,17. Opțiunea `-Zona Traseu` extinde rafinarea de-a lungul DN7C. Rezultatul este determinist pentru aceleași fișiere sursă, parametri și seed.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File native/Regenereaza-Teren.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File native/Regenereaza-Teren.ps1 -Zona Traseu -PasMetri 12 -Iteratii 48
```

- Altitudinile mari și forma văilor, crestelor și circurilor glaciare provin din GLO-30. Zgomotul pe mai multe scări, cu deformarea domeniului, adaugă neregularități locale. Modelul de eroziune mută apă și sedimente și deplasează materialul instabil pe pantă. Corecția verticală este limitată la ±2,4 m și se estompează spre șosea, maluri și marginea zonei calculate.
- Ambele rezoluții ale unei îmbinări folosesc aceleași vârfuri și normale de margine. Dalele grosiere au muchia subdivizată după dala fină. Subdivizarea păstrează planul triunghiului de contact. Segmentarea pe celule de randare rămâne posibilă fără LOD independent pe acele muchii.
- Scriptul generează întâi într-un director de lucru, compară axul, asfaltul și marcajele cu buildul instalat și publică scena după import. `-DoarGenereaza` oprește fluxul după exportul geometriilor. În această cale este suficient Python-ul cu NumPy, SciPy, Rasterio și Pillow din `DN7C-Python`. Împachetarea pentru lansarea curentă folosește editorul Godot.
- Dacă exportul s-a terminat și importul a eșuat, rulează scriptul cu `-ReiaDin teren-<id>`, folosind numele directorului de lucru afișat. Scriptul verifică geometria salvată și reia de la import.

### Bâlea Nord, km 116,3–122,75

Terenul din celulele traversate de serpentine este eșantionat la 7,5 m, iar celulele imediat alăturate la cel mult 15 m. Rezoluția datelor sursă rămâne de aproximativ 30 m. Racordurile din afara tablierelor urmăresc terenul modelat, iar trecerile joase inferate din DEM folosesc fațade mai scurte. Zonele expuse folosesc clasificarea locală WorldCover, panta și altitudinea, cu bolovani volumetrici și scanări în zonele abrupte. Clasa „teren gol sau vegetație rară” și panta indică zone plauzibile de stâncă. Amplasarea fiecărui bolovan și dimensiunile podurilor sunt aproximative. [Fotografie dinspre Bâlea Lac spre versantul nordic](https://commons.wikimedia.org/wiki/File:RO_B_Transfagarasan_view_towards_the_north_from_Balea_Lake_1.jpg) · [ESA WorldCover](https://esa-worldcover.org/en/data-access)

`bake_dn7c_land_cover.py --alpine` reconstruiește masca locală din dala ESA N45E024. Buildul complet cu terenul Bâlea revizuit a randat trei cadre la km 118,43, 118,79 și 120,17 prin Vulkan Forward+ pe RX 6750 XT. Generatorul cu eroziune a fost verificat pe o grilă redusă, inclusiv pentru repetabilitate și potrivirea vârfurilor între două rezoluții.

## Referințe de peisaj și anotimpuri

| Sector de referință | Diferența urmărită în joc |
|---|---|
| Bascov – Curtea de Argeș și Cârțișoara – DN1 | Câmpuri și localități distincte de pădure. Masca satelitară reduce copacii pe teren agricol și în zone construite. Clădirile și parcelele individuale rămân aproximative. |
| Poenari – Vidraru – valea Capra | Versanți împăduriți, conifere amestecate cu foioase și culori de toamnă separate între ele. Masca controlează densitatea, iar compoziția folosește etajul de vegetație. |
| Bâlea Lac și serpentinele alpine | Pajiște, grohotiș, jnepeniș jos și zăpadă care persistă mai mult pe pante umbrite. Arborii înalți devin mai rari în trecerea spre golul alpin. |
| Bâlea Cascadă | Pădurea măsurată folosește în continuare pozițiile din pachetul dedicat. Umbrele folosesc o geometrie mai ieftină, iar siluetele depărtate păstrează tranziția frunzelor. |

Comparația se bazează pe fotografii la repere de-a lungul DN7C și pe descrierea habitatelor. Registrul de imagini nu acoperă vizual fiecare metru al traseului. [Galeria DN7C](https://commons.wikimedia.org/wiki/Transf%C4%83g%C4%83r%C4%83%C8%99an) · [Vidraru toamna](https://www.booktoursromania.com/discover-romania-autumn-splendor-a-journey-through-vibrant-colors-and-rich-scents/) · [Vegetația Munților Făgăraș](https://www.primaria-fagaras.ro/tara_fagarasului/detaliu/72)

Masca DN7C are 24 m pe pixel și derivă din ESA WorldCover 2021 v200, dalele N42E024 și N45E024. Cele trei canale separă arborii, terenul agricol și zonele construite. Molizii și fagii de la drum refolosesc geometria din studiul Bâlea. Jnepenișul este reprezentat prin mici grupuri de coroane turtite. Primăvara se deschid frunzele, vara domină verdele matur și iarba uscată la altitudine mică, toamna se colorează și cad frunzele foioaselor, iar iarna rămân ramurile și coniferele. Pozițiile plantelor individuale sunt sintetice. [ESA WorldCover, CC BY 4.0](https://esa-worldcover.org/en/data-access) · [Studiu de habitat Natura 2000](https://mmediu.gov.ro/app/webroot/uploads/files/3.%20Studiu%20de%20evaluare%20adecvata%20.pdf#page=68)

`bake_dn7c_land_cover.py` folosește axul, originea și proiecția din `sector.json`. Profilul `source/DN7C-worldcover.json` stabilește rezoluția, marginea și porțiunea de traseu. Pentru altă regiune se poate transmite `--profile`, iar pentru un eșantion `--stations START_M END_M`. Atlasul înregistrează în RGB măștile folosite de shader, iar în canalul alfa codul original WorldCover (0 pentru date lipsă). În catalog sau în metadatele sectorului, `land_cover.base` și `land_cover.habitat` indică prefixele resurselor Godot, fără extensie. Masca detaliată de la Bâlea acoperă 237 × 367 celule de 10 m. Plantele de pe acostament și aflorimentele eșantionează poziția din atlas indiferent de kilometraj. Clasa „teren gol sau vegetație rară” combinată cu panta indică un loc posibil pentru rocă. Forma și poziția fiecărui bolovan sunt estimate.

Materialul terenului folosește variație continuă ancorată în coordonatele lumii la două scări pentru a reduce repetarea scanării pe versanți. În aria măștii Bâlea, clasa de teren gol influențează amestecul de rocă, iar clasele de arbori și arbuști îl reduc pe pantele blânde. În rest, altitudinea și panta oferă estimări; variația culorilor și rocile individuale nu reprezintă o hartă geologică măsurată. Măștile sezoniere și datele de altitudine existente continuă să fie aplicate.

Rafinarea geometrică pornește din interpolarea monotonă a DEM-ului. Panta și curbura controlează amplitudinea detaliului procedural și a eroziunii. În vecinătatea cotelor sursă, a drumurilor și a apei, corecția se estompează. Cota evaluată chiar în centrul pixelului DEM rămâne cea din raster. Modelarea racordurilor, săpăturilor și tablierelor se aplică ulterior la export. Subdivizarea suplimentară folosește eroarea la mijlocul a șase secțiuni pe placă. Exportul raportează numărul de muchii comune verificate și abaterea maximă după racordare. Pentru verificarea drumului, scriptul compară hashurile axului, carosabilului și marcajelor cu buildul instalat.

Opțiunea `-Acoperire` acceptă un GeoTIFF ESA WorldCover pentru a reduce corecția în pădure și a o suprima în clase precum apa, culturile și zonele construite. Acoperirea satelitară clasifică suprafața. Cotele provin din DEM. `terrain-confidence.tif` conține patru benzi georeferențiate: cota sursă interpolată, corecția inferată, distanța până la cel mai apropiat centru DEM în pixeli sursă și indicatorul de protecție pentru drum și apă. Harta raportează proveniența și suportul local, fără a estima o probabilitate de eroare. [Copernicus DEM](https://dataspace.copernicus.eu/explore-data/data-collections/copernicus-contributing-missions/collections-description/COP-DEM) · [ESA WorldCover](https://esa-worldcover.org/en/data-access)

`-DoarGenereaza` lasă exportul într-un director de lucru, iar `-ReiaDin <director> -DoarImpacheta` ambalează scena acolo. Pentru comparația în motor, `capture_dn7c_audit.gd` acceptă câmpul opțional `corridor_scene` în manifestul de captură. Folosește o scenă împachetată cu același drum și aceeași origine ca sectorul activ. `audit_terrain_refinement.py` produce o comparație cu aceeași lumină a DEM-ului interpolat și a suprafeței rafinate, împreună cu harta corecțiilor.

Pe stâncă, proiecția materialului se deformează continuu în coordonatele lumii. Fisurile sintetice se îngustează și dispar în funcție de variația locală a rocii. Harta de înălțime a scanării modifică proiecția în funcție de unghiul de vedere în prim-plan, cu estompare între 12 și 30 m. Efectul este la nivel de material. Silueta și contactul fizic depind de geometria exportată. [Scanarea Rock Face și harta de înălțime](https://polyhaven.com/a/rock_face)

`audit_dn7c_landscape.py` lansează implicit zece procese și raportează pădurea, culturile și zona construită înainte, înapoi și de ambele părți ale drumului. Eșantionează la 38 m de ax și verifică axul față de masca lacului.

```powershell
python native/transfagarasan/audit_dn7c_landscape.py build/DN7C assets/world/terrain-scans/dn7c-land-cover.png build/DN7C/landscape-audit.json --workers 10
```

## Sectoare de randare și contact

`bake_corridor_render.gd` împarte triunghiurile originale în celule de 480 m, cu celule de 960 m pentru relieful depărtat. Vârfurile sunt relative la originea fiecărei celule, iar UV-urile rămân cele ale traseului. Godot elimină din randare celulele din afara cadrului. Marcajele și acostamentul au și limite de distanță. Pachetul comprimat `corridor_render.scn` are aproximativ 45 MiB și conține geometria rezidentă. [Contoarele de randare ale viewportului Godot](https://docs.godotengine.org/en/4.5/classes/class_viewport.html#enum-viewport-renderinfotype)

`corridor_contact_tiles.gd` păstrează în Jolt cel mult 25 de celule din jurul vehiculului, cu materiale distincte pentru asfalt, pietriș și sol. Marginea de 55 m evită reactivarea repetată când mașina oscilează lângă o graniță. Un salt din pauză pregătește coliziunile înainte să repoziționeze vehiculul.

Vegetația în dale, vegetația de acostament și stâncile scanate sunt generate doar pentru volume care intersectează câmpul vizual al camerei, cu o margine pentru rotație și deplasare. Modelul detaliat al pădurii începe încărcarea atunci când apare o dală vizibilă care îl poate folosi. Detaliile deja generate pot rămâne temporar în apropiere, în limitele cache-ului de distanță. Contactele Jolt continuă să urmeze mașina.

### Textura ierbii și versanții

`preview_terrain.gdshader` păstrează scanurile și culorile sezoniere. Filtrarea folosește dimensiunea în lume a pixelului, cu o amprentă puțin mai mare la unghi razant. Microrelieful se estompează gradual când pixelul acoperă deja o porțiune mare de sol. Tufele joase și firele de iarbă se retrag treptat în suprafață cu distanța. Vârfurile de la marginea exterioară a acostamentului sunt ridicate cu 4,2 cm față de teren pentru a reduce intersecțiile dintre cele două plase.

Generatorul folosește interpolare cubică monotonă pentru versanți și eșantionarea inițială pentru profilul DN7C. Dalele de 480 m deja apropiate de traseu primesc o grilă de 15 m dacă diferența de cotă între probele interioare ajunge la 150 m. Normalele de la margine sunt comune celor două dale și urmează rezoluția mai grosieră a îmbinării. Aceeași geometrie de lângă drum este folosită de randare și de contactele Jolt. Importul curent a rafinat 100 de dale, numărate în `mesh.refined_steep_tiles` din manifest.

## Bugetul GPU la 1440p

În captura de la km 61,317, modul Nativ la 2560 × 1440 a raportat aproximativ 39–40 ms pe GPU și 1,3 ms CPU în renderer. Timpul GPU explică plafonul de aproximativ 25 FPS în acea scenă. Logul reviziei noi include separat contoarele de primitive ale randării vizibile și ale umbrelor.

Harta soarelui folosește un singur atlas de 4096 px cu adâncime extinsă. Umbrele se estompează de la 48% din raza utilă. Normal bias și filtrarea au fost ajustate pentru pante și suprafețele aproape paralele cu lumina. Modul Nativ păstrează rezoluția 3D de 2560 × 1440, cu SMAA implicit, compunere GI la jumătate de rezoluție și un buget SSR mai mic pe asfalt uscat decât pe ud. [Moduri pentru umbre direcționale în Godot](https://docs.godotengine.org/en/4.5/classes/class_directionallight3d.html)

După acele schimbări, logul de la km 57,908 indică **7,17 ms GPU**, aproximativ **1,09 milioane de primitive vizibile** și **0,98 milioane pentru umbre**. La aceeași scară de randare, costul sistemului de umbre depinde de modelele prezente. GLB-ul Fiat conține 903.778 de triunghiuri, dintre care peste 840.000 pe roți. Este o sursă importantă în acea zonă. Pădurea și caroseria pot acoperi porțiuni diferite din buget la alte poziții. Contoarele reprezintă geometrie trimisă și nu oferă singure timpii fiecărei pase.

Pădurea din Bâlea Cascadă folosește versiunile simplificate ale acelorași arbori în atlasul de umbre. Molidul trece de la 14.282 la 2.520 de triunghiuri per exemplar pentru umbră, iar fagul de la 17.674 la 5.708. Suprafețele vizibile păstrează modelul detaliat în apropiere, apoi trec la atlasul de siluete. Vehiculele CAD folosesc scena importată de Godot cu LOD și mesh de adâncime atunci când este disponibilă.

Cauciucul are rugozitate ridicată și un răspuns specular redus. La roata integrată Iveco, materialul separă prin raza față de butuc cercul de cauciuc și zona metalică. Lumina ambientală de zi, energia SDFGI și contribuția SSIL au fost reduse pentru contactul vizual de sub mașină și zonele în umbră. Reflexiile pe carosabilul ud rămân active.

Logul include ora standard EET, starea umbrei soarelui și numărul de primitive pentru pasele vizibile și de umbre. Pentru măsurători pe pase, pornește cu `OPENGLOBE_GPU_PROFILE=1` în mediu. Compară aceeași mașină, poziție, direcție, vreme și rezoluție la amiază și noaptea. [Opțiunea Godot de profilare GPU](https://docs.godotengine.org/en/4.5/tutorials/editor/command_line_tutorial.html)

Proba controlată `check_day_render.gd` fixează camera la Bâlea Cascadă și folosește un viewport de 2560 × 1440. În revizia anterioară, mediana a fost de **12,97 ms ziua**, **12,02 ms ziua fără umbrele arborilor**, **11,74 ms ziua fără umbrele soarelui** și **11,73 ms noaptea**. Geometria simplificată folosită pentru umbrele pădurii are o limită de vizibilitate de aproximativ 122 m în jurul camerei. Acea geometrie rămâne stabilă în timpul tranziției modelelor vizibile și al rafalelor de vânt. Proba măsoară o scenă statică pe Vulkan.

După rafinarea versanților și filtrarea ierbii, proba statică pe RX 6750 XT a măsurat **12,30 ms GPU ziua** și **11,04 ms noaptea**. Proba de contact a confirmat gabaritul în tuneluri și continuitatea carosabilului după Vidraru.

## Portaluri și continuitatea terenului

Importul păstrează relieful natural peste secțiunile adânci. La portaluri și în secțiunile puțin adânci, celulele scoase pentru gabarit primesc o bază sub carosabil și pereți de racord în afara deschiderii utile. Asfaltul se prelungește pe ambele margini până sub baza căptușelii. Acoperirea bolții pornește din profilul ancadramentului. În celulele unde există deja teren, importul decupează racordul în planul fiecărui triunghi și păstrează porțiunile aflate cu cel puțin 18 cm deasupra terenului. În celulele excavate, acoperirea continuă peste deschidere. Se evită astfel două suprafețe aproape coincidente care își dispută pixelii la distanță. Portalurile și interiorul sunt reconstrucții bazate pe axul OSM și pe cotele Copernicus. [Descrierea oficială a traseului și a tunelului Capra–Bâlea](https://eur-lex.europa.eu/legal-content/RO/TXT/PDF/?uri=NIM%3A202403220#page=12)

Galeria de la km 106,67 și cele trei galerii de la sud de tunelul Bâlea, la km 114,40–114,61 în joc, au placă de beton, grindă pe margine, zid spre amonte și stâlpi marcați spre vale. Tunelul principal își păstrează bolta. Pozițiile folosesc axul cartografiat, iar dimensiunile stâlpilor și finisajele sunt aproximări după fotografie. [Galeria OSM de la km 106,67](https://www.openstreetmap.org/way/299732757) · [Vedere din galeria sudică](https://kartaview.org/details/1278559/2769) · [Inventarul de lucrări DN7C](https://www.apdp.ro/documents/dp/2017/DP_171%28240%29_2017.pdf#page=29)

Proba `check_tunnel_clearance.gd` parcurge cele 21 de secțiuni acoperite de pe DN7C principal. A confirmat 5.675 de contacte pe asfalt și teren la toate cele 204 probe deasupra racordurilor de portal. Gabaritul a fost liber. În cele patru galerii s-a găsit flancul deschis în 74 din 83 de secțiuni. Celelalte nouă au întâlnit stâlpi. După Vidraru, cele 243 de probe Jolt pe asfalt au dat cota minimă de 831,223 m. Proba măsoară geometria de coliziune.

```powershell
& $godot --headless --path . --fixed-fps 120 --script res://native/transfagarasan/check_tunnel_clearance.gd -- --vehicle=1
```

## Audit foto al traseului

`audit_dn7c_visual.py` parcurge DN7C de la un capăt la celălalt în buildul Vulkan. Salvează câte un cadru la 500 m, ambele portaluri ale fiecărui tunel, vederi laterale spre poduri și cadre din ambele sensuri la Vidraru. Punctele ridicate peste modelul digital de elevație sunt incluse ca posibile lucrări de artă. Raportul HTML pune capturile lângă fotografii Wikimedia Commons, Panoramax și KartaView, cu poziția, distanța până la referință și atribuirea. Pentru cadrele stradale KartaView verifică și orientarea când captura din joc este realizată din drum. Raportul marchează miniaturile indisponibile. Toate cadrele din joc folosesc vreme senină și aceeași oră. [API foto KartaView](https://kartaview.org/doc/photos) · [Catalogul public Panoramax](https://docs.panoramax.fr/federated-catalog/overview/)

Lista din `diferente.md` folosește măsurători ale geometriei. La Vidraru intersectează betonul vizibil și carosabilul pe aceleași verticale. La poduri caută tablierul și diferența de cotă în ax. La tuneluri caută porțiuni din boltă descoperite deasupra. Golurile laterale și aspectul racordului se verifică în perechile de imagini. Fotografiile pot avea data, orientarea și câmpul vizual diferite. Punctele candidate au nevoie de verificare înainte de a selecta o structură de pod.

### Catalogul de materiale DN7C

`audit_dn7c_materials.py` folosește registrul de fotografii și metadatele din auditul vizual. Împarte cei 149,816 km în segmente de 250 m, recuperează imaginile disponibile și acceptă numai sursele cu licență reutilizabilă și atribuire identificată. Din fotografii salvează decupaje comentate și propune suprafețe uniforme, suficient de detaliate, pentru verificare ulterioară. Catalogul păstrează coordonatele decupajului, poziția de-a lungul traseului, fișierul-sursă, autorul și licența. Fișierele pot fi folosite pentru calibrarea materialelor PBR, apoi candidatele aprobate pot fi pregătite prin corectarea perspectivei și eliminarea iluminării capturate.

```powershell
$py = Join-Path $env:LOCALAPPDATA 'OpenGlobeToolchain/DN7C-Python/Scripts/python.exe'
& $py -X utf8 native/transfagarasan/audit_dn7c_materials.py
```

`build/DN7C/audit-materials` conține `manifest.csv` pentru decupaje, `sources.csv` pentru fotografii, `route_coverage.csv` pentru golurile de acoperire și `verified.jpg` pentru decupajele aprobate vizual. `--offline` reface catalogul din fotografiile locale. Au fost descărcate 398 din 405 fotografii indexate. Imaginile acoperă 270 din 600 de segmente. Din 2.171 de decupaje, 24 sunt verificate vizual. Fiecare fotografie acoperă un cadru la un moment dat. Amplasarea, lungimea și aspectul obiectelor din segmentele fără fotografii se păstrează ca estimări.

`map_dn7c_photos.py` proiectează pozițiile și direcțiile fotografiilor stradale în coordonatele sectorului DN7C. Scrie kilometrul, distanța laterală și gradul de încredere în `mapped-photos.json`. O potrivire directă cere cel mult 8 m față de ax, cel mult 25° diferență față de direcția drumului și o asociere neambiguă la serpentine. Manifestul `views.json` folosește poziția și azimutul sursă, cu înălțime și înclinare estimate. `capture_dn7c_audit.gd` acceptă `"photo_refinement": false` pentru comparații din aceleași poziții.

```powershell
& $py -X utf8 native/transfagarasan/map_dn7c_photos.py build/DN7C build/DN7C/photo-fit-refined --km 119.67 --views 4
```

`assets/world/dn7c-photo-refinement.json` conține corecțiile locale calibrate vizual la Bâlea, inclusiv zona de grohotiș, tonul asfaltului și un zid de sprijin. Configurația folosește stațiile traseului și originea sectorului. Dimensiunile zidului sunt estimări din imagini. Axa și cotele drumului rămân cele din datele sectorului. Indexul Sentinel indică acoperirea geografică și completează referințele stradale la scara versantului.

`assets/world/dn7c-photo-cases.json` conține zece intervenții locale de la km 70,838 până la km 147,499. Pentru galeria de la km 129,05, ordinea fotografiilor și identificatorii căilor OSM au prioritate față de GPS-ul degradat de la km 128,513. Scena folosește aceeași geometrie pentru învelișul galeriei și coliziune. Culorile versanților și asfaltului sunt calibrate pe zone cu tranziții la margini.

`prepare_dn7c_photo_calibration.py` construiește manifestele pereche din fotografiile locale. Auditul folosește ora sursei, coordonatele și declinația din ziua fotografiei, cu UTC estimat când metadatele omit fusul orar. La cadrul Bâlea contra luminii, centrul strălucirii este estimat manual în imagine. Direcția rezultată comandă soarele, umbrele, cerul și iluminarea apei în audit. Ora solară din acest cadru se deduce din direcția aplicată. Diferența față de estimarea din oră rămâne în raport. [Ecuațiile NOAA](https://www.gml.noaa.gov/grad/solcalc/solareqns.PDF)

După capturi, `report_dn7c_photo_calibration.py build/DN7C/photo-calibration` verifică perechile și produce `index.html` cu sursa, cadrul inițial și cadrul modificat.

### Audit la scară cu suprapunere

`audit_route_overlap.py` selectează fotografii din catalog pe kilometraj și direcția camerei. Randează poziții inițiale pe fotografie, caută trăsături comune, apoi proiectează punctele din joc pe geometria de coliziune. Pentru fotografiile cu o secvență GPS coerentă, folosește ordinea cadrelor pentru sensul de deplasare și testează azimuturi apropiate de acel sens. Camera de drum folosește cota carosabilului. Marcajele ajută la ordonarea variantelor pentru revizuire, iar validarea folosește repere 3D. OpenCV estimează poziția, orientarea și câmpul vizual din repere 2D–3D. Raportul acceptă poziția când reperele de verificare, excluse din ajustare, se încadrează în toleranță și sunt suficient de răspândite în imagine. Pragul implicit este 0,7% din diagonala fotografiei. Modelul presupune o fotografie perspectivă, cu centrul optic în centrul imaginii. Panoramele compuse și imaginile cu puține repere comune cer verificare.

```powershell
$py = "$env:LOCALAPPDATA\OpenGlobeToolchain\DN7C-Python\Scripts\python.exe"
& $py -m pip install opencv-python-headless
& $py -X utf8 native/transfagarasan/audit_route_overlap.py --start 0 --end 150 --limit 500 --spacing 140 --scan-step 400 --variants 9 --width 768 --settle-frames 3 --shards 24 --shard-workers 12 --gpu-workers 4 --workers 24 --fast-capture --resume
```

`--scan-step` adaugă patru capturi de inspecție la fiecare stație. `--fast-capture` reduce costul căutării poziției camerei. Cadrele validate se randează la calitatea normală a auditului. `--gpu-workers` limitează câte procese folosesc Vulkan simultan pe Windows, iar calculele de geometrie rulează fără fereastră. Indexul lotului se actualizează după fiecare sector. `--fetch` completează lotul din metadatele KartaView deja indexate. `--references native/transfagarasan/source/Vidraru-photo-views.json` adaugă vederile disponibile din afara carosabilului. Un manifest propriu poate folosi `image` relativ la manifest, `station_m` și `camera_gps` cu `target_gps` (latitudine, longitudine, cotă), plus `fov_deg`. Pentru scene modificate, folosește un director `--output` nou. `--compare-scene res://…/corridor_render.scn` reaplică aceleași camere unei scene alternative cu aceeași origine ca DN7C.

Raportul include suprapunere cu opacitate reglabilă, diferențe de contur pentru cadrele aliniate, distanțe la repere și sectoare de revizuit. `review-sectors.json` păstrează observațiile despre relief, drum și structuri de la o reluare la alta. Pentru imagini nealiniate, punctele selectate în HTML se pot exporta și reintroduce prin `--ties`. `--resume` reia fazele terminate cu manifest identic în același lot.

### Vidraru și profilul versanților

`bake_dn7c_prepared_terrain.gd` salvează relieful, ancorele arborilor de la Vidraru și măștile de teren într-o scenă pregătită. Numele scenei este calculat din conținutul geometriei sursă, al axului și al metadatelor. Jocul o încarcă automat când corespunde datelor active și folosește scena sursă dacă lipsesc fișiere ale sectoarelor. `Regenereaza-Teren.ps1` pregătește scena la finalul instalării.

Geometria pentru terenul apropiat, carosabil, acostamente și marcaje este grupată în sectoare vizuale de 1.440 m. Jocul citește în fundal sectoarele spre care se îndreaptă mașina și eliberează sectoarele ieșite din raza camerei. La salt, geometria vizibilă este pregătită la destinație. Relieful îndepărtat rămâne disponibil pe tot traseul. Coliziunile au propriul cache, alimentat din aceleași plase. Măștile pregătite pe vârfurile plasei descriu stânca expusă, solul și pajiștea în funcție de pantă și altitudine. Shaderul le combină cu vegetația cartografiată, vremea și lumina solară.

DN7C folosește un profil de relief în lungul întregului coridor. Detaliul geometric se aplică după pantă și altitudine, cu amplitudine locală mai mare între Poenari, malurile Vidraru, Capra și coborârea de la Bâlea. Zonele carosabile de pe ax și ramificații au o margine protejată. La lacuri, profilul păstrează racordul imediat cu apa. Straturile de sol, rocă, grohotiș și mușchi folosesc acoperirea terenului, panta, sezonul și umezeala. Cotele provin din modelul de elevație al coridorului. Detaliul dintre punctele măsurate este estimat.

Terenul, pădurea și reflexiile lacurilor folosesc orizontul calculat din DEM în 16 direcții. Terenul interpolează vizibilitatea soarelui între vârfurile plasei. Azimutul și înălțimea soarelui vin din ceasul sectorului, iar norii reduc diferența dintre porțiunile însorite și cele umbrite. Umbrele obiectelor din apropiere folosesc o singură proiecție direcțională. Manifestul `capture_dn7c_audit.gd` acceptă `"slope_refinement": false` pentru comparații înainte și după din aceleași camere.

`terrain_profile_focus` păstrează rădăcina DEM și crește densitatea geometriei în celulele de la Vidraru și din jurul serpentinelor Bâlea. Reconstrucția defileului din aval este o corecție locală din fotografii, cu intrare și ieșire continuă în DEM. Cotele și geometria DN7C se verifică prin hash înainte de instalare. Cota de lucru este 830 m pentru lac și 834 m pentru coronament. [Fișa tehnică Vidraru](https://jesi.astr.ro/wp-content/uploads/2025/12/7_DAN-STEMATIU.pdf#page=4)

`collect_vidraru_views.py` completează catalogul stradal cu fotografii de baraj, lac și panorame din Wikimedia Commons. `source/Vidraru-photo-views.json` fixează camerele geografice, inclusiv cele aeriene. Manifestul diferențiază GPS-ul documentat de pozițiile estimate. Vederile de sezon folosesc aceeași cameră. Verificarea de apă evaluează separat amontele și avalul la nivelul feței de beton, înainte de publicarea scenei.

Betonul folosește variații de cofraj, reparații și scurgeri verticale. Oțelul zincat are granulație și patină controlate în coordonate mondiale. Două segmente scurte, amplasate aproximativ după fotografiile stradale din 2018, folosesc oțel oxidat lângă Vidraru și vopsea alternată roșu-alb pe porțiunea alpină. [Lisă oxidată](https://kartaview.org/details/1278559/4894) · [Lisă alpină](https://kartaview.org/details/1278559/2502) · [Galerie de beton](https://kartaview.org/details/1278559/2769) · [Parapet Vidraru](https://commons.wikimedia.org/wiki/File:DN7C_road_sign_to_B%C3%A2lea_Lac_with_a_sleeping_dog,_Vidraru_Dam_(IMG_4161).jpg)

La racordul vestic, versantul folosește geometria subdivizată a terenului pentru muchiile stâncii, ravene, pintenul din aval și trecerea la mal. Racordul de lângă portal păstrează decupajul de acces al terenului. Motorul folosește aceeași geometrie pentru coliziune și reflexie. Materialul combină zone de stâncă și vegetație din fotografia lui Cioboata Andrei cu detaliul de aproape din scanările locale. Coroanele de sub belvedere sunt incluse în reflexia lacului. Forma versantului este estimată din fotografii și din terenul disponibil. [Vederea de la statuia lui Prometeu](https://commons.wikimedia.org/wiki/File:Pohled_na_p%C5%99ehradu_od_sochy_Promethea.JPG) · [Atribuirea texturii](../../assets/world/terrain-scans/vidraru-cliff-reference.md)

În zona coronamentului, fața barajului are urme verticale de scurgere, rosturi de turnare și depuneri la cota apei. Parapetul are soclu, capac și grilă zincată. La capete apar portalul de beton, două alveole carosabile și indicatoarele Bâlea Lac și Cumpăna. Geometria alveolelor și marcajele sunt aproximări după fotografiile de acces. Ploaia și zăpada modifică materialele suprafețelor. [Accesul vestic](https://kartaview.org/details/1278559/4993) · [Indicatoarele](https://commons.wikimedia.org/wiki/File:DN7C_road_sign_to_B%C3%A2lea_Lac_with_a_sleeping_dog,_Vidraru_Dam_(IMG_4161).jpg)

```powershell
python native/transfagarasan/audit_dn7c_visual.py
python native/transfagarasan/audit_dn7c_visual.py --quick --out build/DN7C/audit-visual-quick
```

`--step-m` stabilește pasul dintre cadrele de traseu. `--offline` rulează capturile și măsurătorile. `--refresh-photos` reutilizează capturile ca să refacă referințele. `--kartaview-sequence` permite alegerea uneia sau mai multor secvențe publice. Programul deschide un proces separat, cu salvarea jocului dezactivată.

### Vegetația versanților și densitatea pe direcții

`bake_dn7c_forest.py` folosește harta ESA WorldCover, modelul ETH al înălțimii coronamentului și geometria de teren a buildului. Manifestul indexează pozițiile din fișierul binar pe dale de 384 m. În jurul camerei, aceleași poziții se împart în celule de 96 m și trec progresiv la modele 3D. Regula se aplică și în afara șoselei. Stratul îndepărtat se programează după distanța până la marginea dalei, într-un câmp vizual extins cu 200 m. Poziția anticipată folosește viteza pe 6 s, cu o deplasare maximă de 235 m. Se încarcă maximum patru dale regionale la fiecare actualizare. O dală îndepărtată care ajunge deja în raza de desenare își crește acoperirea în 1,4 s. Modelele 3D păstrează anticiparea de 2,2 s și 110 m. [ESA WorldCover](https://doi.org/10.5281/zenodo.7254221) · [ETH Global Canopy Height 2020](https://doi.org/10.3929/ethz-b-000609802)

Arborii procedurali de pe marginea șoselei se pregătesc cu până la șase secțiuni de 108 m în ambele sensuri, câte o secțiune pe cadru. Ordinea favorizează câmpul vizual și continuă apoi în jurul lui. Detaliile mici de la sol au propriul prag de randare. `check_forest_streaming.gd` verifică programarea pe un segment drept din centrul traseului și trecerea acoperirii de la zero la unu pentru o dală întârziată.

Arborii din celulele de 96 m primesc și coroane simplificate care apar numai în harta de umbre. Acestea se pregătesc în jurul camerei, inclusiv în afara direcției de privire, deoarece soarele poate proiecta umbra pe drum din lateral. Coroanele preiau contribuția modelelor detaliate între 56 și 112 m și respectă pierderea frunzișului. Raza solară implicită este de 310 m în Nativ, 230 m în Echilibrat și 150 m în Performanță. Harta de umbre direcționale păstrează o singură proiecție, cu estompare progresivă la capăt. Dalele vizuale încheie apariția cu materialul static, eliberând sloturile GPU rezervate tranziției. [Bufferul uniformelor Godot](https://docs.godotengine.org/en/4.5/classes/class_projectsettings.html#class-projectsettings-property-rendering-limits-global-shader-variables-buffer-size)

### Audit de prezentare

În fotografia unui sector împădurit de pe DN7C, umbra vegetației se vede deja în curbă și variază de la o coroană la alta. În captura locală de la km 128,639, configurația anterioară lăsa versantul din dreptul curbei luminat aproape uniform. Configurația nouă proiectează umbre distincte pe acel versant. [Fotografia DN7C, Nenad Filipović](https://www.nfilipovic.com/photography/mountains-and-nature/027-fagarash-mountains-2015)

Materialul de referință Rockstar arată diferențe clare între răspunsul pielii, al părului și al hainelor în prim-planuri. Pentru OpenGlobe, geometria personajului a fost subdivizată cu țintele de expresie și proporții, iar materialele pielii, părului și stofelor au reglaje separate. [GTA VI, materialul oficial](https://www.rockstargames.com/VI/an-extended-look)

Forza documentează o cameră opțională pentru drift și o corecție pentru zdruncinăturile camerei în mers. În OpenGlobe, camera de urmărire citește direct poziția orizontală interpolată a mașinii, păstrează amortizarea verticală și își deplasează ușor privirea în viraj după rotația măsurată. [Forza Horizon 5, Drift Camera](https://support.forza.net/hc/en-us/articles/21658140691475-FH5-Release-Notes-October-10th-2023) · [Forza Horizon 5, ajustarea camerei](https://forza.net/news/forza-horizon-5-celebrates-horizon-10-year-anniversary/)

```powershell
$godot = Join-Path $env:LOCALAPPDATA 'OpenGlobeToolchain/Godot-4.5.1/Godot_v4.5.1-stable_win64_console.exe'
$out = Join-Path $PWD 'build/DN7C/presentation-audit'
& $godot --path . --rendering-method forward_plus --rendering-driver vulkan --resolution 480x270 --position -25000,-25000 --audio-driver Dummy --script res://native/transfagarasan/audit_dn7c_presentation.gd -- --route=dn7c_full --vehicle=3 --samples=12 --size=2560x1440 "--output=$out"
```

`--station=128441` alege punctul de pornire în metri. `--samples` permite între 3 și 240 de poziții, din 18 în 18 m. `forest.csv` compară aceeași scenă cu raza și sursele de umbră vechi și noi. `chase.csv` măsoară ancora camerei în 1.452 de eșantioane la patru viteze și trei rate de viraj. Cadrele PNG înregistrează trei perechi pentru pădure și două vederi ale personajului.

Pe RX 6750 XT la 2560 × 1440, toate cele 12 poziții de lângă Bâlea au avut coroane pregătite pentru umbre. Timpul GPU median a fost 17,57 ms cu configurația anterioară de umbre și 17,48 ms cu cea nouă. Eroarea orizontală a ancorei camerei a scăzut de la un maxim de 1,685 m la 0,000 m în testul controlat. Valorile descriu această scenă de audit și modelul de urmărire.

### Setări și reflexiile lacurilor

**Esc → Setări** grupează opțiunile în **Afișare**, **Iluminare** și **Lume**. Profilul grafic alege valorile automate. Poți regla separat rezoluția, scara internă, sincronizarea verticală, limita de cadre, antialiasingul, iluminarea, distanța umbrelor, reflexiile, norii, ceața, pădurea și particulele. **Aplică** salvează în `user://dn7c_graphics.cfg`. Configurațiile mai vechi care conțin numai profilul grafic continuă să funcționeze.

Lacul proiectează o imagine a scenei dintr-o cameră oglindită sub nivelul apei. Camera folosește același cer și aceeași geometrie de relief, cu un material simplificat pentru versanți. Geometria sub nivelul apei este tăiată din această vedere. Textura HDR folosește 896 px aproape și 576 px la distanță în profilul Nativ. Celelalte profiluri folosesc 576 px și 416 px. Pragurile diferite la apropiere și depărtare stabilizează schimbarea de rezoluție. Reproiecția păstrează coordonatele mondiale ale suprafeței și filtrează siluetele subpixel. [Proiecția camerei Godot](https://docs.godotengine.org/en/4.5/classes/class_camera3d.html#class-camera3d-method-get-camera-projection) · [Texturi HDR din viewport](https://docs.godotengine.org/en/4.5/classes/class_viewport.html#class-viewport-property-use-hdr-2d)

Camera include siluetele individuale din datele pădurii. Ele folosesc aceleași poziții, înălțimi și faze sezoniere ca în scena principală. Ramurile de iarnă au o textură separată, cu mipmapuri proprii. Apa reflectă ramurile goale ale foioaselor și coroanele coniferelor. MSAA 2× și filtrarea acoperirii atenuează aliasingul marginilor. Se construiesc cel mult opt celule la fiecare captură, iar coroanele noi intră progresiv în reflexie. Reflexia acoperă vegetația statică din atlas. Vehiculele și personajele sunt în afara acestei treceri. [Antialiasing Godot](https://docs.godotengine.org/en/4.5/tutorials/3d/3d_antialiasing.html)

Apa combină unde de gravitație cu mai multe lungimi de undă. Ondulațiile mărunte se estompează cu distanța și sub dimensiunea unui pixel, iar suprafața îndepărtată folosește valurile mari și o rugozitate ușor crescută. Vântul și furtuna schimbă amplitudinea și rugozitatea, iar înotătorul produce unde locale. Geometria apei se suprapune controlat cu malul în ambele lacuri. Măștile de țărm limitează suprapunerea la 6 m la Vidraru și 4 m la Bâlea, păstrează carosabilul jos liber și sunt eșantionate și de fizică. Carosabilul și terenul își păstrează propriile coliziuni. Fundul fizic al lacului este terenul disponibil în joc, cu adâncimi aproximative. Distanța de la mal controlează sedimentul, estomparea și undele din zona puțin adâncă.

Reflexia planară pornește când lacul este aproape și intersectează câmpul vizual. Camera oglindită și matricea de proiecție se actualizează după poziționarea camerei principale. SubViewport-ul copil randează o singură textură înainte de cadrul principal, inclusiv cu camera staționară, când cerul sau vegetația se pot mișca. Până la ieșirea din raza lacului, o panoramare scurtă poate păstra reflexia activă. Deformarea reflexiei urmărește abaterea razei reflectate de normala valului față de cea reflectată de suprafața plană. Lacul folosește SSR când reflexia planară este dezactivată din setări. [Ordinea viewport-urilor în Godot 4.5.1](https://github.com/godotengine/godot/blob/4.5.1-stable/servers/rendering/renderer_viewport.cpp)

```powershell
$godot = Join-Path $env:LOCALAPPDATA 'OpenGlobeToolchain/Godot-4.5.1/Godot_v4.5.1-stable_win64_console.exe'
$out = Join-Path $PWD 'build/DN7C/lake-detail-audit'
& $godot --path . --rendering-method forward_plus --rendering-driver vulkan --resolution 480x270 --position -25000,-25000 --audio-driver Dummy --script res://native/transfagarasan/check_appearance_settings_lake.gd -- --route=dn7c_full --vehicle=3 "--output=$out"
```

Auditul verifică reglajele faciale și setările grafice. Proba de sincronizare schimbă culoarea unei zone din textura reflexiei la fiecare cadru și verifică pixelul citit în viewport-ul principal. Măsoară separat rotația, translația cu zoom și camera staționară. Celelalte probe verifică SSR, ceața subacvatică și coroanele reflectate vara și iarna. Fișierele `vidraru-apus.png`, `vidraru-apus-reflexie-fara-copaci.png` și `vidraru-apus-ssr.png` folosesc aceeași cameră și aceeași lumină. `vidraru-apus-deschis.png` arată scena dintr-o poziție joasă, `vidraru-mal-zi.png` arată racordul cu malul, iar `vidraru-sub-apa.png` arată vizibilitatea subacvatică.

### Compoziția pădurii

Fagul domină în multe dintre zonele joase și în parte din etajul montan. Bradul alb formează pâlcuri cu fagul, iar molidul predomină spre limita superioară a pădurii. Mesteacănul și plopul tremurător apar mai rar, ca specii pioniere. Proporțiile din joc sunt estimate după altitudine și tipul de habitat. Stratul regional `dn7c-canopy-habitats.bin` schimbă specia coronamentului existent și păstrează coordonatele și înălțimile generate din raster. Modelul de brad folosește geometria CC0 Fir Tree 01, pregătită pentru randarea în apropiere și pentru atlas. [Planul oficial de management al Munților Făgăraș](https://apepaduri.gov.ro/app/webroot/uploads/files/2016-03-23_Planul_Management_Muntii_Fagaras_Piemontul_Fagaras.pdf) · [Modelul Poly Haven](https://polyhaven.com/a/fir_tree_01)

`bake_dn7c_habitat_layer.py` regenerează stratul de specii al coronamentului regional existent. `bake_balea_forest.py` folosește același model pentru zona detaliată, iar `bake_dn7c_forest.py` include clasificarea direct când reconstruiește complet coronamentul. `stage_fir_model.py` îmbină trunchiul din modelul existent cu o coroană etajată și textura de ace Fir Tree 01. Imaginea de ace folosește difuzul și masca de transparență din resursa Poly Haven.

`audit_dn7c_forest.py` măsoară patru direcții față de traseu și patru benzi între 45 m și 3,9 km. CSV-ul include suprafața clasificată ca pădure în ESA, procentul celulelor de pădure cu arbori plasați, numărul de instanțe pe hectar și înălțimea medie din joc și din rasterul ETH. Densitatea de instanțe depinde de distanță. Clasificarea ESA descrie suprafața împădurită. Pentru procentul real al acoperirii cu coroane, opțiunea `--density-map` acceptă un GeoTIFF cu valori între 0 și 100. [Copernicus Tree Cover Density](https://land.copernicus.eu/en/products/high-resolution-layer-forests-and-tree-cover?tab=tree_cover_density)

```powershell
$height = Join-Path $env:LOCALAPPDATA 'OpenGlobeToolchain/DN7C-DEM/ETH-Canopy-Height-DN7C.tif'
$py = Join-Path $env:LOCALAPPDATA 'OpenGlobeToolchain/DN7C-Python/Scripts/python.exe'
& $py native/transfagarasan/bake_dn7c_forest.py --height-map $height
& $py native/transfagarasan/audit_dn7c_forest.py --height-map $height
```

### Viteză și cameră

Forța longitudinală este aplicată în direcția roții bracate, la punctul de contact. Când roțile față trag într-un viraj, combinația de forțe păstrează mai mult sprijin lateral în interiorul aceleiași elipse de aderență. La bracaj mic și aderență bună, controlul tracțiunii intervine mai puțin agresiv la viteze mici. În slalomul de la 3 m/s, Fiat 500 a ajuns la 7,95 m/s, iar Mini Cooper la 8,17 m/s. Proba separată de contact a păstrat bugetul de 3.900 N și a măsurat 2.914 N lateral, față de 2.528 N în combinația anterioară.

Direcția își crește treptat răspunsul peste 19 m/s și folosește rezerva de aderență estimată de anvelope. La viteză mică, intervenția de cuplu ține cont de aderența disponibilă pe toate roțile motoare. Când o roată patinează mult, frâna ei poate absorbi o parte din cuplul aplicat local. Diferențialul folosește rezerva longitudinală rămasă după forța laterală. Corecția de viteză mică se estompează între 5 și 11 m/s. Când roțile față patinează în viraj la viteză mare, controlul tracțiunii intervine mai devreme pentru a păstra forța laterală.

Mouse-ul rotește camera la persoana a treia pe o orbită în jurul caroseriei. Direcția aleasă rămâne fixă în lume când șasiul virează sub cameră. Privirea se mută lin dinspre drum către centrul mașinii, iar câmpul vizual nu se schimbă la rotirea verticală. Camera se apropie dacă întâlnește un obstacol și revine progresiv la distanța aleasă. În mers, revenirea în spatele mașinii începe după 1,8 s fără input sau după 3 s pentru unghiurile joase. Camera de capotă își păstrează punctul de observație și rotește privirea. **V** schimbă perspectiva, **C** și rotița schimbă distanța. Meniurile eliberează cursorul.

`check_vehicle_contact.gd` verifică un tur complet cu risc de trecere peste ±180°, primul pixel de mouse, înălțimea la unghi jos, păstrarea direcției la viraj, revenirea în mers și punctul fix din modul capotă. În proba la 120 Hz, primul pixel a produs o rotație de 0,040°, iar raza orbitei libere a avut o abatere sub 1 mm.

### Iluminare nocturnă

După apus, contribuțiile SDFGI și SSIL scad progresiv. Lumina ambientală rece se aplică și terenului apropiat, independent de distanța camerei până la dale. Ceața de noapte pornește progresiv din apropiere și folosește o culoare mai întunecată. `check_alpine_night.gd` capturează versantul din două poziții alpine și vederea interioară a celor trei galerii sudice.

## Asfaltul DN7C și gropile

Materialul combină hărțile PBR fotografice cu `DN7C-Distress.png`, o textură proprie de 2.048 px pentru fisuri, petice și agregat desprins. `make_asphalt_distress.py` o reproduce cu NumPy, Pillow și SciPy. Lățimea și nuanța acostamentului variază pe teren, iar materialul trece din pietriș în sol către marginea exterioară.

Gropile de pe DN7C folosesc aceeași geometrie pentru randare și contactele Jolt. Generatorul are patru profile de gropi și tasări line. Șase avarii rare din asfaltul foarte uzat au adâncimi nominale între 29 și 39 cm. Proba `check_pothole_contact.gd` a măsurat până la 36,9 cm în geometria finală. La trecerea unui Mini peste groapa de la km 36,962, roata a coborât cu 8,3 cm pe cursa suspensiei.

La îmbinare, carosabilul și marginea măsoară textura asfaltului în aceeași grilă de metri, inclusiv pentru materialul uzat. Marginea păstrează agregatul asfaltului, apoi trece printr-o bandă neregulată de praf și pietriș spre sol. Umezeala schimbă culoarea și rugozitatea acostamentului împreună cu asfaltul.

Asfaltul are șase clase de întreținere pe segmente de 720 m, de la asfalt nou la asfalt peticit des. Shaderul amestecă gradual clasele și variază dimensiunea, vârsta, forma, rugozitatea și relieful vizual al peticelor. Pachetul include 485 de gropi din șapte familii și 102 tasări mai late, amplasate în porțiunile mai uzate și cu pantă mică. Gropile și tasările sunt triangulate în geometria fizică a drumului.

Pe asfaltul cel mai uzat sunt 41 de gropi mari cu lungimi de aproximativ 2,9–4,8 m și lățimi de 1,4–2,1 m. Conturul lor este neregulat, iar forma gropii este folosită atât de pneuri, cât și de calculul reținerii apei.

Fiecare liniuță a marcajului axial întrerupt este o coardă dreaptă în plan, orientată după curba drumului. Altitudinea marcajului urmărește suprafața asfaltului, iar dungile continue de margine urmăresc conturul drumului.

`balea_wheel_effects.gd` folosește contactul Jolt, alunecarea combinată, sarcina, zăpada și apa de sub fiecare pneu. Asfaltul primește urme de cauciuc la alunecare și stropi la trecerea prin apă. Pietrișul și pământul ridică praf, solul saturat aruncă noroi, iar zăpada lasă urme și pulbere. Două loturi instanțiate cu buget fix desenează particulele și urmele temporare. Particulele se actualizează la aproximativ 30 Hz.

Importatorul caută pe triunghiurile carosabilului cea mai joasă cale de revărsare din fiecare depresiune și salvează cota ei împreună cu cota fundului. Apa se acumulează până la acea limită, în funcție de umezeală și capacitatea locală de retenție. Pe DN7C, bălțile urmează cota apei și geometria drumului. Adâncimea și sedimentele schimbă culoarea și reflexiile. Pneul compară aceeași cotă a apei cu punctul său de contact Jolt pentru a estima aderența.

Auto Hold este implicit la toate vehiculele CAD și folosește frâna de serviciu. Dacă ții **S** apăsat din mers, mașina frânează și cuplează marșarierul după aproximativ 0,22 s de staționare aproape completă cu sprijin la sol. Dacă eliberezi **S** la oprire, Auto Hold menține mașina pe loc. **W** eliberează frâna pentru plecarea înainte.

**Space** simulează o frână de mână mecanică pe puntea spate. Cursa virtuală crește în 0,42 s și revine în 0,19 s. În mers folosește o fracție mai mică din cuplul disponibil, iar aproape de staționare poate aplica forța completă de parcare. Pe puntea spate, pneul primește împreună cuplul transmisiei și frânarea. ABS reglează componenta de serviciu, iar blocarea rezultă din forța disponibilă la pneu. O roată blocată trece gradual la frecare în direcție opusă alunecării. [Model SAE pentru frânare și virare combinate](https://www.brachengineering.com/content/publications/SAE-2000-01-0357-Brach-Engineering.pdf#page=4)

## Vizibilitate și frână de motor

Pe DN7C complet, ceața depinde de distanța față de cameră. În modul uscat începe la 180 m, în modul ud la 70 m. Alegerea reperului Bascov închide meniul și aliniază camera direct la noua poziție. [Setările de ceață Godot](https://docs.godotengine.org/en/4.5/classes/class_environment.html#class-environment-property-fog-mode)

Frâna de motor folosește cuplul rezistent estimat la arbore, înmulțit cu raportul treptei și al grupului final. Modelul ține cont de turația impusă de roțile motoare, de cât de mult este ridicată accelerația și de cuplarea transmisiei. Cuplul scade lângă ralanti și pe durata schimbării treptei. Profilurile sunt calibrări de simulare. La 50,4 km/h în treapta a doua, pe asfalt plan, Fiat 500 a pierdut 1,07 m/s în prima secundă după ridicarea accelerației. Cu frâna de motor dezactivată, aceeași probă a pierdut 0,21 m/s din rezistența la rulare și aer.

## Materiale fotografice și scanări 3D de teren

`collect_terrain_references.py --dn7c-shards` indexează scenele Sentinel-2 L2A pe zone și perioade. `index_terrain_references.py build/DN7C/terrain-references` combină cataloagele SQLite după identificatorul scenei, intersectează amprentele STAC cu axul și publică `route-index.sqlite` și `route-coverage.csv`. Pentru o porțiune, adaugă `--km 118.45 --limit 4` la comanda de indexare ca să interoghezi eșantionul cel mai apropiat. Rezultatul include data, acoperirea noroasă pentru întreaga scenă și fișierul GeoTIFF sursă. Imaginile sunt referințe pentru distribuția la scară mare a rocii, vegetației și apei. Ele nu măsoară rugozitatea sau normalele de suprafață. [Element 84 Earth Search](https://github.com/Element84/earth-search)

Biblioteca `assets/world/terrain-scans/` păstrează culoarea, normalele OpenGL și harta ARM. Canalul roșu ARM este ocluzia, iar canalul verde este rugozitatea. Importul generează mipmapuri. Sursele sunt CC0 și fișierele descărcate au fost verificate cu MD5-urile publicate de furnizor. [Licența Poly Haven](https://polyhaven.com/license)

| Resursă | Rezoluție și scară | Utilizare |
| --- | --- | --- |
| [Rock Face](https://polyhaven.com/a/rock_face) | Scanare de 2,4 m și hartă de înălțime 2K | Proiecție triplanară pe stâncă și pante expuse |
| [Forest Ground 04](https://polyhaven.com/a/forest_ground_04) | 2K, 3,2 m | Sol și amestec cu paleta de vegetație |
| [Leaf Scattered Gravel](https://polyhaven.com/a/leaf_scattered_gravel) | 2K, 1,8 m | Acostament, cu variația rugozității pe ud |
| [Boulder 01](https://polyhaven.com/a/boulder_01) | Scan 3D CC0 cu texturi 1K, redus la 7.934 triunghiuri | Aflorimente de decor în zonele în pantă din apropierea mașinii |

`terrain_scan_library.gd` leagă materialele de shader, iar `preview_terrain.gdshader` folosește detaliul aproape de cameră și îl estompează între 48 și 170 m. Depărtarea folosește materialul mai ușor. Pantele expuse folosesc proiecții pe mai multe axe și un al doilea eșantion rotit, pentru a reduce întinderea și repetiția scanării. `scan_outcrops.gd` instanțiază bolovanul și îl îngroapă parțial în versant. Pozițiile sunt estimate pentru decor. Contactul fizic rămâne pe geometria sectorului. Modelul runtime poate fi regenerat cu Blender, din rădăcina proiectului, cu `blender --background --factory-startup --python-exit-code 1 --python native/transfagarasan/prepare_boulder.py`. Iluminarea avansată activează ocluzia ambientală, lumina indirectă în spațiul ecranului și umbre cu rază mai mare. Profilul pornește automat pe Vulkan Forward+. [Efectele de randare Forward+](https://docs.godotengine.org/en/4.5/tutorials/3d/environment_and_post_processing.html)

## Sesiunea de condus și ceasul

### Explorarea pe jos

**F** permite coborârea când mașina are sprijin și este aproape oprită. Dacă rulează, comanda rămâne în așteptare 15 secunde. La viteze de parcare, mașina frânează pentru oprire, iar la viteze mai mari șoferul frânează normal. O a doua apăsare anulează cererea. `balea_on_foot.gd` verifică mai multe puncte lângă portieră, inclusiv pe teren denivelat, și încearcă partea opusă când prima este blocată. Portiera se poate deschide parțial dacă rămâne loc suficient de trecere. Pentru urcare, **F** caută portiera de pe partea jucătorului și cere o cale liberă până la ea. Mesajele contextuale sunt ascunse în timpul jocului.

Fiat 500, BMW X6, Mini Cooper și Iveco Daily au două portiere cu pivoți separați. Panourile și geamurile aferente se mișcă împreună. Portiera se deschide progresiv, apoi pornește animația de trecere a personajului. Verificarea obstacolelor eșantionează cursa portierei pe geometria Jolt. Pivoții și punctele de așezare folosesc dimensiunile pieselor CAD. [Detaliile pieselor CAD](../vehicles/vehicle4em/README.md)

`CharacterBody3D` folosește coliziunile Jolt ale coridorului. Poziția personajului devine centrul încărcării coliziunilor și punctul pentru minimapă și atlas. Camera la persoana a treia verifică obstacolele dintre personaj și cameră. **R** revine la locul coborârii, lângă mașină. Alegerea unui reper din meniu revine la volan și mută mașina la reperul ales.

**Esc → Personaj** editează proporțiile, îmbrăcămintea și culoarea părului pe modelul uman rigged, de 1,80 m implicit. Sesiunea păstrează poziția mașinii, iar profilul personajului se salvează separat. [Profilul de aspect](../../character/APPEARANCE.md)

### Zona Bâlea Cascadă

Zona acoperă versanții din jurul stației inferioare a telecabinei, al cascadei și al serpentinelor spre limita pădurii. Limitarea este la **45,619–45,647° N** și **24,592–24,627° E**. În joc, Reperul **Bâlea Cascadă** de pe hartă este de la km 128,76 pe axul simulării. [Stația Bâlea Cascadă în OpenStreetMap](https://www.openstreetmap.org/node/1094990179)

Între km 125,5 și 132,3, importatorul densifică sectoarele eligibile de drum deschis prin interpolare cubică în plan și interpolare monotonă a cotelor. Punctele intermediare sunt la cel mult 0,76 m în intervalele subdivizate. Podurile și tunelurile își păstrează geometria din sursă. Terenul folosește un pas de cel mult 15 m în dalele de pe traseu și în cele imediat vecine. Marginile comune sunt racordate, iar acostamentul se prelungește puțin sub muchia asfaltului unde este nevoie să acopere rostul. Harta și salvările folosesc în continuare kilometrajul din CSV.

Gropile din acest sector au cavități mai puțin adânci, un contur mai regulat și buze mai joase. Geometria fizică și masca de material folosesc aceiași parametri. Normalele de la capetele peticelor se preiau de pe banda de asfalt, iar apa se actualizează și când plouă peste mașina oprită.

Amplasarea pornește din masca ESA WorldCover 2021 de 10 m pentru acoperirea arborilor. Scriptul exclude celulele fără pădure și retrage arborii la 9 m de axul DN7C. Elimină și punctele fără sol în mesh-ul coridorului. Pachetul regenerat are 53.422 de amplasamente estimate. Densitatea este estimată din acoperirea celulelor vecine. Identitatea individuală, vârsta, înălțimea și lățimea coroanei sunt estimate din etajul altitudinal și din paleta de habitate locale. Importatorul acceptă și rasters Copernicus pentru densitatea coroanei și tipul de frunză, dacă devin disponibile. [ESA WorldCover, date și atribuire](https://esa-worldcover.org/en/data-access) · [Planul de management al Munților Făgăraș](https://mmediu.ro/app/webroot/uploads/files/2016-03-23_Planul_Management_Muntii_Fagaras_Piemontul_Fagaras.pdf#page=103)

Molidul de Norvegia își păstrează acele, cu vârfuri mai deschise primăvara și zăpadă pe suprafețele orientate în sus. Fagul trece către arămiu, mesteacănul către galben, iar plopul tremurător către auriu. Frunzele dispar progresiv, lăsând ramurile și trunchiul. Momentul diferă puțin între arbori. Randarea grupează exemplarele pe dale de 96 m și trece de la modelele texturate la siluete simplificate odată cu distanța. [Molid](https://tevy.dev/models/norway-spruce) · [Fag](https://tevy.dev/models/european-beech) · [Mesteacăn](https://tevy.dev/models/silver-birch) · [Plop tremurător](https://tevy.dev/models/aspen)

`bake_balea_forest.py` produce `assets/world/vegetation/balea-forest/placement.json` din GeoTIFF și din pachetul DN7C. Înălțimea mediană în pachet este de aproximativ 27,5 m la molid și 31,8 m la fag. Exemplarele mature depășesc 40 m în zonele favorabile, iar înălțimile scad spre limita pădurii. Aceste înălțimi sunt estimări bazate pe specie și altitudine. [Atlasul european al speciilor forestiere, molid](https://forest.jrc.ec.europa.eu/media/atlas/Picea_abies.pdf) · [Atlasul european al speciilor forestiere, fag](https://forest.jrc.ec.europa.eu/media/atlas/Fagus_sylvatica.pdf)

`convert_forest_models.cjs` convertește modelele CC0 tevy v1 din geometrii meshopt și texturi KTX2 în GLB. `bake_forest_impostors.py` generează opt unghiuri de 384 × 384 px din modelul detaliat, cu atlase separate pentru culoare, normale și ocluzia estimată din adâncimea coroanei. Proiecțiile sunt fixate în lume, pe patru planuri cu câte două fețe. La schimbarea unghiului se estompează contribuția planurilor adiacente. GPU-ul alege mipul după mărimea pe ecran. În depărtare, fiecare arbore converge către un singur plan, cu prag variat între arbori. Conține date ESA WorldCover 2021, modificate pentru simulare.

Modelul detaliat se suprapune progresiv peste modelul simplificat, per arbore, în jurul intervalului 48–122 m în modul Nativ. Varianta simplificată rămâne încărcată când sosește cea detaliată. Între aproximativ 207 și 368 m intră silueta din atlas. Profilul grafic scalează distanțele. Vântul deformează frunzișul modelelor 3D de foioase, cu amplitudinea crescând spre coroană. Trunchiul și silueta îndepărtată rămân fixe. `bake_dn7c_forest_horizon.py` calculează orizontul reliefului la 72 m și în 16 direcții. Aceeași mască de soare, ancorată în rădăcina arborelui, se aplică la toate nivelurile de detaliu. Umbrele dinamice adaugă detaliile de aproape. [Coordonate și instanțe în shaderul Godot](https://docs.godotengine.org/en/4.5/tutorials/shaders/shader_reference/spatial_shader.html)

Toamna, shaderul comun colorează fagul din auriu spre arămiu și brun, mesteacănul spre galben-auriu, iar plopul tremurător spre galben cu variații ocru. Altitudinea și poziția în pădure decalază tranziția. Atlasele foioaselor conțin o mască filtrată pentru frunziș, iar scoarța își păstrează culoarea. Silueta cu frunze se amestecă progresiv cu ramurile goale. La distanță, selecția unghiului depinde de exemplar pentru a evita granulația la mișcarea camerei. [Fagul european](https://www.forestryengland.uk/tree-species/beech) · [Mesteacănul](https://www.woodlandtrust.org.uk/trees-woods-and-wildlife/british-trees/silver-birch/) · [Plopul tremurător](https://www.woodlandtrust.org.uk/trees-woods-and-wildlife/british-trees/aspen/)

**R** proiectează poziția pe carosabilul apropiat și ține cont de sensul mașinii. Ultima poziție stabilă pe asfalt este și ea disponibilă pentru recuperare, inclusiv de pe o bretea. Reperul de pornire rămâne punctul de rezervă când mașina ajunge dincolo de raza de căutare și încă nu are o poziție stabilă înregistrată.

Vegetația din apropiere este repartizată determinist pe secțiuni de 108 m și desenată prin instanțiere. Cotele și panta terenului influențează repartizarea coniferelor, a tufelor și a ierbii. Testele de intersecție exclud carosabilul și secțiunile de tunel. Modelele procedurale se repetă cu variații de mărime, orientare și culoare.

`drive_session.gd` validează salvarea DN7C și reutilizează scrierea pe două sloturi din `journey_state.gd`. Păstrează sectorul, punctul pentru **R**, poziția și direcția locală, vehiculul, starea asfaltului și ora. La reluare, Jolt confirmă existența unei suprafețe sub mașină. Dacă punctul a devenit indisponibil, mașina pleacă de la reperul salvat. Versiunea curentă reia sesiunea cu mașina oprită. Pentru o probă independentă, rulează `& $godot --path . -- --fresh` din rădăcina OpenGlobe.

Calendarul gregorian al scenei Bâlea pornește la 1 iulie 2026, ora 15. O zi simulată durează 45 de minute de joc activ. Meniul de pauză arată data și ora standard a României (EET, UTC+2 pe tot parcursul anului). **T** avansează cu 15 minute, inclusiv peste miezul nopții. **Shift + T** trece la următorul răsărit, amiază solară, apus sau noapte. Munții pot ascunde discul și după răsăritul calculat pentru orizontul liber.

`sector_calendar.gd` calculează poziția soarelui din timp, latitudinea și longitudinea de pe traseu, cu orientarea grilei UTM. Declinația, ecuația timpului și distanța Pământ–Soare variază de-a lungul orbitei. Anotimpul astronomic se schimbă când longitudinea ecliptică a soarelui traversează un multiplu de 90°. Din **Esc**, butonul de sub anotimp sare la următorul echinocțiu sau solstițiu. [Modelul solar USNO](https://aa.usno.navy.mil/faq/sun_approx)

`weather_sky.gd` creează materialul comun, iar `weather_sky.gdshader` desenează discul solar, haloul orizontului, stelele și Luna. Norii sunt procedurali, cu un strat jos de cumulus și unul înalt de cirrus. Deplasarea, iluminarea marginilor și culoarea lor urmăresc vântul simulat și soarele. Modurile ude măresc acoperirea și viteza de deplasare și atenuează lumina directă. Harta de radianță pentru reflexii se actualizează incremental. [Shaderele de cer din Godot](https://docs.godotengine.org/en/4.5/tutorials/shaders/shader_reference/sky_shader.html)

## Viteză maximă

Profilurile CAD folosesc valori de referință de 160 km/h pentru Fiat 500 1.2, 230 pentru BMW X6 xDrive30d, 203 pentru MINI Cooper 1.6 și 146 pentru Iveco Daily 35S15 H2. Cuplul propulsor scade gradual la limita configurată. Viteza efectivă depinde de treaptă, rezistența la înaintare, aderență și pantă.

La viteză, direcția adaugă un unghi limitat pentru alunecarea laterală necesară pneurilor. Corecția folosește sarcina și rigiditatea laterală a celor două punți. Controlul stabilității păstrează ca referință curbura cerută de șofer. Când accelerezi în viraj, cuplul disponibil la roțile față ține cont de forța laterală pe care pneurile o transmit deja.

Cu tastatura, comanda inițială este de 32% și ajunge la cursa completă în 0,23 s. La viteză mare, primele grade de direcție intră mai progresiv. Când o roată patinează puternic, frecarea urmează treptat direcția alunecării la contact. La contravirare, controlul stabilității reduce corecția cât mașina rămâne într-un interval recuperabil și revine progresiv la corecție completă dacă derapajul crește. Comportamentul depinde de puntea motoare, sarcină și suprafață.

## Vreme și anotimpuri

`sector_weather.gd` simulează un front regional în funcție de poziția pe traseu și timp. Din aceeași stare vin norii, rafalele, vizibilitatea și precipitațiile. Temperatura depinde de anotimp, altitudine, ora solară și nebulozitate. Combinația de ploaie și ninsoare trece gradual prin zona de temperatură marginală. Parametrii sunt calibrări de simulare. Temperatura locală aproximează profilul vertical al aerului. [NOAA, temperatura și tipurile de precipitații](https://www.weather.gov/ama/WinterPrecipTypes)

Anul avansează continuu cu ceasul jocului. **Y** accelerează tranziția către următorul anotimp. Schimbarea datei păstrează ora din zi. Poziția soarelui și profilul climatic urmăresc aceeași dată, iar zăpada depusă, umezeala și poleiul răspund treptat. Iarba și arbuștii își schimbă nuanța prin materialul comun, fără să fie regenerați la apăsare. Zăpada coboară și se retrage după temperaturile sezoniere, cu inerție. [NASA, înclinația axei și anotimpurile](https://science.nasa.gov/earth/facts/) · [Textură Snow Field Aerial](https://polyhaven.com/a/snow_field_aerial) · [Textură Asphalt Snow](https://polyhaven.com/a/asphalt_snow)

Din **Esc → Vreme și oră → Anotimp** poți alege direct primăvara, vara, toamna sau iarna. Opțiunea **Vreme → Precipitații** continuă să decidă între ploaie și ninsoare în funcție de temperatură. Ninsoarea depune un strat care coboară sub limita sezonieră a zăpezii, persistă când cerul se înseninează și se topește treptat la încălzire. Același strat actualizează terenul, asfaltul expus, vegetația, structurile expuse și aderența anvelopelor. Masca de adăpost protejează carosabilul din tuneluri. Salvarea sesiunii include depunerea și altitudinea la care se întinde.

Simularea atmosferei și a suprafețelor avansează în pași de 0,1 secunde active. Norii atenuează lumina directă și încălzirea, iar umiditatea influențează ceața și uscarea asfaltului. Stelele se rotesc cu timpul sideral. Poziția aproximativă a Lunii și orientarea ei față de Soare determină faza vizibilă și contribuția la lumina nopții. Salvarea păstrează calendarul, tranziția de anotimp în curs, deplasarea norilor și faza animației precipitațiilor. Salvările anterioare folosesc anul climatic, anotimpul și ora înregistrate pentru a reconstrui data.

Schimbarea manuală a anotimpului recalculează temperatura, tipul precipitațiilor și poleiul cât timp meniul este deschis. Particulele și materialele folosesc aceeași stare a vremii.

Temperatura și limita sezonieră a zăpezii au câte 12 valori, cu interpolare continuă. Anul climatic începe în aprilie și se păstrează în salvare. O variație deterministă a temperaturii și a fronturilor modifică pragul de ninsoare de la un an simulat la altul. Valorile sunt calibrări de joc. În profilul Nativ, cu ceața și precipitațiile activate, un volum iluminat completează fulgii de aproape. Densitatea depinde de înălțimea față de pragul atmosferic de ninsoare și de intensitatea precipitațiilor. Volumul și fulgii folosesc aceeași deplasare dată de vânt. [Volume de ceață în Godot](https://docs.godotengine.org/en/4.5/classes/class_fogvolume.html)

Primăvara, iarba are nuanțe mai vii și apar flori în poieni și pe marginea drumului. Vara, pajiștile expuse se usucă pe porțiuni, în funcție de umezeală. Toamna, stratul de frunze se formează progresiv și are instanțe 3D de-a lungul traseului, inclusiv în afara zonei Bâlea Cascadă. Iarna, vegetația joasă se reduce vizual și este acoperită de zăpadă în funcție de altitudine.

La Bâlea Cascadă, primăvara apar flori în grupuri pe marginea drumului. Vara, terenul se usucă și capătă tonuri mai calde. La temperatură ridicată și pe vreme uscată, mirajul de căldură distorsionează discret orizontul în Forward+, în funcție de adâncimea scenei. Toamna, în etajul foioaselor apar treptat tonuri arămii și grupuri de frunze căzute. Iarna, culorile se domolesc și zăpada acoperă vegetația joasă în funcție de altitudine. Grupurile de flori și frunze folosesc instanțiere și se estompează la tranziții. [Reconstrucția adâncimii în Godot](https://docs.godotengine.org/en/4.5/tutorials/shaders/advanced_postprocessing.html)

Cerul implementează cele zece genuri din atlasul WMO. Motorul meteo le amestecă în funcție de front, nebulozitate, ceață și potențialul convectiv, cu deriva independentă a straturilor. Proiecția ține cont de altitudinea observatorului. Densitatea și transparența sunt aproximări în shader, iar reflexiile folosesc mai puține eșantioane. [WMO, cele zece genuri](https://cloudatlas.wmo.int/en/principles-of-cloud-classification-genera.html) · [WMO, nivelurile norilor](https://cloudatlas.wmo.int/en/some-useful-concepts-levels.html)

Fronturile aduc perioade senine și acoperire densă. Două variații locale de densitate extind și subțiază norii existenți pe măsură ce vântul îi deplasează.

La răsărit și apus, culoarea norilor depinde de lumina transmisă dinspre soare, de grosimea locală și de cât de liber este orizontul. Straturile înalte pot rămâne iluminate după apus, iar lumina directă încălzește versanții când soarele este jos. [Culorile norilor, NOAA](https://www.noaa.gov/jetstream/clouds/color-of-clouds)

| Nivel | Genuri și aspect |
|---|---|
| Înalt | Cirrus fibros, Cirrocumulus în granule mici, Cirrostratus translucid cu halou solar |
| Mijlociu | Altocumulus în petice, Altostratus cu lumină difuză, Nimbostratus compact în timpul precipitațiilor |
| Jos | Stratocumulus în benzi fragmentate, Stratus cu aspect de pâclă, Cumulus cu mase distincte |
| Dezvoltare verticală | Cumulonimbus cu bază întunecată și nicovală la altitudine |

Ploaia umezește solul treptat. Apa rămâne după ce precipitațiile se opresc, topirea poate uda carosabilul, iar bruma se poate forma pe asfaltul umed și rece. Zăpada, pelicula de apă și bruma influențează aderența. În tunel, efectele exterioare se estompează la portaluri, cu o umiditate reziduală în interior. Vegetația, condițiile rutiere și randarea folosesc același model regional. Asfaltul uzat este materialul implicit în condus. Meniul **Esc → Vreme și oră** oferă modurile **Automată**, **Senin** și **Precipitații**. Schimbarea modului se aplică treptat după reluare, iar temperatura continuă să decidă dacă plouă sau ninge. Salvarea păstrează modul, frontul, umezeala, bruma și tranziția în curs.

## Iluminare și repere

Farurile folosesc două fascicule orientate către drum și acostamente. În Forward+ au o proiecție asimetrică, cu o limită superioară a luminii mai ridicată spre marginea dreaptă, și proiectează umbre pe teren și vegetație. Raza spoturilor este configurată la 126 m, cu intensitatea în scădere la distanță. [Faruri și proiectoare în Godot](https://docs.godotengine.org/en/4.5/classes/class_spotlight3d.html)

Umbrele urmăresc rotația continuă a soarelui la fiecare cadru. Radianța cerului păstrează actualizarea pe minut simulat, ca să limiteze refacerea cubemapului. Rezoluția de ieșire este 2560×1440. Profilurile din **Esc → Grafică** reduc costul scenei 3D fără să schimbe rezoluția interfeței. [Scalarea rezoluției în Godot](https://docs.godotengine.org/en/4.5/tutorials/3d/resolution_scaling.html)

- **Echilibrat** este implicit. Folosește 2048×1152 intern cu FSR și SMAA. Umbrele solare folosesc două cascade îmbinate, atlas de 4096 și filtrare PCF. SDFGI rămâne activ la jumătate de rezoluție cu două cascade, celule apropiate de 0,90 m și actualizarea luminii dinamice pe opt cadre. SSIL folosește două treceri de filtrare. SSR are 20 de pași pe uscat și 32 pe ud.
- **Performanță** folosește 1792×1008 intern cu FSR, SMAA, două cascade de umbră pe 105 m și eșantionare redusă pentru nori. SDFGI păstrează o cascadă la jumătate de rezoluție, iar SSIL și ocluzia ambientală au un buget mai mic. SSR folosește maximum 20 de pași și pornește pe ud, cu două praguri pentru comutare.
- **Nativ** folosește 2560×1440 intern, MSAA 2×, SDFGI, SSIL, SSR și umbre în patru cascade cu penumbră PCSS. Filtrarea asfaltului și a terenului atinge 16×.

Lumina ambientală combină culoarea zilei cu radianta cerului în funcție de oră și nebulozitate. Terenul păstrează scanările de sol și rocă, cu estompare continuă înainte de a omite citirile texturilor al căror strat are pondere zero. Actualizarea urmelor anvelopelor și a particulelor rămâne pe ceasul vizual, cu interpolarea MultiMesh dezactivată pentru aceste loturi. [Filtrarea umbrelor](https://docs.godotengine.org/en/4.5/classes/class_light3d.html#class-light3d-property-light-angular-distance) · [Contribuția cerului la lumina ambientală](https://docs.godotengine.org/en/4.5/classes/class_environment.html#class-environment-property-ambient-light-sky-contribution)
- Modurile Echilibrat și Performanță trec mai devreme la siluetele texturate ale arborilor și reduc distanța la care materialul terenului aplică scanările de detaliu. Schimbarea reprezentării rămâne graduală.
- Marcajele și relieful de fundal primesc iluminare indirectă. Geometria acestor straturi este exclusă de la actualizarea probelor SDFGI. [Costul și reglajele SDFGI în Godot](https://docs.godotengine.org/en/4.5/tutorials/3d/global_illumination/using_sdfgi.html)
- Lansatorul scrie periodic în `build/OpenGlobe.log` kilometrul, timpul CPU al rendererului, timpul GPU, timpul de cadru măsurat cu ceas monoton și percentila 95. Include apelurile de desen, primitivele și starea SSR. Pentru a opri măsurarea din lansator setează `OPENGLOBE_RENDER_METRICS=0`. Pornirea directă a proiectului acceptă `--render-metrics`. [Măsurarea timpului de randare în Godot](https://docs.godotengine.org/en/4.5/classes/class_renderingserver.html#class-renderingserver-method-viewport-set-measure-render-time)
- Contorul FPS apare în dreapta sus în timpul condusului. Afișează valoarea raportată de motor, actualizată la 250 ms, și se ascunde la pauză și în atlas.
- Umbra mașinii combină proiecția soarelui cu umbra difuză de sub caroserie și umbrele anvelopelor. Umbrele de contact folosesc punctele Jolt și se aliniază la pantă. La întuneric sunt atenuate, iar când mașina pierde sprijinul dispar. Proba fără fereastră a verificat alinierea la pantă, prezența în regimul de noapte și dispariția în aer. [Limitările SDFGI pentru obiectele mobile](https://docs.godotengine.org/en/4.5/tutorials/3d/global_illumination/using_sdfgi.html)
- În afara zonei Bâlea Cascadă, arborii de margine rămân adaptați din Fir Tree 01 și repartizați după cotă și pantă. Pinul mic și ferigile sunt resurse separate pentru vegetația joasă. [Fir Tree 01](https://polyhaven.com/a/fir_tree_01) · [Pine Sapling Small](https://polyhaven.com/a/pine_sapling_small) · [Fern 02](https://polyhaven.com/a/fern_02)
- La Vidraru, coronamentul rămâne la 834 m pe km 61,317–61,575. Corpul barajului folosește un arc de referință de 307 m cu extremități încastrate, 22 de ploturi, 166,6 m înălțime, 6 m grosime sus și 25 m la bază. Trotuarele și consolele formează un tablier de 10 m. Profilul corpului este reconstruit parametric din dimensiunile disponibile. [Datele Hidroelectrica](https://cdn.hidroelectrica.ro/cdn/documente_pdf/Plan_de_Reorganizare_Hidroelectrica.pdf#page=16) · [Secțiune tehnică și dimensiunile tablierului](https://www.rric.ro/reviste/articole/vol17nr2art15.pdf#page=5)
- La capătul estic, `vidraru_abutment.gd` adaugă stânca Pleașa cu coliziune, releul roșu-alb, stâlpul secundar, turnul scărilor cu pasarelă și silueta Monumentului Energia. Pozițiile releului, turnului și monumentului provin din OpenStreetMap. Forma stâncii, înălțimea releului și amplasarea stâlpului secundar sunt estimări după fotografie și relief. Materialul de pe versant face trecerea între teren și stânca adăugată. [Panorama Vidraru, Antoine Fleury-Gobert](https://commons.wikimedia.org/wiki/File:Barrage_Vidraru-Top.jpg) · [Releul OSM](https://www.openstreetmap.org/node/5996543033) · [Turnul de observație OSM](https://www.openstreetmap.org/way/1426690879) · [Monumentul OSM](https://www.openstreetmap.org/node/2883324727)
- Lacul folosește cota de retenție normală de 830 m, cu 4 m sub coronament. Marginea din dreptul barajului se construiește din secțiunile aceluiași corp de beton la cota apei, cu o suprapunere de circa 22 cm în beton către amonte. După coronament, profilul GLO-30 al drumului cobora până la aproximativ 826,3 m unde pixeli din lac intrau în reconstrucția malului. Racordul de lângă lac are acum o cotă minimă reconstruită de 831,2 m. Cota este o aproximație de proiect, în așteptarea unui profil topografic al șoselei. Masca apei decupează explicit exteriorul conturului lacului și zonele de carosabil aflate sub cota de retenție. Auditul pe 50.113 puncte ale axului a găsit zero puncte atât sub cotă, cât și în masca vizibilă a apei. [Datele tehnice AGIR](https://www.agir.ro/univers-ingineresc/numar-2-2017/50-de-ani-de-la-inaugurarea-amenajarii-hidroenergetice-vidraru---arges_5497.html) · [Conturul OSM](https://www.openstreetmap.org/way/86100335)
- La intrările în galerii, lisa W de oțel zincat urcă la 0,77 m. Pe viaducte, profilul de referință este de 0,94 m și are stâlpi la circa 2 m, pe o bordură de beton. La baraj este modelat un parapet de beton de 0,96 m, ca estimare din fotografii și din lățimea tablierului. [Catalogul Proinvest](https://infrastructura.proinvestgroup.ro/documente/catalog%20parapet.pdf#page=17) · [Caiet de sarcini din România](https://www.primariasm.ro/storage/achizitii-anunturi-achizitii-publice/consultarea-pietei/31mai2022/caiet-de-sarcini.pdf#page=12) · [Fotografie de la coronament](https://commons.wikimedia.org/wiki/File:Barajul_Vidraru_-_from_left.jpg)
- Fiecare tronson de parapet grupează lisa și stâlpii într-un singur mesh. Streamingul coliziunilor reține în RAM până la 160 de forme statice. Pentru inelul următor pregătește cel mult o formă la 48 ms în mers, înainte să fie necesară activarea. La saltul pe hartă, contactele din jurul destinației sunt disponibile imediat.
- Vegetația de margine construiește maximum o secțiune pe cadru. Folosește o singură interogare Jolt per amplasament și exclude terenul sub apă folosind același contur ca rendererul. Shaderul asfaltului sare peste detaliile unui petic când celula lui este goală. Valurile lacului respectă limita de detaliu a pixelului. Câștigul pe RX 6750 XT rămâne de măsurat în mers.
- Pădurea Bâlea randează siluete texturate din modelele 3D până la aproximativ 4,2 km. Mai aproape, Godot alege nivelurile geometrice ale aceluiași model 3D importat în funcție de mărimea pe ecran. Arborii trec individual de la siluetă la modelul 3D într-un interval de aproximativ 160 m între cele două reprezentări, centrat la circa 290 m. Geometria se preîncarcă în fundal. Instanțele sunt grupate pe dale și procesate cu un buget pe cadru. [Niveluri de detaliu Godot](https://docs.godotengine.org/en/4.5/tutorials/3d/visibility_ranges.html) · [Generarea nivelurilor geometrice](https://docs.godotengine.org/en/4.5/engine_details/architecture/internal_rendering_architecture.html#automatic-mesh-lod)
- Atlasele sunt randate la 2× înainte de reducerea la dimensiunea finală. Shaderul calculează mipmapul din coordonatele fiecărui arbore pentru a păstra conturul când amestecă unghiurile. Geometria 3D care a ieșit complet din tranziție rămâne pregătită în dală și este omisă din desenare.

Într-o verificare Windows pe RX 6750 XT, BMW X6 a fost salvat la Curtea de Argeș, noaptea, pe asfalt ud. Reconstrucția scenei a readus mașina pe patru roți la mai puțin de 1 cm de poziția salvată și a păstrat ora și starea asfaltului. Proba a verificat și scrierea la notificarea de închidere a ferestrei. [Notificările de închidere în Godot](https://docs.godotengine.org/en/4.5/tutorials/inputs/handling_quit_requests.html)

## Verificarea traseului complet

`check_vidraru_abutment.gd` capturează aceeași vedere din vest cu și fără reperele noi, pornind de la coordonatele din captura de la km 61,32. Verifică dacă releul intră în cadru și dacă stânca sau structurile ating cele trei linii de probă ale carosabilului. Capturile se găsesc în `build/DN7C/vidraru-abutment-audit`.

- La Bâlea, pe RX 6750 XT, contorul pass-ului vizibil a raportat 1.086.693 cu sectoare și 2.869.192 cu mesh-urile integrale, în același cadru. Cele 19 raycasturi peste o graniță între celule au găsit carosabil continuu. Cele patru mașini CAD au rămas sub 0,011 m/s cu Auto Hold pe o pantă de 2,9%. În proba de contact pe DN7C, la 24 m/s, o adâncime locală de 79 mm a redus limita de forță a anvelopei de la 2.881 la 2.251 N față de asfaltul ud.
- Verificarea mesh-ului a probat peste 535.000 de poziții, inclusiv între eșantioanele importate, pe lățimea carosabilului și în dreptul tunelurilor. În punctele verificate pe carosabilul expus, terenul era cu cel puțin 0,12 m mai jos. În tuneluri, probele au găsit spațiu liber pentru carosabil și gabarit.
- În Godot 4.5.1 cu Jolt, toate cele șapte repere au plasat mașina cu patru roți pe asfalt. Verificarea a deschis atlasul cu **M**, l-a închis cu **Esc**, a probat pauza și a parcurs 47 m în tunelul Bâlea. Lansarea Windows a confirmat Vulkan Forward+ pe Radeon RX 6750 XT.

## Studiul nordic Bâlea

[Studiul de carosabil Bâlea](ROAD-STUDY.md) documentează scena Blender, exporturile OpenUSD și Vulkan și coliziunea comună verificată separat în Jolt și Chrono.

Studiul rămâne disponibil dezvoltatorului prin `--pothole`, în aceeași scenă Godot. În acea probă, **P** inspectează groapa modelată.

Traseul importat începe la 45.618761° N, 24.6127744° E și se termină la portalul nordic al tunelului Bâlea, la 45.6024757° N, 24.6140093° E. Axul OSM are 6.519 m. După netezire și reeșantionare, axul de simulare are **6.509,69 m**, cu **3.256** de eșantioane. Altitudinea estimată urcă de la **1.627 m** la **2.045 m**.

## Date și unități

- `dn7c.csv` are stația în metri, latitudine și longitudine WGS84, coordonate locale est/nord, altitudine construită, altitudine DSM brută și marcaj de pod. `sector.json` reține originea în UTM 35N, nodurile de capăt și identificatorii căilor OSM. [OpenStreetMap, © OpenStreetMap contributors, ODbL](https://www.openstreetmap.org/copyright)
- `road.obj` oferă drumul 3D cu UV în metri. Lățimea de 7 m, panta maximă de proiectare de 11,5% și bombamentul de 7,5 cm sunt parametri de prototip. Pilonii și marcajele exacte ale podurilor nu provin din această sursă.
- `terrain.obj` conține terenul extras din Copernicus GLO-30, reeșantionat pe o grilă de 10 m pentru mesh. Datele sursă au aproximativ 30 m și descriu suprafața, inclusiv vegetația. Altitudinea carosabilului este dedusă și netezită. Diferența RMS față de DSM este 1,13 m și măsoară adaptarea profilului, nu precizia față de teren. [Copernicus DEM](https://dataspace.copernicus.eu/explore-data/data-collections/copernicus-contributing-missions/collections-description/COP-DEM)

> produced using Copernicus WorldDEM-30 © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; all rights reserved

## Materiale reutilizabile

Fiecare manifest din `materials/` indică sursa, licența, latura în metri și cele patru hărți PBR. Albedo se încarcă în sRGB. Normala, rugozitatea și înălțimea se încarcă liniar. Raportul UV în metri păstrează pietricelele la aceeași scară pe orice drum.

| Material | Captură | Scară | Rol |
| --- | --- | ---: | --- |
| Asphalt 033 | Scanare fotogrammetrică de suprafață, 2K, CC0 | 2,5 m | Material principal cu granulație fină |
| Worn Asphalt | Material PBR fotografic, 2K, CC0 | 2,0 m | Variante uzate și zone reparate |

Seturile sunt din capturi independente de DN7C. Hărțile de relief descriu microrelieful de aspect. Înălțimea reală a gropilor și frecarea anvelopei cer date separate. [ambientCG Asphalt 033](https://ambientcg.com/view?id=Asphalt033) · [Poly Haven Worn Asphalt](https://polyhaven.com/a/worn_asphalt)

`asphalt.hlsl` folosește GGX/Fresnel, microrelief apropiat din scanare, zone mate și lustruite, apropierea filmului de apă de rugozitatea unei bălți și perturbație de ploaie. `tileMetres` și `reliefMetres` vin din manifest. Ultimul este un parametru artistic, în metri. DXC compilează shaderul de fragment în SPIR-V pentru Vulkan 1.2. Proba nativă `sector_vk.exe` a rulat shaderul și a salvat cadre uscat și ud. Legarea la simularea hidrologică rămâne de făcut.

### Umbre hardware în proba Vulkan

Proba nativă acceptă `--rt-shadows`. Verifică extensiile Vulkan și construiește structuri de accelerare din teren și drum. Până la 85 m de cameră, poate evalua trei puncte de pe discul solar pentru penumbră. Ultimele două contribuții se estompează între 55 și 85 m. Dincolo de acest interval se folosește o singură rază, iar umbra se estompează complet la 230 m de cameră. Rezultatul modulează lumina directă.

`--rt-reflections` include umbrele și permite câte o rază de reflexie pentru zonele lucioase ale asfaltului ud, până la 82 m de cameră. La impact, shaderul estimează lumina reflectată folosind textura de la impact, lumina ambientală și ceața. Cerul contribuie la reflexii când raza nu intersectează geometria sau se depășește bugetul de distanță. Scena RT include terenul și asfaltul. Lansatorul de condus folosește în continuare Godot 4.5.1 cu SDFGI, SSIL și SSR. Modurile RT au fost compilate. Calitatea imaginii și timpii GPU ai modificărilor curente rămân de măsurat. [Ray tracing în Vulkan](https://docs.vulkan.org/guide/latest/extensions/ray_tracing.html)

`--rt-gi` adaugă un ricoșeu difuz aproximat prin două raze pe pixel pentru asfalt și teren, cu estompare între 45 și 100 m de cameră. Razele secundare verifică vizibilitatea soarelui la impact. Geometria probei RT cuprinde terenul și asfaltul. În executabilul Windows nativ, variabila `OPENGLOBE_HARDWARE_LIGHTING=1` activează umbrele, reflexiile și ricoșeul difuz. Lansatorul DN7C din Godot folosește iluminarea și reflexiile rendererului său.

Profilul nativ din setările Godot activează ceață volumetrică în aer liber, cu densitate controlată de vreme. Norii denși folosesc o integrare în cinci eșantioane prin strat la detaliu ridicat. Sub Vidraru, materialul terenului aplică un model de caustice în limita măștii de apă și a adâncimii. Vizibilitatea sub apă scade în condiții de furtună. `ocean_surface.gd` oferă unei regiuni de coastă un mesh cu valuri Gerstner, spumă din masca țărmului și o siaj orientat după viteza bărcii. Masca folosește roșu pentru întinderea apei și verde pentru distanța la mal, normalizată la 26 m. `set_conditions` furnizează vântul, furtuna și direcția soarelui. `set_boat_wake` primește poziția și viteza în coordonate globale. Suprafața oceanică este o componentă pentru regiuni de coastă, cu un singur emițător de siaj pe suprafață.

```powershell
& ./build/DN7C/sector_vk.exe ./build/DN7C ./build/DN7C/balea-rt.ppm --rt-shadows
& ./build/DN7C/sector_vk.exe ./build/DN7C ./build/DN7C/balea-rt-wet.ppm --rt-reflections
```

`--travel-m` avansează camera de-a lungul DN7C între cadre, până la o distanță de 600 m sau până la ultimul punct cu vizibilitate disponibilă în față. Se păstrează ultimul dintre cele 42 de cadre. Două cadre de încălzire preced cele 40 măsurate. Camera pornește din eșantionul ales, iar datele statice se încarcă în memoria locală GPU printr-un singur transfer grupat. Structurile RT includ terenul și asfaltul pe toată zona parcursă plus marja necesară razelor de umbră. Jurnalul raportează volumul încărcat, numărul de triunghiuri RT, durata construirii structurilor și timpii GPU p50 și p95. Fiecare captură își construiește propriile structuri, o singură dată. [Sincronizarea transferurilor Vulkan](https://docs.vulkan.org/guide/latest/synchronization_examples.html#transfer-dependencies)

```powershell
& ./build/DN7C/sector_vk.exe ./build/DN7C ./build/DN7C/balea-rt-travel.ppm --travel-m 400 --rt-shadows
```

Proba nativă încarcă `road.obj`, `terrain.obj`, CSV-ul, cele trei module SPIR-V și `asphalt.oga`. Execută două apeluri de desenare. Când reconstruiești cu CMake și Vulkan SDK, copiază modulele SPIR-V din directorul de build CMake lângă sector. Se poate genera pachetul de materiale din oricare manifest.

```powershell
python native/transfagarasan/pack_material.py native/transfagarasan/materials/Asphalt033.json build/Transfagarasan/asphalt.oga
& ./build/Transfagarasan/sector_vk.exe ./build/Transfagarasan ./build/Transfagarasan/native-wet.ppm 1434 0.86
```

### Teren și ceață

Rendererul folosește originea altimetrică a CSV-ului pentru trecerea din coordonate locale în elevație. Panta și elevația aleg proporția de sol și rocă. Stânca se proiectează triplanar. Relieful vizual folosește derivata luminozității din aceleași texturi, cu estompare în depărtare. Mipurile se calculează în spațiu liniar, iar materialele se încarcă în sRGB.

```powershell
python native/transfagarasan/pack_terrain_material.py textures/forrest_ground_01.jpg textures/rocky_terrain.jpg build/Transfagarasan/terrain.ogm
```

Pachetul are implicit două texturi de 1024 px și ocupă circa 10,7 MiB cu mipurile RGBA8 înainte de alinierea alocărilor Vulkan. Dimensiunea se alege cu `--resolution`. În absența pachetului, rendererul folosește culori de rezervă.

Importul acceptă `--dem-step 5`, `10`, `15` și `30`. Un pas mai mic rafinează interpolarea mesh-ului, iar rezoluția datelor sursă rămâne aproximativ 30 m. Importul selectează întâi cel mai apropiat eșantion rutier, apoi aplică o singură îmbinare cu terenul original și păstrează zona de sub pod în afara ajustării.

`sector_lighting.hlsli` integrează analitic ceața de-a lungul razei camerei. Ceața de vale scade cu altitudinea, iar pâcla de distanță rămâne și pe creste. Umezeala ajustează densitatea ambelor componente. Același model se aplică terenului, asfaltului și traficului. În Godot, modurile uscat și ud din `Porneste-Balea.cmd` folosesc setările de ceață ale motorului, cu prag de altitudine comun. [Integrarea analitică a densității](https://advances.realtimerendering.com/s2006/Wenzel-Real-time_Atmospheric_Effects_in_Games.pdf#page=16) · [Godot 4.5 Environment](https://docs.godotengine.org/en/4.5/classes/class_environment.html#class-environment-property-fog-height-density)

Schimbările din această secțiune sunt în sursă. Mesh-ul se actualizează la următorul import, iar captura nativă necesită reconstruirea executabilului și a shaderelor.

### Captură cu trafic și pietoni

Pentru comanda de mai jos, pune executabilul `sector_vk.exe` reconstruit și shaderul nou `sector_traveler.spv` din buildul CMake în directorul sectorului. Adaugă `--traffic` la sfârșitul comenzii, cu o secundă între 0 și 180.

```powershell
& ./build/Transfagarasan/sector_vk.exe ./build/Transfagarasan ./build/Transfagarasan/native-traffic.ppm 1434 0.86 --traffic 30
```

Comanda avansează simularea la secunda aleasă și afișează aceeași stare în fiecare cadru al capturii. Vehiculele sunt marcate portocaliu, iar pietonii albastru. Cele 384 de volume sunt grupate într-un apel de desenare suplimentar. Pozițiile urmăresc profilul DN7C și bombamentul importat. Pentru această probă folosește `road.obj` generat din același CSV, deoarece un mesh alternativ poate avea altă suprafață. Sursa acestei capturi așteaptă compilarea și verificarea pe GPU.

## Generare și verificare

Comenzile pornesc din directorul `OpenGlobe`. Pentru import sunt necesare Python, NumPy, Pillow și Rasterio.

```powershell
curl.exe -fL 'https://api.openstreetmap.org/api/0.6/map?bbox=24.594,45.600,24.637,45.638' -o osm.xml
$tile = 'Copernicus_DSM_COG_10_N45_00_E024_00_DEM'
curl.exe -fL "https://copernicus-dem-30m.s3.amazonaws.com/$tile/$tile.tif" -o dem.tif
python native/transfagarasan/import_sector.py osm.xml dem.tif build/Transfagarasan
zig c++ -std=c++20 -O3 native/transfagarasan/road_check.cpp -o build/Transfagarasan/road_check.exe
& ./build/Transfagarasan/road_check.exe ./build/Transfagarasan/dn7c.csv
dxc -spirv '-fspv-target-env=vulkan1.2' -T ps_6_0 -E main -Fo build/Transfagarasan/dn7c_asphalt.spv native/transfagarasan/asphalt.hlsl
```

Validatorul C++ a verificat distanțele consecutive, continuitatea, capetele profilului și segmentele de pod. Pe Ryzen 9 5900X a citit CSV-ul în 17,36 ms și a interpolat altitudinea în medie în 69,3 ns, la 100.000 de interogări.

Capturile uscat, ud și uzat folosesc același drum și aceleași scanări în scena de verificare Godot Forward+ pe Vulkan, la 1600 × 1000 pe RX 6750 XT. Aceste capturi probează materialele, camera și geometria. Pentru reproducere, setează `$godot` la executabilul de consolă al editorului 4.5.1.

```powershell
& $godot --headless --path . --editor --import
& $godot --path . --resolution 1600x1000 -- 1435 --route=dn7c_balea_nord --capture --wet
& $godot --path . --resolution 1600x1000 -- 1435 --route=dn7c_balea_nord --capture
& $godot --path . --resolution 1600x1000 -- 1435 --route=dn7c_balea_nord --capture --worn --wet
```

Datele Google Earth și Maps sunt utile ca referință vizuală. Setul offline a fost construit din OSM și Copernicus. [Politicile Google Maps](https://developers.google.com/maps/faq?hl=en)
