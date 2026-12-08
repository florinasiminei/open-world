# Newton Physics · laborator extern

Newton folosește NVIDIA Warp. Backendul GPU oficial folosește CUDA și necesită GPU NVIDIA. Configurația Windows cu RX 6750 XT nu îl poate folosi ca accelerator oficial. Nu există dependență Newton în executabilul OpenGlobe.

Punctul de integrare este un proces offline care citește scena OpenUSD și aceleași scenarii de test. Compară poziții, viteze, forțe și timpi per pas cu rulările CPU. Rezultatul este un raport de validare. Proba Newton rămâne de implementat și se va măsura pe un sistem compatibil. [Compatibilitate Newton și Warp](https://newton-physics.github.io/newton/stable/guide/compatibility.html)
