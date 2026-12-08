# Profilul de aspect al personajului

## Corpul adult și straturile vestimentare

Jocul și editorul încarcă `player/adult_male.glb` și `player/adult_female.glb`. Suprafața corpului pornește din topologia hm08 și țintele adulte MakeHuman. Blender aplică o subdiviziune corpului și țintelor sale. Costumele și lenjeria au propriile fețe, hărți UV și materiale. Fișierele MakeClothes le leagă de puncte de pe corp și transmit aceleași deformări de proporții și respirație. **Corp → Probă în lenjerie** comută vizibilitatea pieselor în editor.

La export, `garment_fit.py` verifică vârfurile și centrele fețelor hainelor prin raze orientate după suprafața țesăturii. Corecția deplasează doar materialul vestimentar. În zona centrală a boxerilor, generatorul măsoară separat distanța până la suprafața corpului masculin și transferă deformarea locală prin coordonate baricentrice.

Ochii, dinții, limba, sprâncenele și genele sunt mesh-uri separate din MakeHuman System Assets. Fața folosește țintele ARKit din Faceunits 01 și deplasările de identitate din MakeHuman. Vulkan adaugă dispersie sub suprafața pielii și microrelief din măsurătorile Haro. Cele 12 clipuri Traveler sunt transferate pe scheletul TalkingHead compatibil Mixamo. Jocul aplică respirația și direcția privirii peste mișcarea corpului. [MakeHuman System Assets](https://static.makehumancommunity.org/assets/assetpacks/makehuman_system_assets.html) · [Faceunits 01](https://static.makehumancommunity.org/assets/assetpacks/faceunits01.html) · [TalkingHead MPFB](https://github.com/met4citizen/TalkingHead/tree/main/blender/MPFB)

Lenjeria feminină este realizată de wolgade și distribuită CC0. Modelul masculin folosește **Boxer Briefs** de WojackOWL, CC BY, adaptat prin reatașare la schelet și transferul deformărilor. [Underwear 01](https://static.makehumancommunity.org/assets/assetpacks/underwear01.html) · [Catalogul MakeHuman](https://files.makehumancommunity.org/sites/default/files/assets.json)

`prepare_adult_avatar.py` primește directorul sursă, GLB-ul Traveler pentru transferul clipurilor, calea GLB de ieșire și `male` sau `female`. Directorul sursă conține `base.obj`, cele trei ținte etnice pentru fiecare sex, țintele `heavy` și `lean`, `talkinghead.mpfbskel`, `talkinghead.mhw`, pachetele extrase în `system/`, `faceunits/`, `under01/`, fișierele Boxer Briefs în `boxers/` și țintele de identitate în `identity/`. Pentru identitate, denumirea `<câmp>-<index>.target` leagă una sau mai multe ținte hm08 de acel control.

Modelele jucabile folosesc topologia feminină integrală a lui spamrakuen și, pe corpul masculin, piesa anatomică CC0 a lui ukiyoe legată de același schelet ca pielea. Editorul ascunde piesele vestimentare pentru inspecție. Modificările de lungime și lățime se aplică pe geometria salvată în GLB. Pe modelul masculin, generatorul proiectează UV-urile piesei pe atlasul pielii și transferă deplasările pe porțiunea adiacentă a hainelor.

În **Corp**, Mara și Andrei sunt două profiluri editabile. Musculatura folosește țintele MakeHuman `universal-{male,female}-young-{min,max}muscle-averageweight.target`, din aceeași revizie ca baza hm08. Generatorul citește cele patru fișiere din directorul sursă sub numele lor originale. Ele modifică silueta, ambele ținute, lenjeria și firele antebrațelor. Generatorul calibrează coafurile pe deplasările măsurate ale craniului fiecărui model.

**Adâncimea toracelui** ajustează profilul la ambele corpuri. **Volumul bustului** aplică ținte adulte pe modelul feminin. Ambele controale folosesc capete de interval pozitive și negative și păstrează neutra la zero. Costumele și lenjeria primesc aceleași deformări, cu spațiul față de piele verificat la capetele intervalului în Blender. Generatorul așteaptă în `upper-body/` cele două fișiere `torso-scale-depth-{decr,incr}.target` și cele două `female-young-averagemuscle-averageweight-{mincup,maxcup}-averagefirmness.target`. [Țintele hm08 din MakeHuman](https://github.com/makehumancommunity/makehuman/tree/a8bc2d54ff0ac92e78ff71431b1023eda42bf482/makehuman/data/targets)

**Corp → Referință** încarcă `torso_reference.tres`. Silueta și reglajul culorii sunt aproximări după cele trei cadre. Atlasul pornește din culoarea MakeHuman și adaugă variații locale calibrate vizual pe umeri, stern și spate. Pentru regenerarea atlasului, adaugă ca al treilea argument la comanda `bake_skin_surface.py` fișierul `system/skins/young_caucasian_female/young_lightskinned_female_diffuse.png`. **Probă de postură** redă ridicarea brațelor, înclinarea și întoarcerea în editor cu scheletul și IK-ul existent. Tranziția este animată între posturile de referință.

Profilul **Referință** include și volumul fesier, circumferința coapselor și musculatura picioarelor, aproximări după cadrul lateral în ținută. **Corp → Genuflexiune → Rulează** testează deformarea din profil cu tălpile ancorate. Coborârea bazinului, flexia genunchilor și înclinarea trunchiului se combină cu o deformare locală a coapselor și fesierilor, transmisă și pantalonilor. Exportul costumelor feminine separă tivul de betelie și la deformarea croielii.

Generatorul coace 22 de deformări localizate pentru 11 grupe musculare pe stânga și dreapta. Godot controlează amplitudinea după unghiurile membrelor, înclinarea trunchiului și sarcina din genuflexiune, iar hainele preiau aceleași ponderi. Modelul este o aproximare vizuală bazată pe poziția scheletului.

Mesh-ul de bază hm08 păstrează topologia buzelor și pleoapelor pe care au fost sculptate țintele FaceUnits. Subdiviziunea transferă aceleași bucle tuturor țintelor. În **Față → Test expresie ARKit**, cele 52 de canale se pot examina individual de la zero la intensitate maximă. Opțiunile cu corespondent direct au și eticheta AU. Limba și globii oculari au ținte pe mesh-urile lor separate.

Profilurile feminine **Mara** și **Referință** au două combinații de proporții pentru frunte, tâmple, bărbie, obraji, nas, ochi și buze. Reglajele noi folosite de generator sunt `forehead_height-0.target`, `forehead_projection-0.target`, `temple_width-0.target` și `cheek_volume-{0,1}.target` în `identity/`. Sunt țintele MakeHuman `forehead-scale-vert-incr`, `forehead-trans-forward`, `forehead-temple-incr` și cele două `{l,r}-cheek-volume-incr`. Deschiderea ochilor se derivă din FaceUnits, iar corecția de clipire compensează deschiderea adăugată pe pleoape și gene.

**Păr → Volum la rădăcină** depărtează firele de scalp pe calotă și în zona tâmplelor, lăsând punctele de prindere la locul lor. Părul ud se ridică mai puțin, iar deplasarea continuă să țină cont de umeri și guler. Varianta feminină din scanarea Bob are și straturi mai pline, cu o ușoară variație a vârfurilor.

Controalele regionale de țesut adipos ajustează separat abdomenul, șoldurile cu coapsele și trunchiul superior prin ponderarea țintelor MakeHuman. La flexie, corecțiile coapte pentru umeri, coate, șolduri, genunchi și glezne compensează parțial subțierea produsă de skinning. Țesutul fesier folosește un răspuns întârziat față de accelerația bazinului, cu amplitudine influențată de distribuția grăsimii. Corecțiile de volum sunt aproximări locale.

Hărțile de normale și rugozitate diferențiază fața, gâtul, sternul, spatele, umerii, coatele, mâinile, genunchii și tibiile. Eșantioanele măsurate contribuie la microrelieful redat prin normale. Materialul are un strat superficial a cărui reflexie se schimbă la transpirație sau ploaie.

Relieful la scară medie este imprimat pe suprafața subdivizată și pe bazele tuturor deformărilor. Harta de normale 4K combină eșantioanele măsurate, o textură la frecvență mai joasă și pori procedurali distribuiți în celule cu centre și dimensiuni variabile. Atlasele de culoare adaugă variație dermică de joasă frecvență și mici pete de pigment. Harta de dispersie folosește canalul roșu, iar harta de transmisie folosește alfa pentru intensitate regională. Forward+ aplică dispersia în treceri separate pe orizontală și verticală.

Pentru regenerare, copiază în `lower-body/` țintele `buttocks-volume-{decr,incr}.target` din `buttocks/`, `measure-thigh-circ-{decr,incr}.target` din `measure/` și `{l,r}-{upperleg,lowerleg}-muscle-{decr,incr}.target` din `armslegs/`. Controalele pentru stânga și dreapta sunt adunate pe fiecare direcție. Verificarea croielii rulează pe geometria de la ambele capete ale fiecărui reglaj. [Țintele hm08 din MakeHuman](https://github.com/makehumancommunity/makehuman/tree/a8bc2d54ff0ac92e78ff71431b1023eda42bf482/makehuman/data/targets)

**Față → Culoarea irisului** modifică numai regiunea pigmentată a atlasului ocular. Pupila se contractă sau se dilată la schimbarea iluminării. Ține **F7** în editor sau pe jos pentru animație vocală locală. Analizorul spectral transformă energia din trei benzi în deschiderea maxilarului, rotunjirea și întinderea buzelor. Sunetul este analizat pe o magistrală mută, iar eliberarea tastei oprește fluxul.

Cu Python, NumPy și Pillow, `python character/bake_skin_surface.py <base.obj> character/player` regenerează normala de 4096 × 4096 și rugozitatea de 1024 × 1024 în UV-urile hm08. Normala combină două eșantioane măsurate de piele și modulează microrelieful în zona umerilor și a gâtului. Rugozitatea diferă între ten, gât și stern. Atlasul de culoare are 2048 × 2048.

În **Păr → Scanare CT adaptată**, modelul masculin folosește Pixie, iar modelul feminin folosește Bob. `prepare_captured_hair.py` proiectează rădăcinile pe scalp și corectează traseele lungi în contact cu mesh-urile corpului și ale ținutelor. Exportul folosește fire cu diametrul de 62–120 μm la rădăcină. Harta de densitate provine din pozițiile rădăcinilor din tomografie. Pigmentul se reglează în editor și este redat cu reflexii orientate în lungul fibrei. În joc, coliziunea folosește volume care urmează gâtul și umerii animați. Lățimea umerilor și gulerul ținutei active schimbă aceste volume, iar accelerația capului, vântul și umezeala modifică vârfurile firelor.

Fișierele locale sunt `user://captured-grooms/adult-pixie-fit.glb` și `user://captured-grooms/adult-bob-fit.glb`. Versiunile anterioare rămân compatibile. Coafurile cu fire geometrice și cardurile MakeHuman sunt disponibile și la instalările fără fișierele CT.

## Randare și verificare

Editorul și auditul folosesc același studio HDR, reflexii filtrate, AgX și ocluzie în spațiul ecranului pe Forward+. Harta HDR este **Studio Small 03** de Greg Zaal, CC0. Hărțile de normale și ocluzie ale costumelor provin din MakeHuman System Assets. În DN7C, ploaia și înotul modifică treptat stratul lucios al pielii și răspunsul materialelor textile. Firele de păr au deplasare amortizată spre vârf. La 14 m, coafurile CT trec pe carduri. [Studio Small 03](https://polyhaven.com/a/studio_small_03)

Vântul și viteza avatarului determină direcția de îndoire a firelor, iar umezeala reduce mobilitatea și schimbă reflexia. Efortul accelerează respirația, deschide maxilarul și produce un film de transpirație. La scufundare, respirația vizibilă se reduce. Două zone elastice pe fiecare costum primesc impulsuri din mers și vânt. Generatorul limitează deplasarea lor la zonele cu spațiu între corp și țesătură. Accelerația verticală a bazinului antrenează o mică deformare a abdomenului și coapselor. Complianța depinde de țesutul adipos și musculatură, iar ținuta primește aceeași deformare de bază.

Rulează `godot --path . --disable-vsync --script character/validate_avatar.gd` cu renderer grafic și ieșire audio. Auditul scrie portrete uscate și ude, cadre din profil pentru coafură, corp, probă în lenjerie și mers la 2560 × 1440 în `build/avatar-audit/`. Timpii p50/p95 măsoară intervalul dintre cadre într-un SubViewport izolat cu MSAA 4×. Testul audio injectează un ton de 400 Hz în aceeași magistrală folosită de microfon. Generatorul Blender acceptă o cale FBX opțională după parametrul de sex.

### Auditul deformării

`prepare_adult_avatar.py` exportă poziția neutră, țintele hm08, expresiile FaceUnits, corecțiile locale și transferul pe haine. În Godot, `appearance_profile.gd` definește intervalele și perechile de ținte ale corpului. `walk_avatar.gd` construiește un index al țintelor pe piele și accesorii. `muscle_pose.gd` adaptează contracțiile și corecțiile după poziția scheletului, inclusiv după intervenția IK.

- Un singur index deservește proporțiile, expresiile și corecțiile. Pentru cele două modele incluse, actualizările identice nu mai trimit ponderi de deformare repetate. Scenele alternative pot anima direct țintele din clipuri.
- Corecția pleoapei multiplică deplasarea identitară cu închiderea fiecărui ochi. Expresiile din editor și clipitul automat folosesc același calcul. Modelele incluse au ținte de corecție pentru deschiderea ochilor. Codul acceptă și ținte opționale pentru mărime și înclinare.
- Trunchiul și coapsele se măsoară relativ la bazin. Glezna folosește unghiul neutru al rigului. Corecția radială a genunchiului se estompează între 30° și 65° deoarece, la flexie adâncă, ambele corpuri se lărgesc deja în secțiunea măsurată. Greutățile se transmit pe haine la fel ca pe piele.
- IK-ul tălpii măsoară cota neutră a gleznei în spațiul modelului și o transformă la înălțimea curentă. Schimbarea înălțimii eliberează ancorele vechi. Hainele folosesc soluția analitică a unui resort subamortizat pentru o forță constantă pe durata unui pas.

```powershell
& $godot --headless --path . --script res://character/check_avatar_deformation.gd
& $godot --path . --disable-vsync --script res://character/check_avatar_deformation.gd
& $godot --path . --disable-vsync --script res://character/compare_avatar_blink.gd -- res://build/blink-comparison
```

Varianta grafică a verificării măsoară aria secțiunii genunchiului pe mesh-ul deformat și apoi trecut prin skinning, cu și fără corecția radială. Măsurarea testează o secțiune locală a genunchiului stâng în patru poziții. Verificarea headless acoperă reperele rigului, înălțimea gleznei, controalele combinate, semnul și continuitatea deformării pleoapei, pozițiile și normalele mesh-ului, invarianța la rotație și stabilitatea resortului la împărțirea pasului. Captura pleoapelor fixează cadrul animației, camera, lumina și intensitatea expresiei.

| Corp | Repaus | Flexie 90°, înainte | Flexie 90°, după |
| --- | ---: | ---: | ---: |
| Masculin | 90,4 cm² | 115,9 cm² | 102,5 cm² |
| Feminin | 82,3 cm² | 108,8 cm² | 95,4 cm² |

Corecția păstrează o parte din aria secțiunii la 30° și elimină expansiunea radială suplimentară la 90°. Secțiunea rămâne mai mare decât în repaus la flexie adâncă. Validarea volumului 3D și a contactului cu materialul la extreme cere secțiuni multiple, probe la ambele genunchiuri și măsurători ale intersecțiilor dintre piele și haine.

Pe Radeon RX 6750 XT, la 2560 × 1440 cu Forward+ și MSAA 4×, mediana valorilor p50 pentru 23 de cadre de test a fost 4,42 ms înainte, apoi 4,61 ms și 4,41 ms în două rulări. Mediana valorilor p95 a fost 4,53 ms înainte, apoi 4,74 ms și 4,50 ms. Numărul de primitive și apeluri de desenare a rămas identic în toate cadrele. Variația dintre rulări nu permite concluzia că randarea este mai rapidă.

Reperele antropometrice și convențiile de măsurare provin din NASA și ANSUR II. Rapoartele din test folosesc pivoții rigului ca aproximații. Validarea directă pe suprafețe capturate cere scanări compatibile și drepturi de utilizare. CAESAR oferă un reper pentru selecția unui set de date. Corecțiile existente folosesc interpolare după poziția scheletului și ținte coapte. [NASA Human Integration Design Handbook](https://www.nasa.gov/wp-content/uploads/2023/03/human-integration-design-handbook-revision-1.pdf) · [ANSUR II](https://www.openlab.psu.edu/ansur2/) · [CAESAR](https://biosciweb.umtri.umich.edu/CAESAR/) · [Pose Space Deformation](https://doi.org/10.1145/344779.344862)

### Limitele verificate în această iterație

| Sistem | Stare |
| --- | --- |
| Anatomie și variație | Două corpuri parametrice cu rig, proporții reglabile, corecții musculare și IK. Rămân de măsurat conservarea volumului pe regiuni, suprapunerile din combinații extreme și potrivirea pe scanări. |
| Piele și detalii | Albedo 2K, micro-normală 4K, rugozitate regională și patru deformări ale pielii declanșate de expresii. Scanarea individuală, UDIM și displacement din scanări rămân deschise. |
| Față și ochi | Deformări ARKit, clipit, urmărirea privirii, culoare de iris și reacție pupilară. Corneea refractivă și meniscul lacrimal geometric rămân deschise. |
| Animație facială | Expresii, respirație și articulație spectrală de la microfon. Recunoașterea fonemelor și coarticularea pe replici rămân deschise. |
| Păr, haine și fizică | Calibrare craniană, hartă de densitate CT, contact pe gât și umeri, separare a țesăturii față de corp la export, inerție și răspuns la vânt și apă. Contactul din joc folosește volume simplificate. Simularea completă a pânzei și validarea tuturor combinațiilor de proporții rămân deschise. |
| Iluminare | Studio HDR, reflexii de mediu, AgX și ocluzie în editor. Benchmarkul izolează costul avatarului și al studioului. |

În DN7C, **Esc → Vehicul și personaj → Aspectul personajului** deschide editorul. **Față** oferă reglaje de identitate și o probă a expresiilor ARKit. **Corp** schimbă modelul adult, înălțimea, proporțiile și țesutul adipos. **Păr** schimbă coafura, pigmentul și densitatea firelor vizibile pe antebrațe. **Culori** reglează tenul și hainele. Vederile din față, din trei sferturi și din profil folosesc aceeași previzualizare 3D. Trage cu mouse-ul pentru rotire și folosește rotița pentru zoom.

**Anatomie → Arată anatomia adultă** apropie camera de bazin și ascunde straturile vestimentare pe avatarul jucabil. Revenirea în altă filă restabilește ținuta de probă. **Salvează aspectul** aplică profilul și îl păstrează în `user://dn7c_appearance.tres`. **Înapoi** sau **Esc** abandonează modificările din previzualizare.

`character/default_appearance.tres` rămâne editabil în Inspector și oferă valorile folosite de butonul de resetare. Valorile geometrice merg de la −1 la +1, cu 0 ca formă neutră. Înălțimea implicită este de **1,80 m** pentru modelul masculin și de **1,70 m** pentru modelul feminin, cu un reglaj de ±16 cm. Capsula de coliziune de 1,94 m rămâne comună profilurilor. Salvările anterioare păstrează modelul masculin și primesc valorile implicite pentru câmpurile adăugate.

## Matricea controalelor

Fiecare linie leagă un câmp stabil al profilului de o regiune a modelului. `face_morphs.py` generează țintele faciale în Blender, în metri, din vecinătăți calibrate pe geometria personajului. Lățimea și lungimea feței sunt sincronizate cu părul. Dimensiunea și înclinarea ochilor au corecții pentru pleoapa închisă, calculate din țintele de expresie existente și aplicate proporțional cu clipitul. Lungimea brațelor și a picioarelor rămân câmpuri rezervate.

| Câmp | Control de deformare propus |
|---|---|
| `stature` | Scalare metrică uniformă, măsurată de la tălpi. |
| `shoulder_width` | Linie transversală între umeri, cu tranziție spre gât și brațe. |
| `torso_width` | Linie transversală în partea superioară a trunchiului. |
| `waist_width` | Linie transversală în jurul taliei. |
| `hip_width` | Linie transversală la bazin, cu tranziție spre coapse. |
| `body_fat` | Volum distribuit diferit pe abdomen, șolduri și coapse, cu aceleași deplasări pe piele și haine. |
| `arm_length`, `leg_length` | Câmpuri păstrate în resursă pentru compatibilitate. Modelele jucabile curente nu leagă ținte sau articulații la aceste câmpuri. |
| `muscle_definition` | Greutăți locale pentru volum pe trunchi, brațe și picioare. |
| `head_width` | Lățimea craniului și tâmplelor. |
| `face_length` | Lungimea feței și a craniului. |
| `jaw_width` | Deschiderea mandibulei spre stânga și dreapta. |
| `cheekbone_height` | Deplasarea verticală a pomeților. |
| `chin_projection` | Deplasarea bărbiei în adâncime. |
| `chin_width` | Lățimea bărbiei. |
| `eye_spacing` | Distanța între ochi și contururile pleoapelor. |
| `eye_size` | Zona ochilor, cu ajustarea coordonată a pleoapelor. |
| `eye_tilt` | Înclinarea ochilor, cu globul ocular și pleoapele deformate împreună. |
| `eyebrow_height` | Deplasarea verticală a sprâncenelor și tranziția spre pleoapa superioară. |
| `nose_width` | Lățimea aripilor nasului. |
| `nose_projection` | Adâncimea punții și a vârfului nasului. |
| `nose_bridge_depth` | Proiecția punții nasului. |
| `nose_tip_height` | Poziția verticală a vârfului nasului. |
| `mouth_width` | Distanța între colțurile gurii. |
| `mouth_height` | Poziția verticală a gurii. |
| `lip_volume` | Volumul buzelor în jurul conturului gurii. |
| `ear_size` | Dimensiunea urechilor în jurul punctelor de prindere. |
| `skin_tint`, `hair_tint` | Tenul și pigmentul firelor, în sRGB. |
| `body_model`, `hairstyle_id` | Model adult masculin sau feminin și coafură interschimbabilă. |
| `body_hair_density` | Fracția firelor păstrate din acoperirea geometrică a antebrațelor. |
| `anatomy_length`, `anatomy_width` | Deformări locale independente în vizualizarea anatomică adultă. |
| `jacket_tint`, `trousers_tint` | Culorile cămășii și pantalonilor. Numele de câmp din salvări se păstrează. |

Editorul și personajul din lume instanțiază aceeași scenă `walk_avatar.tscn`, care încarcă `player/adult_male.glb` sau `player/adult_female.glb`. Fiecare instanță are propriile materiale editabile. Camera din lume citește înălțimea din profil. Previzualizarea are propriul iluminat și renderizează cât editorul este vizibil.

La schimbarea direcției, personajul își rotește corpul progresiv. Trunchiul răspunde la accelerația longitudinală și laterală, iar cadența depinde de viteza măsurată și de înălțimea avatarului. `ground_foot_ik.gd` corectează genunchiul și glezna pe durata sprijinului, folosind coliziunile terenului și o ancoră locală pentru talpă. Corecția se estompează când piciorul pleacă în pas. Clipitul folosește țintele de expresie ale feței. Pentru accesul la vehicul, punctele de ședere și pragul au cote distincte pe model, iar traiectoria ridică picioarele mai mult la cabină înaltă.

## Traversare pe jos

`pedestrian_locomotion.gd` controlează accelerația, frânarea și rotația pe sol. Viteza țintă depinde de înclinarea terenului în direcția mersului. În aer, eliberarea comenzii păstrează impulsul orizontal. Controllerul transmite avatarului deplasarea efectivă față de sol după coliziune. La trecerea dintre mers și alergare, animația păstrează faza pasului folosind poziția maximă în față a piciorului stâng, măsurată în cele două clipuri Traveler.

Corecția IK eliberează treptat ancora unei tălpi când pasul se ridică sau se depărtează prea mult de ea, apoi caută un nou punct de sprijin. În viraje, diferența dintre orientarea corpului și deplasarea efectivă contribuie la înclinare, cu efect redus la viteze mici. Cele două reglaje sunt aproximări și necesită evaluare în mișcare pe pante și în joc.

**Spațiu** pornește un salt pe teren liber. În fața unui obstacol valid, aceeași tastă pornește o trecere peste un parapet sau o urcare pe o margine. Saltul are faze distincte pentru pregătire, urcare, cădere și aterizare. Animația aterizării se adaptează vitezei verticale de impact. Personajul păstrează o parte din impuls când se află în aer, iar camera amortizează schimbările de înălțime.

`balea_ledge_traversal.gd` verifică fața obstacolului, suprafața de prindere, lățimea sprijinului și traseul capsulei. Limita implicită de urcare este de 1,58 m pentru un personaj de 1,80 m. La parapetele sub 0,87 m, trecerea pe partea cealaltă cere un punct de aterizare stabil. Dacă o coliziune apare în timpul deplasării, controlul revine la cădere. Parapetele DN7C au o suprafață superioară de sprijin pentru pietoni, pe un strat propriu de coliziune.

`ledge_hand_ik.gd` corectează brațele după animație folosind pozițiile măsurate ale marginii. Contactul crește în timpul prinderii și scade înainte ca personajul să se ridice pe platformă. Auditul folosește obstacole cu geometrie cunoscută. [Modificatorii de schelet Godot](https://docs.godotengine.org/en/4.5/classes/class_skeletonmodifier3d.html)

```powershell
$godot = Join-Path $env:LOCALAPPDATA 'OpenGlobeToolchain/Godot-4.5.1/Godot_v4.5.1-stable_win64_console.exe'
& $godot --headless --path . --fixed-fps 120 --script res://native/transfagarasan/check_pedestrian_traversal.gd
```

## Înot

Personajul trece din mers în înot când apa depășește pragul de adâncime. Flotabilitatea și amortizarea verticală îl țin aproape de suprafață. **WASD** controlează direcția, **Shift** mărește viteza, **Ctrl** coboară și **Spațiu** urcă spre suprafață. Camera trece la ceața subacvatică atunci când intră în apă. Coliziunea cu terenul limitează scufundarea. În zona puțin adâncă, mersul preia controlul, iar personajul poate urca pe un prag de cel mult 26 cm dacă spațiul și sprijinul o permit. Aceeași probă de traversare verifică intrarea în apă, plutirea, contactul cu fundul, revenirea la suprafață și ieșirea pe mal.

## Modelele Traveler și sursele animațiilor

Geometria și materialele provin din **Male Adult 01** din Microsoft Rocketbox, prin exportul GLB al proiectului Avatar Studio. Reținem numai ținuta cu cămașă, pantalonii, pantofii, fața, mâinile și părul. Mersul și alergarea folosesc animații de captură a mișcării, iar săritura și urcarea folosesc animații făcute pentru OpenGlobe. Licența MIT însoțește modelul. [Microsoft Rocketbox](https://github.com/microsoft/Microsoft-Rocketbox) · [Exportul Avatar Studio](https://github.com/memoriesrohit/avatar-studio/tree/2fd9ec82fbe1613d40ae38aadcca3f410725f740) · [Licență](player/LICENSE-Microsoft-Rocketbox.md)

Scriptul Blender subdivide fața, mâinile, hainele și încălțămintea, împreună cu fiecare țintă de deformare. Plutirea pe loc și înotul folosesc două bucle originale. Cele trei coafuri noi au între 2.500 și 3.600 de fire geometrice, generate pe suprafața scalpului. Shaderul urmărește tangenta fiecărui fir pentru reflexia direcțională. Un strat de bază păstrează silueta la distanță, iar coafura **Clasic** folosește atlasul original. Părul corporal păstrează greutățile scheletului la rădăcină. Pielea combină texturile inițiale, o hartă de microrelief pentru pori și dispersia sub suprafață în Vulkan Forward+. [Materialele Godot](https://docs.godotengine.org/en/4.5/classes/class_basematerial3d.html)

Pentru regenerare, folosește Blender 4.5 cu `ethan_casual.glb` din Avatar Studio și `m_run_neutral_01.max.fbx` din Rocketbox. Scriptul elimină ținutele suplimentare, adaugă țintele de proporții, adaptează alergarea la același schelet și exportă animațiile de deplasare și traversare. [GLB sursă](https://github.com/memoriesrohit/avatar-studio/blob/2fd9ec82fbe1613d40ae38aadcca3f410725f740/models/ethan_casual.glb) · [Alergare, FBX](https://github.com/microsoft/Microsoft-Rocketbox/blob/0943055db6ec570bcef9f2c8b41c9e5467c808f9/Assets/Animations/all_animations_max_motextr_xy/m_run_neutral_01.max.fbx)

```powershell
& $blender --background --factory-startup --python-exit-code 1 --python character/prepare_player_asset.py -- $avatarGlb $runFbx character/player/traveler.glb
& $blender --background --factory-startup --python-exit-code 1 --python character/prepare_player_asset.py -- $hannahGlb $runFbx character/player/traveler_feminine.glb feminine
```

Varianta feminină pornește de la `hannah_casual.glb` din același export Avatar Studio. Tricoul arată mai mult din firele de pe antebrațe. [Sursa modelului feminin](https://github.com/memoriesrohit/avatar-studio/blob/2fd9ec82fbe1613d40ae38aadcca3f410725f740/models/hannah_casual.glb)

### Sursele previzualizării anatomice

`prepare_anatomy_preview.py` exportă două mesh-uri regionale din baza MakeHuman hm08 și țintele adulte MakeHuman, fixate la revizia `a8bc2d54ff0ac92e78ff71431b1023eda42bf482`. Modelul masculin folosește atașamentul **man genital** publicat de ukiyoe, iar modelul feminin folosește topologia **Female generic with simplified genitals (fixed)** publicată de spamrakuen și două ținte publicate de frankyaye. Activele selectate sunt distribuite CC0. [Licența MakeHuman](https://www.makehumancommunity.org/about/license.html) · [Catalogul de active CC0](https://files.makehumancommunity.org/sites/default/files/assets.json)

În folderul sursă, numește geometria și maparea din intrarea 3223 `man_attachment.obj` și `man_attachment.mhclo`. Folosește `female.obj` și `female.proxy` pentru intrarea 3396, iar țintele 41 și 42 devin `female_width.target` și `female_length.target`. Copiază `base.obj` din `3dobjs`. Din `macrodetails`, folosește țintele adulte africane, asiatice și caucaziene sub forma `<populație>-<male|female>.target`, iar țintele `universal-<male|female>-young-averagemuscle-{minweight,maxweight}.target` sub forma `<male|female>-{lean,heavy}.target`. Scriptul combină cele trei forme adulte și folosește țintele de greutate pentru reglajul siluetei.

```powershell
& $blender --background --factory-startup --python-exit-code 1 --python character/prepare_anatomy_preview.py -- $sourceDir character/player/anatomy_male.glb male
& $blender --background --factory-startup --python-exit-code 1 --python character/prepare_anatomy_preview.py -- $sourceDir character/player/anatomy_female.glb female
```

### Păr capturat și microrelief măsurat

Previzualizarea locală folosește **Pixie** pentru modelul masculin și **Bob** pentru modelul feminin din CT2Hair, de Yuefan Shen și colaboratorii. Firele provin din tomografia unor peruci fizice. Scriptul eșantionează firele, adaptează rădăcinile la scalp și exportă benzi subțiri orientate de-a lungul lor. Lipirea la osul capului păstrează orientarea în timpul animațiilor. Fișierele adaptate se încarcă din `user://captured-grooms/`. Licența sursei este [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/). [CT2Hair și arhiva 3D hair models](https://github.com/facebookresearch/CT2Hair#data)

```powershell
& $blender --background --python-exit-code 1 --python character/prepare_captured_hair.py -- character/player/adult_male.glb $pixieBin "$groomDir/adult-pixie-fit.glb" masculine
& $blender --background --python-exit-code 1 --python character/prepare_captured_hair.py -- character/player/adult_female.glb $bobBin "$groomDir/adult-bob-fit.glb" feminine
```

Hărțile `skin_cheek_measured.png` și `skin_forehead_measured.png` sunt decupaje centrate din măsurătorile `cheek-left.bmp` și `forehead-edge.bmp`, redimensionate și oglindite pentru repetare. Canalele X și Y se inversează la oglindirea normalei. Sursa este Haro, Guenter și Essa, *Real-time, Photo-realistic, Physically Based Rendering of Fine Scale Human Skin Structure*, Eurographics Workshop on Rendering 2001. [Articolul](https://diglib.eg.org/bitstreams/5658c439-0cd3-490f-8b0d-33d74d00d1e1/download) · [Datele și permisiunea autorilor](https://www.antonioharo.com/skin/skin-data.html)
