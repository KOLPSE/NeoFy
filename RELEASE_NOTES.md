## Features

- El motor alternativo precarga las dos siguientes canciones y prepara la próxima antes de que acabe la actual para enlazar sin esperas.

## Fixes

- En Linux, la música deja de entrecortarse: el motor alternativo descarga el audio en segundo plano con búfer dedicado para PipeWire/PulseAudio, y librespot usa un búfer explícito más estable.
- Las canciones tardan menos en empezar a sonar: el motor alternativo arranca en cuanto llegan los primeros datos, prioriza IPv4 cuando IPv6 tarda y recuerda qué fuente de audio funciona en la sesión.
- Pausar, buscar en la barra o cambiar de canción limpia al instante el audio pendiente y cancela las cargas anteriores.
