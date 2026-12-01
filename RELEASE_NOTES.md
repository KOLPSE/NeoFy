## Features

- Retirada la sección de envío de reportes a **NeoReport** en **Ajustes → Soporte** para simplificar el panel de ajustes y reducir dependencias.

## Fixes

- Eliminada la dependencia `flutter_secure_storage` y los requisitos de clave de compilación de NeoReport en los scripts de empaquetado de Windows y Linux.
- Evitadas reconstrucciones innecesarias del panel de Ajustes al cambiar de canción al retirar el seguimiento de la pista para reportes.
