# Audi Q3 F3 · componente 3D independente

Fiecare studiu are propria scenă Blender, propriul GLB și randări de control. Portiera față stânga are studiul original în `source/Q3-Front-Door-Study`. Studiile următoare sunt în `source/Q3-Component-Studies` și folosesc origini locale. Exportul pentru Bâlea folosește copiile de lucru din [ansamblul caroseriei](README.md#ansamblul-pentru-proba-bâlea).

| Studiu | Geometrie editabilă |
|---|---|
| [Portieră față dreapta](source/Q3-Component-Studies/door-front-right/Q3-F3-front-door-study.blend) | Panou exterior, structură, ramă cu secțiune, geam de 4 mm, mâner, interior, balamale și zăvor. Piesă simetrică geometric față de studiul față stânga. |
| [Portieră spate stânga](source/Q3-Component-Studies/door-rear-left/Q3-F3-rear-door-study.blend) și [dreapta](source/Q3-Component-Studies/door-rear-right/Q3-F3-rear-door-study.blend) | Contur spate propriu, decupaj la pasajul roții, geam și ramă specifice. |
| [Roată S line de 19″](source/Q3-Component-Studies/wheel-s-line-19/wheel-s-line-19.blend) | Jantă 7J × 19 cu cinci spițe duble volumetrice, anvelopă 235/50 R19 cu caneluri în mesh, butuc de jantă, șuruburi, disc și capac. Roata este o variantă de echipare folosită ca referință vizuală. Dimensiunile profilului, geometria discului și aspectul exact al benzii sunt estimări. [Audi Q3, lista de echipări](https://media.audi.com/is/content/audi/nemo/za/prices/q3/October2024/Audi_Q3_Oct_2024.pdf#page=11) |
| [Stopuri stânga](source/Q3-Component-Studies/rear-stop-left/rear-stop-left.blend) și [dreapta](source/Q3-Component-Studies/rear-stop-right/rear-stop-right.blend) | Fiecare are segment de hayon și segment de aripă, cu carcasă, lentilă și ghiduri luminoase separate. |
| [Hayon](source/Q3-Component-Studies/liftgate/liftgate.blend) | Panouri interior și exterior, canturi, lunetă, ramă, spoiler, ștergător, balamale, zăvor și segmentele de stop montate pe hayon. |
| [Parbriz](source/Q3-Component-Studies/windshield/windshield.blend), [lunetă](source/Q3-Component-Studies/rear-glass/rear-glass.blend) și [geamuri fixe stânga](source/Q3-Component-Studies/quarter-glass-left/quarter-glass-left.blend) și [dreapta](source/Q3-Component-Studies/quarter-glass-right/quarter-glass-right.blend) | Geamuri curbate cu grosime de 4,5 mm în model, fiecare cu garnitură proprie. Geamurile mobile sunt editabile în scenele portierelor. |
| [Bară spate](source/Q3-Component-Studies/rear-bumper/rear-bumper.blend) | Piele vopsită cu grosime, absorbant, inserție inferioară, reflectoare și senzori de parcare. |

Portierele și hayonul au pivoți verificați prin rotație. Exportul roții verifică anvelopa la 235 mm lățime și 717,6 mm diametru neîncărcat nominal. Valorile de grosime, detaliile nevizibile și geometria 3D de montaj sunt aproximări. [Planșa de dimensiuni Audi Q3 F3](https://www.audi.com/en/publications/dimensions/dimensions-q3-1413/download)

Din folderul `OpenGlobe`, cu calea executabilului Blender în `$blender`:

```powershell
& $blender --background --python-exit-code 1 --python native/vehicles/q3/build_front_door_study.py -- build/Q3-Component-Studies/door-front-right --right
& $blender --background --python-exit-code 1 --python native/vehicles/q3/build_front_door_study.py -- build/Q3-Component-Studies/door-rear-left --rear
& $blender --background --python-exit-code 1 --python native/vehicles/q3/build_front_door_study.py -- build/Q3-Component-Studies/door-rear-right --rear --right
& $blender --background --python-exit-code 1 --python native/vehicles/q3/build_component_studies.py -- build/Q3-Component-Studies
```

Ultima comandă acceptă și o listă de studii după folderul de ieșire. Numele disponibile sunt `wheel`, `rear-stops`, `glazing`, `liftgate` și `rear-bumper`.
