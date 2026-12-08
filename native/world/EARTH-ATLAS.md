# Atlasul Pământului și sectoarele de condus

**M** deschide **Hartă traseu**, centrată pe mașină. Poți căuta un reper după nume sau kilometru, selecta un punct pentru coordonate și apoi folosi **Teleportează**. Dublul click deschide direct destinația. **Atlas global** duce la glob, unde căutarea acceptă un traseu, o regiune sau coordonate `lat, lon`. **Ctrl + F** mută focusul în câmpul de căutare.

Săgeata galbenă arată direcția deplasării de la 2,2 km/h în sus și orientarea mașinii la viteze apropiate de zero. Panoul afișează poziția GPS, altitudinea și viteza la deschidere. **Esc** și **Înapoi** revin la ecranul anterior. Dacă atlasul a fost deschis din condus, mașina reia deplasarea cu viteza anterioară.

Trage pentru deplasare și folosește rotița pentru zoom în jurul cursorului la scară locală. Butoanele **−** și **+** schimbă zoomul în jurul centrului. **Glob întreg** readuce vizualizarea globală, iar **Centrează pe mine** revine la vederea locală a mașinii. Lumea rămâne vizibilă prin fundal și panouri. Atlasul afișează relieful prin linii discrete și mută sau ascunde etichetele care s-ar suprapune.

La scară locală, turcoazul marchează ambele margini ale DN7C, iar albastrul marchează marginile legăturilor. Atlasul proiectează axele din coordonate ECEF în precizie dublă și folosește `width_m` din CSV pentru lățimea DN7C. Pentru legăturile fără măsurători folosește o lățime estimată de 5,5 m. Spațiul dintre margini are un minim vizual în pixeli ca liniile să poată fi citite și la depărtare. La scară regională și globală traseul se simplifică la ax. Geometria proiectată se actualizează la panoramare, zoom și redimensionare, iar traseele sunt grupate în loturi pentru a omite porțiunile din afara cadrului.

Minimapa transparentă folosește poziția fizică și proiectează drumurile în perspectivă, cu estompare spre depărtare. Harta se rotește după mașină, iar marcajul Nord se deplasează. Sub hartă apar viteza cu cifre vectoriale și treapta. Minimapa se ascunde când deschizi atlasul sau pauza.

## Coordonate și scară

- Raza ecuatorială a elipsoidului WGS 84 este **6.378.137 m**, iar raza polară **6.356.752,314 m**. Harta proiectează elipsoidul la scara ecranului. Coordonatele geocentrice ECEF și pozițiile globale rămân în precizie dublă. Grila geografică este generată din paralele și meridiane, iar conturul continentelor provine din vectorii Natural Earth la 1:110m. [WGS 84, NGA](https://earth-info.nga.mil/?action=wgs84&dir=wgs84) · [Linii de coastă Natural Earth](https://www.naturalearthdata.com/downloads/110m-physical-vectors/110m-coastline/)
- În sectorul fizic, Godot și Jolt operează în metri locali, cu X est, Y sus și Z sud. Originea UTM a sectorului transformă X și Z în latitudine și longitudine. Mașina rămâne localizată și când iese de pe linia centrală. Altitudinea afișată folosește referința verticală a sectorului. [Convenția UTM, IOGP](https://www.iogp.org/bookstore/wp-content/uploads/sites/2/woocommerce_uploads/2017/01/373-07-02.pdf#page=58)
- Atlasul acoperă Pământul. Terenul cu detaliu și coliziuni se adaugă prin pachete locale. DN7C este sectorul publicat în prototipul actual.

Curbele de nivel pentru coridorul DN7C sunt extrase din cele două dale Copernicus GLO-30. Diferența de cotă dintre linii scade de la 250 m la 100 m și apoi la 50 m pe măsură ce mărești. Mai apar contururile lacurilor cartografiate, reperele, drumurile de legătură și scara în metri. `atlas_vector_layers.gd` încarcă dalele de curbe de nivel când intră în zona vizibilă. Atlasul poate fi refăcut offline cu `build_atlas_vectors.py`, folosind contururile Natural Earth și dalele DEM originale. [Sursele și atribuirea terenului DN7C](../transfagarasan/README.md)

## Adăugarea unui drum sau circuit

Editează `assets/world/earth_routes.json`, secțiunea `routes`, și folosește un `id` unic. Un traseu afișabil furnizează `name`, `region`, `kind` și `centerline_csv`. CSV-ul începe cu `station_m,latitude,longitude`, are distanțe cumulative strict crescătoare și coordonate WGS 84 în grade. `kind` este `road` pentru un drum deschis sau `circuit` pentru o buclă. Pentru circuit, ultima mostră repetă prima poziție și are stația egală cu lungimea buclei.

Pentru condus, adaugă `drive_asset_dir`, `utm_zone`, `hemisphere`, `sector_metadata` și, opțional, `spawn_station_m`. Pachetul conține `road.obj` și `terrain.obj` în metri locali. CSV-ul adaugă coloanele `east_m,north_m,elevation_m` după longitudine. Metadata definește `utm_origin_east_north_elevation`, în metri. Originea este comună pentru ambele mesh-uri și pentru coordonatele locale ale traseului. Importă mesh-urile în Godot înainte de lansare.

`sector_metadata` acceptă repere în `waypoints`, fiecare cu `label` și `station_m`. Meniul de pauză folosește această listă și calculează direcția de plecare din axul drumului. `link_shapes_lon_lat` adaugă formele geografice ale legăturilor rutiere, însoțite de lungimile din `links_m`. Intervalele din `tunnel_spans_station_m` controlează iluminarea tunelului. `markings.obj` și `tunnel.obj` se încarcă separat când există în pachet.

Din rădăcina `OpenGlobe`, cu `$godot` indicând Godot 4.5.1:

```powershell
& $godot --path . -- --route=dn7c_full
```

Selecția din atlas localizează traseele. `--route=<id>` încarcă sectorul cu mașina, contactul Jolt și markerul asociat. Pornirea obișnuită încarcă `dn7c_full` la Bâlea Nord. Reperul de la capătul nordic așază mașina cu fața spre sud, pentru deplasarea pe DN7C.

## Verificări

- Compararea cu toate cele **3.256** de puncte DN7C a dat o diferență orizontală maximă de **1,3 mm** față de CSV când aceeași poziție locală a fost transformată înapoi în WGS 84. Valoarea măsoară acordul conversiei cu datele existente.
- Un circuit de verificare la antimeridian a fost încărcat din catalog. Am verificat și razele elipsoidului, plus originea falsă UTM pentru emisfera sudică.
- Versiunea anterioară a atlasului a fost capturată pe RX 6750 XT cu Vulkan Forward+. Atlasul vectorial a fost implementat fără lansare grafică.

Datele traseului provin din OpenStreetMap și datele de altitudine descrise în documentația sectorului. [Sursele DN7C](../transfagarasan/README.md) · [OpenStreetMap, © contributors](https://www.openstreetmap.org/copyright)
