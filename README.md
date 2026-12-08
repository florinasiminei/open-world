# OpenGlobe

Deschide [Porneste-Balea.cmd](Porneste-Balea.cmd) pentru buildul complet cu selector de mașini, atlas, anotimpuri și setări grafice. Această versiune folosește scena Godot cu Vulkan Forward+. [Runtime-ul C++/Vulkan](native/transfagarasan/WINDOWS-RUNTIME.md) are executabil separat pentru dezvoltare.

Meniul principal afișează traseul 3D în timp real și oferă **Continuă explorarea** când există o salvare validă. **Explorare nouă** pornește din punctul inițial al traseului. Rezoluția de pornire este 2560×1440. În **Setări → Grafică** poți alege între **Echilibrat** (implicit, scală 3D 80% cu FSR), **Performanță** (70% cu FSR) și **Nativ** (100%). Preferințele se păstrează pentru următoarele lansări.

| Taste | Acțiune |
| --- | --- |
| W · S · A/D | Accelerație, frână sau marșarier, direcție |
| Space · R | Frână de mână, revenire pe carosabilul din apropiere |
| F | Coboară după oprire sau urcă de aproape, cu deschiderea și închiderea portierei |
| W/A/S/D · Shift · Space | Mers, alergare și săritură pe jos |
| Esc → Vehicul și personaj → Aspectul personajului | Previzualizează și salvează aspectul personajului |
| B / Esc → Vehicul și personaj → Alege mașina | Deschide selectorul de mașini |
| F1–F4 | Schimbă direct între Fiat 500, BMW X6, Mini Cooper și Iveco Daily |
| V / Shift + V | Schimbă unghiul camerei înainte sau înapoi în listă |
| C / rotiță | Schimbă distanța camerei între aproape, mediu și departe |
| Q / E / X ținut | Privește temporar stânga, dreapta sau în spate |
| Esc → Mediu | Vreme automată, senin sau precipitații, anotimp și oră |
| T | Avansează ceasul lumii cu 15 minute |
| Shift + T | Sare la următorul răsărit, amiază, apus sau noapte |
| Y | Pornește tranziția lină către următorul anotimp |
| M | Deschide sau închide atlasul și pune condusul pe pauză cât timp harta este deschisă |
| Esc | Pune jocul pe pauză sau reia explorarea. Într-un panou, revine la meniul anterior. |

Butonul **Ieși din joc** este disponibil direct în meniul principal și în meniul de pauză.

Minimapa transparentă urmărește mașina și personajul pe jos dintr-o perspectivă înclinată. Viteza are cifre cu șapte segmente, iar marcajul **N** arată nordul geografic. Coordonatele se consultă în atlas. La închiderea atlasului, mașina reia deplasarea cu viteza și treapta anterioare.

Pe jos poți roti camera cu mouse-ul și regla distanța cu rotița. **R** te întoarce lângă mașina parcată. Aspectul se păstrează la următoarea lansare, când sesiunea se reia la volan.

În editorul de aspect, **Corp → Probă în lenjerie** afișează proporțiile avatarului cu straturile de bază. [Construcția avatarurilor și sursele](character/APPEARANCE.md)

Selectorul pune condusul pe pauză. Alege cu mouse-ul sau cu săgețile și **Enter**. Mașina selectată pornește de pe carosabilul din apropiere, în staționare. Dacă ești departe de traseu, folosește punctul de plecare al sesiunii.

Accelerația pe **W** și direcția pe **A/D** cresc progresiv cât timp ții tastele. Ține **S** apăsat ca să frânezi și apoi să intri în marșarier. Dacă eliberezi tasta la oprire, Auto Hold menține mașina pe loc.

În **Hartă traseu**, caută **Bâlea Cascadă** și alege **Teleportează** pentru a ajunge la zona de vegetație reconstruită din date satelitare. Poți căuta și după kilometru. Un click selectează punctul pe hartă, iar dublul click îl folosește direct ca destinație.

**Continuă explorarea** reia ultima poziție salvată pe DN7C, cu mașina în staționare, același model CAD, aceeași stare a asfaltului și aceeași oră. Poți salva din **Esc → Sesiune**. În condus, jocul salvează implicit la 30 de secunde și la închiderea normală a ferestrei, dacă mașina are contact stabil cu solul. Ceasul curge în timpul condusului, iar farurile se aprind la întuneric și la intrarea în tunel.

Vremea evoluează automat pe traseu. **Shift + T** parcurge răsăritul, amiaza, apusul și noaptea. Umezeala, bruma și faza sezonului se păstrează în salvare.

Iluminarea avansată pornește automat pe Vulkan Forward+. Umbra solară urmează poziția soarelui, iar umbra difuză de sub caroserie rămâne discretă și când se aprind farurile.

Când ridici piciorul de pe accelerație, transmisia cuplată transmite frâna de motor către roțile motoare. Efectul depinde de vehicul, turație și treaptă.

Atlasul folosește dimensiunile WGS 84, linii de coastă și curbe de nivel. **M** deschide harta traseului, centrată pe poziția jucătorului. **Atlas global** afișează globul și caută trasee, regiuni sau coordonate `lat, lon`. [Atlasul și pachetele de traseu](native/world/EARTH-ATLAS.md) · [Inventarul interfeței](native/transfagarasan/UI-INVENTORY.md)

[Mecanica probelor CAD și rezultate](native/vehicles/vehicle4em/README.md) · [Materialele și sursele DN7C](native/transfagarasan/README.md) · [Arhitectura nativă](native/ARCHITECTURE.md)

[Note de dezvoltare și specificația editorului de personaj](DEVELOPMENT-NOTES.md)
