# Portieră față stânga · studiu 3D independent

Conturul exterior, linia de umăr și deschiderea geamului pornesc de la planșa laterală Audi Q3 F3, scalată după axele roților din desen. Fotografiile stabilesc poziția vizuală a mânerului și raportul dintre geam, montant și panou. Profunzimea, detaliile interioare și grosimile tablei sunt valori de prototip. [Planșa Audi Q3 F3](https://www.audi-mediacenter.com/en/publications/dimensions/dimensions-q3-1413/download)

Ansamblul conține panou exterior ambutisat, panou structural, canturi, garnituri, ramă cu secțiune, geam curbat de 4 mm, căptușeală, mânere, zăvor și două balamale. Geamul și celelalte piese sunt obiecte Blender editabile. Testul verifică dimensiunile modelate și rotația ansamblului la 35°. Cursa macaralei și fizica portierei nu sunt implementate.

```powershell
& $blender --background --python-exit-code 1 --python native/vehicles/q3/build_front_door_study.py -- build/Q3-Front-Door-Study
```

Folderul conține scena Blender independentă, GLB-ul, cele trei randări și fișierul `door-study.json` cu dimensiunile măsurate. Originea axei de balama este în nodul `FrontDoor_hinge_axis`. Axa +X este spre exterior, +Y spre față și +Z în sus în Blender.
