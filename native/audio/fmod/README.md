# FMOD Studio

`VehicleAudioFrame` este instantaneul trimis de joc către audio. FMOD consumă ultimul instantaneu disponibil și interpolează poziția între actualizări. Parametrii țintă sunt RPM, sarcina motorului, treapta, alunecarea pneului și umezeala. Impacturile folosesc evenimente separate, deduplicate după ID și pasul fizic.

Integrarea folosește un singur Studio System, cu bank-uri pentru vehicul și ambianța sectorului. Încarcă bank-urile la tranziția de sector și configurează vocile după distanță. Niciun apel către FMOD în bucla Chrono. Contractul este prezent. SDK-ul, bank-urile și redarea rămân de conectat. SDK-ul se păstrează în afara surselor proiectului. [FMOD Studio API](https://www.fmod.com/docs/api/studio-api-getting-started.html) · [Licențiere pentru distribuție](https://www.fmod.com/licensing)
