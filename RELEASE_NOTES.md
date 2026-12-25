## Features

- Sin Premium, NeoFy puede reproducir con YouTube dentro de la app. Si YouTube pregunta por las cookies o pide iniciar sesión, se abre una ventana de NeoFy y la canción empieza sola al terminar. Ya no hace falta pasar por el navegador.
- En Ajustes puedes iniciar sesión en YouTube o borrar esa sesión. Solo es necesario si YouTube lo pide.

## Fixes

- El aviso «confirma que no eres un bot» ya no deja NeoFy sin audio.
- En Windows, la biblioteca conectada sin Premium dejaba de cargar al cabo de una hora. Ahora la sesión se renueva sola y NeoFy recupera las que ya estaban guardadas, sin volver a iniciar sesión.

En Linux, la reproducción con YouTube necesita `gst-plugins-good`, `gst-plugins-bad` y `gst-libav`. En Windows, esta Preview no se ha probado todavía con sonido real: si algo falla, cuéntanoslo.
