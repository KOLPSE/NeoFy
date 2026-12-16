/// Diccionario curado de traducciones de interfaz para evitar traducciones
/// literales fuera de contexto (p. ej. "Cola" -> "Tail", "Letra" -> "Letter",
/// "Claro" -> "Of course", "Reproducir" -> "Reproduce").
String? buscarTraduccionUiFijada(String idioma, String texto) {
  final exacto = _diccionarioPorIdioma[idioma]?[texto];
  if (exacto != null) return exacto;
  return _traducirPatron(idioma, texto);
}

const Map<String, Map<String, String>> _diccionarioPorIdioma = {
  'en': {
    // Navegación y secciones principales
    'Inicio': 'Home',
    'Buscar': 'Search',
    'Biblioteca': 'Library',
    'Cola': 'Queue',
    'Abrir cola': 'Open queue',
    'Añadir a la cola': 'Add to queue',
    'Añadida a la cola': 'Added to queue',
    'La cola está vacía.': 'Queue is empty.',
    'Pódcast': 'Podcast',
    'Pódcasts': 'Podcasts',
    'Canciones que te gustan': 'Liked Songs',
    'Artistas seguidos': 'Followed Artists',
    'TUS ARTISTAS SEGUIDOS': 'FOLLOWED ARTISTS',
    'Playlists': 'Playlists',
    'TUS PLAYLISTS': 'YOUR PLAYLISTS',
    'Playlist': 'Playlist',
    'Lista de reproducción': 'Playlist',
    'Crear': 'Create',
    'Crear playlist o carpeta': 'Create playlist or folder',
    'Volver al contenido': 'Back to content',

    // Reproducción y barra de estado
    'Reproducir': 'Play',
    'Reproducir aquí': 'Play here',
    'Reproduciendo': 'Now Playing',
    'Reproducción Actual': 'Now Playing',
    'Nada sonando': 'Nothing playing',
    'SONANDO AHORA': 'NOW PLAYING',
    'A continuación': 'Next up',
    'A CONTINUACIÓN': 'NEXT UP',
    'A continuación en la cola': 'Next in queue',
    'Recientes': 'Recently played',
    'Aún no hay escuchas recientes.': 'No recently played tracks yet.',
    'Última escucha': 'Recently played',
    'Aleatorio': 'Shuffle',
    'Reproduce una canción para ver sus detalles.':
        'Play a song to see its details.',

    // Letra y sincronización
    'Letra': 'Lyrics',
    'Seguir letra': 'Follow lyrics',
    'Vista previa de la letra': 'Lyrics preview',
    'Vista de reproducción actual': 'Now Playing view',
    'Conectar a un dispositivo': 'Connect to a device',
    'Dispositivos disponibles': 'Available devices',
    'Sin dispositivos activos': 'No active devices found',
    'Buscando dispositivos…': 'Searching for devices…',
    'Activo': 'Active',
    'Pantalla completa': 'Full screen',
    'Salir de pantalla completa': 'Exit full screen',
    'Alternar tiempo restante': 'Toggle remaining time',
    'Mostrar Reproducción Actual': 'Show Now Playing',
    'Ocultar Reproducción Actual': 'Hide Now Playing',
    'Por letras': 'By lines',
    'Por palabras': 'By words',
    'Pista instrumental': 'Instrumental track',
    'La letra sincronizada es de otra versión y no se usa.': 'The synced lyrics are from another version and are not used.',
    'No hay letra disponible en LRCLIB.': 'No lyrics available on LRCLIB.',
    'No se pudo conectar con LRCLIB.': 'Could not connect to LRCLIB.',
    'No se pudo guardar la sincronización.': 'Could not save lyrics sync.',
    'Resaltado': 'Highlight',
    'Sincronización de esta canción': 'Lyrics sync for this track',
    'Sincronizar con voz': 'Sync with voice',

    // Artistas, álbumes, pódcasts y seguimiento
    'Seguir': 'Follow',
    'Siguiendo': 'Following',
    'Créditos': 'Credits',
    'Ver créditos': 'Show credits',
    'De gira': 'On tour',
    'Información sobre el artista': 'About the artist',
    'Ir al artista': 'Go to artist',
    'Ir al álbum': 'Go to album',
    'Ir a radio de la canción': 'Go to song radio',
    'Inicia sesión de nuevo para sincronizar tus artistas seguidos.':
        'Log in again to sync your followed artists.',
    'Los artistas que sigas en Spotify aparecerán aquí.':
        'Artists you follow on Spotify will appear here.',
    'No se pudieron cargar tus artistas seguidos.':
        'Could not load your followed artists.',
    'Canciones más escuchadas': 'Popular',
    'Singles y EPs': 'Singles & EPs',
    'Destacado en': 'Appears on',
    'Puede que también te guste': 'Fans also like',
    'Este artista no tiene canciones que enseñar.':
        'This artist has no songs to display.',
    'Sin canciones que enseñar aquí.': 'No songs to display here.',
    'Este disco no tiene canciones que enseñar.':
        'This album has no songs to display.',
    'Episodios': 'Episodes',
    'Más episodios': 'More episodes',
    'No hay episodios disponibles.': 'No episodes available.',
    'Abrir episodio en Spotify': 'Open episode in Spotify',
    'No se pudo abrir el episodio en Spotify.':
        'Could not open episode in Spotify.',

    // Inicio y búsqueda
    'Vuelve a escuchar': 'Jump back in',
    'Hecho para ti': 'Made for you',
    'Canciones de tus artistas top que no has escuchado hace poco':
        'Songs by your top artists you haven’t played recently',
    'Tus artistas': 'Your artists',
    'Novedades': 'New releases',
    'Lo último publicado en Spotify': 'Latest releases on Spotify',
    'Lo que más escuchas': 'Your top tracks',
    'De las últimas semanas': 'From the last few weeks',
    'Todavía no hay historial que enseñar. Pon algo de música y vuelve por aquí.':
        'No listening history yet. Play some music and check back here.',
    'Todo': 'All',
    'Artistas': 'Artists',
    'Canciones': 'Songs',
    'Más escuchadas': 'Top tracks',
    'Lo más escuchado en tu idioma': 'Top tracks in your region',
    'Ver más resultados': 'Show more results',
    'Buscando…': 'Searching…',
    'Sin resultados.': 'No results.',
    'Escribe para buscar en NeoFy.': 'Type to search in NeoFy.',

    // Listas, carpetas y acciones de pista
    'Añadir a lista': 'Add to playlist',
    'Añadir a una playlist': 'Add to a playlist',
    'Quitar de esta playlist': 'Remove from this playlist',
    'Quitar de tu biblioteca': 'Remove from your library',
    'Guardar en Canciones que te gustan': 'Save to Liked Songs',
    'Eliminar de Canciones que te gustan': 'Remove from Liked Songs',
    'No hay playlists cargadas.': 'No playlists loaded.',
    'Mover a carpeta': 'Move to folder',
    'Mover a carpeta...': 'Move to folder...',
    'Fuera de cualquier carpeta': 'Outside any folder',
    'Nueva carpeta': 'New folder',
    'Nombre de la carpeta': 'Folder name',
    'Mi carpeta': 'My folder',
    'Renombrar carpeta': 'Rename folder',
    'Eliminar carpeta': 'Delete folder',
    'Nueva playlist': 'New playlist',
    'Renombrar': 'Rename',
    'Quitar': 'Remove',
    'Canción': 'Track',
    'Título': 'Title',
    'Cargando…': 'Loading…',
    'Álbum': 'Album',
    'Álbumes': 'Albums',
    'Duración': 'Duration',
    'Compartir': 'Share',
    'Copiar enlace de Spotify': 'Copy Spotify link',
    'Copiar título y artista': 'Copy title and artist',
    'Abrir en Spotify': 'Open in Spotify',

    // Temporizador
    'Temporizador de apagado': 'Sleep timer',
    'Desactivar temporizador': 'Turn off timer',
    'Al final de la canción': 'End of track',

    // Ajustes, temas, idioma y soporte
    'Ajustes': 'Settings',
    'Apariencia e idioma': 'Appearance & language',
    'Temas': 'Themes',
    'Tema': 'Theme',
    'Automático': 'Automatic',
    'Claro': 'Light',
    'Oscuro': 'Dark',
    'Elige entre NeoFy Claro, NeoFy Nocturno o seguir la apariencia del sistema.':
        'Choose between NeoFy Light, NeoFy Dark, or match your system appearance.',
    'Menús dentro del elemento': 'Inline menus',
    'Los menús se despliegan ocupando el hueco del propio elemento en vez de flotar encima.':
        'Menus expand inside the item row instead of floating over it.',
    'Idioma': 'Language',
    'Idioma de Spotify': 'Spotify language',
    'Buscar idioma o código (es_ES, en_US…)':
        'Search language or code (es_ES, en_US…)',
    'Formato de la API de Spotify: idioma_PAÍS. Si no hay traducción, Spotify responde en inglés americano.':
        'Spotify API format: language_COUNTRY. If unavailable, Spotify falls back to US English.',
    'Audio': 'Audio',
    'Calidad de streaming': 'Streaming quality',
    'Si deja de escucharse, vuelve a abrir la salida.':
        'If audio stops playing, reopen the audio output.',
    'Reabriendo la salida…': 'Reopening audio output…',
    'Modo rendimiento': 'Performance mode',
    'Elimina las portadas por cuadrados de color':
        'Replaces cover art with solid color tiles',
    'Rich Presence': 'Rich Presence',
    'Muestra en tu perfil de Discord la canción que estás escuchando.':
        'Displays the song you are listening to on your Discord profile.',
    'Client ID de Discord': 'Discord Client ID',
    'Pega aquí el Client ID de tu aplicación':
        'Paste your application Client ID here',
    'Crea una app en el Discord Developer Portal con un asset llamado "logo"':
        'Create an app in the Discord Developer Portal with an asset named "logo"',
    'Rama de actualizaciones': 'Update channel',
    'Estable': 'Stable',
    'Las novedades llegan primero a Preview y después a Estable. Puedes cambiar en cualquier momento.':
        'New features land in Preview first and then in Stable. You can switch at any time.',
    'Sin versiones preview más recientes': 'No newer preview releases',
    'Estás al día': 'You are up to date',
    'Instalando; NeoFy se reiniciará': 'Installing; NeoFy will restart',
    'No se pudo comprobar': 'Could not check for updates',
    'Comprobar si hay novedades': 'Check for updates',
    'Soporte': 'Support',

    // Cuenta, permisos y login
    'Cuenta': 'Account',
    'Cuenta conectada': 'Connected account',
    'Cuenta de Spotify': 'Spotify account',
    'Sesión conectada': 'Signed in',
    'Cerrar sesión': 'Log out',
    'Iniciar sesión': 'Log in',
    'Volver a iniciar sesión': 'Log in again',
    'Salir': 'Log out',
    'Conectar con Spotify': 'Connect to Spotify',
    'Gestionar cuenta en Spotify': 'Manage Spotify account',
    'Enlazar tu cuenta': 'Link your account',
    'Tu app de Spotify': 'Your Spotify app',
    'Abrir el panel': 'Open dashboard',
    'Guardar y continuar': 'Save and continue',
    'Olvidar el Client ID guardado': 'Forget saved Client ID',
    'Esperando al navegador…': 'Waiting for browser…',
    'Iniciar sesión con Spotify': 'Log in with Spotify',
    'Solo la primera vez pide enlazar dos veces.':
        'Only the first time requires linking twice.',
    'Guarda el Client ID antes de continuar.':
        'Save your Client ID before continuing.',
    'Hace falta una cuenta Spotify Premium: es la propia API la que exige Premium para controlar la reproducción.':
        'A Spotify Premium account is required: Spotify’s Web API restricts playback control to Premium.',
    'Toda tu música de Spotify en un cliente nativo y optimizado para el día a día sin perder funciones por el camino':
        'All your Spotify music in a native client optimized for everyday listening without sacrificing features',
    'Por cómo funciona Spotify, cada usuario necesita crear su propia app y autorizarla: NeoFy no viene configurada. No te preocupes, es rápido y solo hay que hacerlo una vez.':
        'Due to how Spotify works, each user needs to create and authorize their own app—NeoFy does not ship preconfigured. Don’t worry, it’s quick and only needed once.',
    'Crea una app en el panel de Spotify y marca «Web API».':
        'Create an app in the Spotify Dashboard and check “Web API”.',
    'Pon este Redirect URI, exactamente así: 127.0.0.1.':
        'Set this exact Redirect URI: 127.0.0.1.',
    'Copia el Client ID de tu app y pégalo aquí.':
        'Copy your app’s Client ID and paste it here.',
    'Falta un permiso para la portada': 'Missing permission for Home',
    'Hace falta un permiso más': 'One more permission is needed',
    'Para ver tus canciones guardadas necesitas dar el permiso «user-library-read».\n\nSolo tienes que volver a iniciar sesión en Spotify. No perderás nada.':
        'To view your saved songs, you need to grant the “user-library-read” permission.\n\nJust log in to Spotify again. You won’t lose anything.',
    'Tu sesión se inició sin permiso para seguir artistas en Spotify. Hay que volver a pasar por Spotify otra vez.':
        'Your session doesn’t have permission to follow artists on Spotify. Please sign in with Spotify again.',
    'Tu sesión se inició sin permiso para editar favoritos. Hay que volver a pasar por Spotify otra vez.':
        'Your session doesn’t have permission to edit your library. Please sign in with Spotify again.',
    'Tu sesión se inició sin permiso para editar tus playlists. Hay que volver a pasar por Spotify otra vez.':
        'Your session doesn’t have permission to edit your playlists. Please sign in with Spotify again.',

    // Botones genéricos
    'Cancelar': 'Cancel',
    'Confirmar': 'Confirm',
    'Guardar': 'Save',
    'Cerrar': 'Close',
    'Reintentar': 'Retry',
    'Cambiar': 'Change',
    'Copiar': 'Copy',
    'Copiado': 'Copied',
    'Pegar': 'Paste',
    '¿Solo tienes Spotify Free?': 'Only have Spotify Free?',
    'Para reproducir con tu cuenta Premium, Spotify pide una app propia. Se crea una sola vez.': 'To play with your Premium account, Spotify requires your own app. You only create it once.',
    'Crea una app en el panel de Spotify': 'Create an app in the Spotify dashboard',
    'Pulsa «Create app» y marca «Web API». El nombre y la descripción dan igual.': 'Press “Create app” and tick “Web API”. The name and description don\'t matter.',
    'Añade este Redirect URI': 'Add this Redirect URI',
    'Pégalo tal cual, con 127.0.0.1: Spotify ya no acepta «localhost».': 'Paste it exactly as is, with 127.0.0.1: Spotify no longer accepts “localhost”.',
    'Copia el Client ID': 'Copy the Client ID',
    'Está en «Settings», arriba del todo. No copies el Client Secret.': 'It\'s under “Settings”, right at the top. Don\'t copy the Client Secret.',
    'Pega aquí tu Client ID': 'Paste your Client ID here',
    'Un Client ID son 32 caracteres, solo números y letras de la A a la F. Revisa que lo hayas copiado entero.': 'A Client ID is 32 characters, only digits and letters from A to F. Check that you copied all of it.',
    'Comprobando con Spotify…': 'Checking with Spotify…',
    'Spotify reconoce esta app.': 'Spotify recognises this app.',
    'Spotify no conoce este Client ID. Cópialo de nuevo desde tu app.': 'Spotify doesn\'t know this Client ID. Copy it again from your app.',
    'No se pudo comprobar ahora. Puedes continuar: se verificará al iniciar sesión.': 'Couldn\'t check right now. You can continue: it will be verified when you sign in.',
    'Restablecer': 'Reset',
    // Cuenta y avisos del modo Free
    'Spotify Free': 'Spotify Free',
    'Spotify Premium': 'Spotify Premium',
    'Plan no disponible desde la API de Spotify': 'Plan not available from the Spotify API',
    'Spotify no permite ver las canciones de este álbum (límite de Modo Desarrollo).':
        'Spotify does not allow viewing this album\'s tracks (Development Mode limit).',
    'Enlace copiado al portapapeles': 'Link copied to clipboard',
    'Restablecer orden': 'Reset order',
    'Actualizar': 'Update',
    'Instalar': 'Install',
    'Reiniciar': 'Restart',
    'La reproducción en NeoFy requiere Spotify Premium.':
        'Playback in NeoFy requires Spotify Premium.',
    'Transiciones entre canciones': 'Track transitions',
    'Se aplican al reproducir en el dispositivo NeoFy.':
        'Applies when playing on the NeoFy device.',
    'Desactivado': 'Off',
    'AutoMix ajusta la mezcla al ritmo de las canciones y usa Crossfade cuando el ritmo no coincide.':
        'AutoMix aligns the mix to song beats and uses crossfade when the tempos differ.',
    'Duración de Crossfade': 'Crossfade duration',
    'Duración de respaldo': 'Fallback duration',
    'No se pudieron aplicar las transiciones.': 'Could not apply track transitions.',
    'Mostrar todos': 'Show all',
    'Mostrar menos': 'Show less',
    'Pantalla completa (F11)': 'Full screen (F11)',
    'Mostrar letra': 'Show lyrics',
    'Ocultar letra': 'Hide lyrics',
    'Atajos de teclado': 'Keyboard shortcuts',
    'Explorar': 'Browse',
    'Explorar categorías': 'Browse categories',
    'Búsquedas recientes': 'Recent searches',
    'Borrar todo': 'Clear all',
    'Resultado principal': 'Top result',
    'Discografía': 'Discography',
    'Lanzamientos populares': 'Popular releases',
    'Ver más': 'See more',
    'Populares': 'Popular',
    'Siguiente en la cola': 'Next in queue',
    'Ordenar por': 'Sort by',
    'Ver como': 'View as',
    'Fijar en Biblioteca': 'Pin to Library',
    'Desfijar de Biblioteca': 'Unpin from Library',
    'Fijado': 'Pinned',
    'Lista': 'List',
    'Compacta': 'Compact',
    'Cuadrícula': 'Grid',
    'Alfabético': 'Alphabetical',
    'Creador': 'Creator',
    'Buscar en esta lista': 'Find in playlist',
    'Borrar filtro': 'Clear filter',
    'Buscar en tu biblioteca': 'Search in your library',
    'Abrir Canciones que te gustan': 'Open Liked Songs',
    'Música': 'Music',
    // Modo Free (claves de login previas arriba)
    'Para cuentas Spotify Free puedes entrar directamente sin Client ID.':
        'For Spotify Free accounts you can log in directly without a Client ID.',
    'Entrar con Spotify Free (sin Client ID)':
        'Log in with Spotify Free (no Client ID)',
    'Con Spotify Premium se usa reproducción oficial directa; con Spotify Free, NeoFy conserva tu biblioteca y reproduce tus pistas.':
        'With Spotify Premium, playback uses direct official streaming. With Spotify Free, NeoFy keeps your library and plays your tracks.',
    '32 caracteres, letras y números': '32 characters, letters and numbers',
    'Tu suscripción Premium ha finalizado · Reproduciendo en modo Free':
        'Your Premium subscription has ended · Playing in Free mode',
    'Conectar sesión web': 'Connect web session',
    'Conectando…': 'Connecting…',
    'Conecta la sesión web para tu biblioteca Free':
        'Connect the web session for your Free library',
    'Spotify limita esta lectura en cuentas Free. Conecta la sesión web una vez para cargar tus listas, Me gusta e Inicio.':
        'Spotify limits this request on Free accounts. Connect the web session once to load your playlists, Liked Songs, and Home.',
    'Tu cuenta usa modo Free con acceso limitado. Conecta la sesión web una vez para ver tus listas y actividad.':
        'Your account is using Free mode with limited access. Connect the web session once to load your playlists and activity.',
  },
  'fr': {
    'Inicio': 'Accueil',
    'Buscar': 'Rechercher',
    'Biblioteca': 'Bibliothèque',
    'Cola': 'File d’attente',
    'Abrir cola': 'Ouvrir la file d’attente',
    'Añadir a la cola': 'Ajouter à la file d’attente',
    'Añadida a la cola': 'Ajouté à la file d’attente',
    'La cola está vacía.': 'La file d’attente est vide.',
    'Letra': 'Paroles',
    'Seguir letra': 'Suivre les paroles',
    'Vista previa de la letra': 'Aperçu des paroles',
    'Por letras': 'Par ligne',
    'Por palabras': 'Mot à mot',
    'Pista instrumental': 'Titre instrumental',
    'La letra sincronizada es de otra versión y no se usa.': 'Les paroles synchronisées viennent d\'une autre version et ne sont pas utilisées.',
    'Reproducir': 'Lecture',
    'Reproducir aquí': 'Lire ici',
    'Reproduciendo': 'Lecture en cours',
    'Reproducción Actual': 'Lecture en cours',
    'Nada sonando': 'Aucune lecture en cours',
    'SONANDO AHORA': 'EN COURS DE LECTURE',
    'A continuación': 'À suivre',
    'A CONTINUACIÓN': 'À SUIVRE',
    'A continuación en la cola': 'À suivre dans la file d’attente',
    'Recientes': 'Écoutes récentes',
    'Última escucha': 'Écouté récemment',
    'Aleatorio': 'Aléatoire',
    'Canciones que te gustan': 'Titres likés',
    'Artistas seguidos': 'Artistes suivis',
    'TUS ARTISTAS SEGUIDOS': 'ARTISTES SUIVIS',
    'Playlists': 'Playlists',
    'TUS PLAYLISTS': 'VOS PLAYLISTS',
    'Seguir': 'Suivre',
    'Siguiendo': 'Abonné',
    'Tema': 'Thème',
    'Temas': 'Thèmes',
    'Automático': 'Automatique',
    'Claro': 'Clair',
    'Oscuro': 'Sombre',
    'Ajustes': 'Paramètres',
    'Apariencia e idioma': 'Apparence et langue',
    'Cuenta': 'Compte',
    'Cuenta conectada': 'Compte connecté',
    'Cuenta de Spotify': 'Compte Spotify',
    'Sesión conectada': 'Connecté',
    'Cerrar sesión': 'Déconnexion',
    'Iniciar sesión': 'Connexion',
    'Volver a iniciar sesión': 'Se reconnecter',
    'Salir': 'Déconnexion',
    'Temporizador de apagado': 'Minuteur de veille',
    'Desactivar temporizador': 'Désactiver le minuteur',
    'Al final de la canción': 'À la fin du titre',
    'Modo rendimiento': 'Mode performance',
    'Calidad de streaming': 'Qualité de streaming',
    'Rama de actualizaciones': 'Canal de mise à jour',
    'Estable': 'Stable',
    'Menús dentro del elemento': 'Menus intégrés',
    'Créditos': 'Crédits',
    'Ver créditos': 'Afficher les crédits',
    'De gira': 'En tournée',
    'Información sobre el artista': 'À propos de l’artiste',
    'Ir al artista': 'Aller à l’artiste',
    'Ir al álbum': 'Aller à l’album',
    'Ir a radio de la canción': 'Aller à la radio du titre',
    'Añadir a lista': 'Ajouter à la playlist',
    'Añadir a una playlist': 'Ajouter à une playlist',
    'Mover a carpeta': 'Déplacer vers un dossier',
    'Nueva carpeta': 'Nouveau dossier',
    'Nueva playlist': 'Nouvelle playlist',
    'Cancelar': 'Annuler',
    'Confirmar': 'Confirmer',
    'Guardar': 'Enregistrer',
    'Cerrar': 'Fermer',
    'Reintentar': 'Réessayer',
    'Cambiar': 'Changer',
    'Copiar': 'Copier',
    'Copiado': 'Copié',
    'Pegar': 'Coller',
    '¿Solo tienes Spotify Free?': 'Vous n\'avez que Spotify Free ?',
    'Para reproducir con tu cuenta Premium, Spotify pide una app propia. Se crea una sola vez.': 'Pour lire avec votre compte Premium, Spotify exige votre propre application. On ne la crée qu\'une fois.',
    'Crea una app en el panel de Spotify': 'Créez une application dans le tableau de bord Spotify',
    'Pulsa «Create app» y marca «Web API». El nombre y la descripción dan igual.': 'Cliquez sur « Create app » et cochez « Web API ». Le nom et la description n\'ont pas d\'importance.',
    'Añade este Redirect URI': 'Ajoutez ce Redirect URI',
    'Pégalo tal cual, con 127.0.0.1: Spotify ya no acepta «localhost».': 'Collez-le tel quel, avec 127.0.0.1 : Spotify n\'accepte plus « localhost ».',
    'Copia el Client ID': 'Copiez le Client ID',
    'Está en «Settings», arriba del todo. No copies el Client Secret.': 'Il se trouve dans « Settings », tout en haut. Ne copiez pas le Client Secret.',
    'Pega aquí tu Client ID': 'Collez votre Client ID ici',
    'Un Client ID son 32 caracteres, solo números y letras de la A a la F. Revisa que lo hayas copiado entero.': 'Un Client ID fait 32 caractères, uniquement des chiffres et des lettres de A à F. Vérifiez que vous l\'avez copié en entier.',
    'Comprobando con Spotify…': 'Vérification auprès de Spotify…',
    'Spotify reconoce esta app.': 'Spotify reconnaît cette application.',
    'Spotify no conoce este Client ID. Cópialo de nuevo desde tu app.': 'Spotify ne connaît pas ce Client ID. Copiez-le à nouveau depuis votre application.',
    'No se pudo comprobar ahora. Puedes continuar: se verificará al iniciar sesión.': 'Vérification impossible pour l\'instant. Vous pouvez continuer : elle se fera à la connexion.',
    'Restablecer': 'Réinitialiser',
    // Cuenta y avisos del modo Free
    'Spotify Free': 'Spotify Free',
    'Spotify Premium': 'Spotify Premium',
    'Plan no disponible desde la API de Spotify': 'Offre indisponible via l’API de Spotify',
    'Spotify no permite ver las canciones de este álbum (límite de Modo Desarrollo).':
        'Spotify n’autorise pas l’affichage des titres de cet album (limite du mode développement).',
    'Enlace copiado al portapapeles': 'Lien copié dans le presse-papiers',
    'Restablecer orden': 'Réinitialiser l’ordre',
    'Actualizar': 'Mettre à jour',
    'Instalar': 'Installer',
    'Reiniciar': 'Redémarrer',
    'Mostrar todos': 'Tout afficher',
    'Mostrar menos': 'Afficher moins',
    'Canción': 'Titre',
    'Título': 'Titre',
    'Cargando…': 'Chargement…',
    'Álbum': 'Album',
    'Duración': 'Durée',
    'Buscar en esta lista': 'Rechercher dans cette playlist',
    'Borrar filtro': 'Effacer le filtre',
    'Iniciar sesión con Spotify': 'Se connecter avec Spotify',
    'Esperando al navegador…': 'En attente du navigateur…',
    'Solo la primera vez pide enlazar dos veces.':
        'Seule la première connexion demande de lier deux fois.',
    'Para cuentas Spotify Free puedes entrar directamente sin Client ID.':
        'Pour les comptes Spotify Free, connectez-vous directement sans Client ID.',
    'Entrar con Spotify Free (sin Client ID)':
        'Entrer avec Spotify Free (sans Client ID)',
    'Con Spotify Premium se usa reproducción oficial directa; con Spotify Free, NeoFy conserva tu biblioteca y reproduce tus pistas.':
        'Avec Spotify Premium, la lecture est officielle et directe ; avec Spotify Free, NeoFy conserve votre bibliothèque et lit vos titres.',
    '32 caracteres, letras y números': '32 caractères, lettres et chiffres',
    'Tu suscripción Premium ha finalizado · Reproduciendo en modo Free':
        'Votre abonnement Premium est terminé · Lecture en mode Free',
    'Conectar sesión web': 'Connecter la session web',
    'Conectando…': 'Connexion…',
    'Conecta la sesión web para tu biblioteca Free':
        'Connectez la session web pour votre bibliothèque Free',
    'Spotify limita esta lectura en cuentas Free. Conecta la sesión web una vez para cargar tus listas, Me gusta e Inicio.':
        'Spotify limite cette lecture sur les comptes Free. Connectez la session web une fois pour charger vos playlists, Titres likés et Accueil.',
    'Tu cuenta usa modo Free con acceso limitado. Conecta la sesión web una vez para ver tus listas y actividad.':
        'Votre compte utilise le mode Free avec un accès limité. Connectez la session web une fois pour voir vos playlists et votre activité.',
  },
  'de': {
    'Inicio': 'Start',
    'Buscar': 'Suchen',
    'Biblioteca': 'Bibliothek',
    'Cola': 'Warteschlange',
    'Abrir cola': 'Warteschlange öffnen',
    'Añadir a la cola': 'Zur Warteschlange hinzufügen',
    'Añadida a la cola': 'Zur Warteschlange hinzugefügt',
    'La cola está vacía.': 'Die Warteschlange ist leer.',
    'Letra': 'Songtext',
    'Seguir letra': 'Songtext folgen',
    'Vista previa de la letra': 'Songtext-Vorschau',
    'Por letras': 'Zeilenweise',
    'Por palabras': 'Wortweise',
    'Pista instrumental': 'Instrumentalstück',
    'La letra sincronizada es de otra versión y no se usa.': 'Die synchronisierten Songtexte stammen aus einer anderen Version und werden nicht verwendet.',
    'Reproducir': 'Abspielen',
    'Reproducir aquí': 'Hier abspielen',
    'Reproduciendo': 'Aktuelle Wiedergabe',
    'Reproducción Actual': 'Aktuelle Wiedergabe',
    'Nada sonando': 'Keine Wiedergabe',
    'SONANDO AHORA': 'AKTUELL LÄUFT',
    'A continuación': 'Als Nächstes',
    'A CONTINUACIÓN': 'ALS NÄCHSTES',
    'A continuación en la cola': 'Als Nächstes in der Warteschlange',
    'Recientes': 'Zuletzt gehört',
    'Última escucha': 'Zuletzt gehört',
    'Aleatorio': 'Zufallswiedergabe',
    'Canciones que te gustan': 'Lieblingssongs',
    'Artistas seguidos': 'Gefolgte Künstler',
    'TUS ARTISTAS SEGUIDOS': 'GEFOLGTE KÜNSTLER',
    'Playlists': 'Playlists',
    'TUS PLAYLISTS': 'DEINE PLAYLISTS',
    'Seguir': 'Folgen',
    'Siguiendo': 'Folge ich',
    'Tema': 'Design',
    'Temas': 'Designs',
    'Automático': 'Automatisch',
    'Claro': 'Hell',
    'Oscuro': 'Dunkel',
    'Ajustes': 'Einstellungen',
    'Apariencia e idioma': 'Erscheinungsbild & Sprache',
    'Cuenta': 'Konto',
    'Cuenta conectada': 'Verbundenes Konto',
    'Cuenta de Spotify': 'Spotify-Konto',
    'Sesión conectada': 'Angemeldet',
    'Cerrar sesión': 'Abmelden',
    'Iniciar sesión': 'Anmelden',
    'Volver a iniciar sesión': 'Erneut anmelden',
    'Salir': 'Abmelden',
    'Temporizador de apagado': 'Sleep-Timer',
    'Desactivar temporizador': 'Timer ausschalten',
    'Al final de la canción': 'Am Ende des Titels',
    'Modo rendimiento': 'Leistungsmodus',
    'Calidad de streaming': 'Streaming-Qualität',
    'Rama de actualizaciones': 'Update-Kanal',
    'Estable': 'Stabil',
    'Menús dentro del elemento': 'Inline-Menüs',
    'Créditos': 'Mitwirkende',
    'Ver créditos': 'Mitwirkende anzeigen',
    'De gira': 'Auf Tour',
    'Información sobre el artista': 'Über den Künstler',
    'Ir al artista': 'Zum Künstler',
    'Ir al álbum': 'Zum Album',
    'Ir a radio de la canción': 'Zum Song-Radio',
    'Añadir a lista': 'Zur Playlist hinzufügen',
    'Añadir a una playlist': 'Zu einer Playlist hinzufügen',
    'Mover a carpeta': 'In Ordner verschieben',
    'Nueva carpeta': 'Neuer Ordner',
    'Nueva playlist': 'Neue Playlist',
    'Cancelar': 'Abbrechen',
    'Confirmar': 'Bestätigen',
    'Guardar': 'Speichern',
    'Cerrar': 'Schließen',
    'Reintentar': 'Erneut versuchen',
    'Cambiar': 'Ändern',
    'Copiar': 'Kopieren',
    'Copiado': 'Kopiert',
    'Pegar': 'Einfügen',
    '¿Solo tienes Spotify Free?': 'Nur Spotify Free?',
    'Para reproducir con tu cuenta Premium, Spotify pide una app propia. Se crea una sola vez.': 'Um mit deinem Premium-Konto abzuspielen, verlangt Spotify eine eigene App. Du legst sie nur einmal an.',
    'Crea una app en el panel de Spotify': 'Lege im Spotify-Dashboard eine App an',
    'Pulsa «Create app» y marca «Web API». El nombre y la descripción dan igual.': 'Klicke auf „Create app“ und wähle „Web API“. Name und Beschreibung sind egal.',
    'Añade este Redirect URI': 'Füge diese Redirect URI hinzu',
    'Pégalo tal cual, con 127.0.0.1: Spotify ya no acepta «localhost».': 'Genau so einfügen, mit 127.0.0.1: Spotify akzeptiert „localhost“ nicht mehr.',
    'Copia el Client ID': 'Kopiere die Client ID',
    'Está en «Settings», arriba del todo. No copies el Client Secret.': 'Sie steht unter „Settings“ ganz oben. Kopiere nicht das Client Secret.',
    'Pega aquí tu Client ID': 'Füge hier deine Client ID ein',
    'Un Client ID son 32 caracteres, solo números y letras de la A a la F. Revisa que lo hayas copiado entero.': 'Eine Client ID hat 32 Zeichen, nur Ziffern und Buchstaben von A bis F. Prüfe, ob du sie vollständig kopiert hast.',
    'Comprobando con Spotify…': 'Prüfung bei Spotify…',
    'Spotify reconoce esta app.': 'Spotify erkennt diese App.',
    'Spotify no conoce este Client ID. Cópialo de nuevo desde tu app.': 'Spotify kennt diese Client ID nicht. Kopiere sie noch einmal aus deiner App.',
    'No se pudo comprobar ahora. Puedes continuar: se verificará al iniciar sesión.': 'Prüfung gerade nicht möglich. Du kannst fortfahren: Sie erfolgt bei der Anmeldung.',
    'Restablecer': 'Zurücksetzen',
    // Cuenta y avisos del modo Free
    'Spotify Free': 'Spotify Free',
    'Spotify Premium': 'Spotify Premium',
    'Plan no disponible desde la API de Spotify': 'Tarif über die Spotify-API nicht verfügbar',
    'Spotify no permite ver las canciones de este álbum (límite de Modo Desarrollo).':
        'Spotify erlaubt es nicht, die Titel dieses Albums anzuzeigen (Limit des Entwicklungsmodus).',
    'Enlace copiado al portapapeles': 'Link in die Zwischenablage kopiert',
    'Restablecer orden': 'Reihenfolge zurücksetzen',
    'Actualizar': 'Aktualisieren',
    'Instalar': 'Installieren',
    'Reiniciar': 'Neu starten',
    'Mostrar todos': 'Alle anzeigen',
    'Mostrar menos': 'Weniger anzeigen',
    'Canción': 'Titel',
    'Título': 'Titel',
    'Cargando…': 'Wird geladen…',
    'Álbum': 'Album',
    'Duración': 'Dauer',
    'Buscar en esta lista': 'In dieser Playlist suchen',
    'Borrar filtro': 'Filter löschen',
    'Iniciar sesión con Spotify': 'Mit Spotify anmelden',
    'Esperando al navegador…': 'Warte auf Browser…',
    'Solo la primera vez pide enlazar dos veces.':
        'Nur beim ersten Mal wird zweimal um Verknüpfung gebeten.',
    'Para cuentas Spotify Free puedes entrar directamente sin Client ID.':
        'Mit einem Spotify Free-Konto kannst du dich direkt ohne Client ID anmelden.',
    'Entrar con Spotify Free (sin Client ID)':
        'Mit Spotify Free anmelden (ohne Client ID)',
    'Con Spotify Premium se usa reproducción oficial directa; con Spotify Free, NeoFy conserva tu biblioteca y reproduce tus pistas.':
        'Mit Spotify Premium erfolgt die Wiedergabe direkt offiziell; mit Spotify Free behält NeoFy deine Bibliothek und spielt deine Titel ab.',
    '32 caracteres, letras y números': '32 Zeichen, Buchstaben und Zahlen',
    'Tu suscripción Premium ha finalizado · Reproduciendo en modo Free':
        'Dein Premium-Abo ist abgelaufen · Wiedergabe im Free-Modus',
    'Conectar sesión web': 'Websitzung verbinden',
    'Conectando…': 'Verbinden…',
    'Conecta la sesión web para tu biblioteca Free':
        'Websitzung für deine Free-Bibliothek verbinden',
    'Spotify limita esta lectura en cuentas Free. Conecta la sesión web una vez para cargar tus listas, Me gusta e Inicio.':
        'Spotify schränkt diesen Abruf bei Free-Konten ein. Verbinde die Websitzung einmalig, um deine Playlists, Lieblingssongs und Startseite zu laden.',
    'Tu cuenta usa modo Free con acceso limitado. Conecta la sesión web una vez para ver tus listas y actividad.':
        'Dein Konto nutzt den Free-Modus mit eingeschränktem Zugriff. Verbinde die Websitzung einmalig, um Playlists und Aktivitäten zu laden.',
  },
  'pt': {
    'Inicio': 'Início',
    'Buscar': 'Buscar',
    'Biblioteca': 'Biblioteca',
    'Cola': 'Fila',
    'Abrir cola': 'Abrir fila',
    'Añadir a la cola': 'Adicionar à fila',
    'Añadida a la cola': 'Adicionada à fila',
    'La cola está vacía.': 'A fila está vazia.',
    'Letra': 'Letra',
    'Seguir letra': 'Seguir letra',
    'Vista previa de la letra': 'Prévia da letra',
    'Por letras': 'Por linhas',
    'Por palabras': 'Por palavras',
    'Pista instrumental': 'Faixa instrumental',
    'La letra sincronizada es de otra versión y no se usa.': 'A letra sincronizada é de outra versão e não é usada.',
    'Reproducir': 'Reproduzir',
    'Reproducir aquí': 'Reproduzir aqui',
    'Reproduciendo': 'Tocando agora',
    'Reproducción Actual': 'Tocando agora',
    'Nada sonando': 'Nada tocando',
    'SONANDO AHORA': 'TOCANDO AGORA',
    'A continuación': 'A seguir',
    'A CONTINUACIÓN': 'A SEGUIR',
    'A continuación en la cola': 'A seguir na fila',
    'Recientes': 'Tocados recentemente',
    'Última escucha': 'Tocado recentemente',
    'Aleatorio': 'Aleatório',
    'Canciones que te gustan': 'Músicas curtidas',
    'Artistas seguidos': 'Artistas seguidos',
    'TUS ARTISTAS SEGUIDOS': 'ARTISTAS SEGUIDOS',
    'Playlists': 'Playlists',
    'TUS PLAYLISTS': 'SUAS PLAYLISTS',
    'Seguir': 'Seguir',
    'Siguiendo': 'Seguindo',
    'Tema': 'Tema',
    'Temas': 'Temas',
    'Automático': 'Automático',
    'Claro': 'Claro',
    'Oscuro': 'Escuro',
    'Ajustes': 'Configurações',
    'Apariencia e idioma': 'Aparência e idioma',
    'Cuenta': 'Conta',
    'Cuenta conectada': 'Conta conectada',
    'Cuenta de Spotify': 'Conta do Spotify',
    'Sesión conectada': 'Conectado',
    'Cerrar sesión': 'Sair',
    'Iniciar sesión': 'Entrar',
    'Volver a iniciar sesión': 'Entrar novamente',
    'Salir': 'Sair',
    'Temporizador de apagado': 'Temporizador',
    'Desactivar temporizador': 'Desativar temporizador',
    'Al final de la canción': 'No fim da música',
    'Modo rendimiento': 'Modo de desempenho',
    'Calidad de streaming': 'Qualidade de streaming',
    'Rama de actualizaciones': 'Canal de atualizações',
    'Estable': 'Estável',
    'Menús dentro del elemento': 'Menus integrados',
    'Créditos': 'Créditos',
    'Ver créditos': 'Mostrar créditos',
    'De gira': 'Em turnê',
    'Información sobre el artista': 'Sobre o artista',
    'Ir al artista': 'Ir para o artista',
    'Ir al álbum': 'Ir para o álbum',
    'Ir a radio de la canción': 'Ir para a rádio da música',
    'Añadir a lista': 'Adicionar à playlist',
    'Añadir a una playlist': 'Adicionar a uma playlist',
    'Mover a carpeta': 'Mover para pasta',
    'Nueva carpeta': 'Nova pasta',
    'Nueva playlist': 'Nova playlist',
    'Cancelar': 'Cancelar',
    'Confirmar': 'Confirmar',
    'Guardar': 'Salvar',
    'Cerrar': 'Fechar',
    'Reintentar': 'Tentar novamente',
    'Cambiar': 'Alterar',
    'Copiar': 'Copiar',
    'Copiado': 'Copiado',
    'Pegar': 'Colar',
    '¿Solo tienes Spotify Free?': 'Só tens Spotify Free?',
    'Para reproducir con tu cuenta Premium, Spotify pide una app propia. Se crea una sola vez.': 'Para reproduzir com a tua conta Premium, o Spotify exige uma app própria. Cria-se uma única vez.',
    'Crea una app en el panel de Spotify': 'Cria uma app no painel do Spotify',
    'Pulsa «Create app» y marca «Web API». El nombre y la descripción dan igual.': 'Carrega em «Create app» e marca «Web API». O nome e a descrição não importam.',
    'Añade este Redirect URI': 'Adiciona este Redirect URI',
    'Pégalo tal cual, con 127.0.0.1: Spotify ya no acepta «localhost».': 'Cola-o tal e qual, com 127.0.0.1: o Spotify já não aceita «localhost».',
    'Copia el Client ID': 'Copia o Client ID',
    'Está en «Settings», arriba del todo. No copies el Client Secret.': 'Está em «Settings», logo no topo. Não copies o Client Secret.',
    'Pega aquí tu Client ID': 'Cola aqui o teu Client ID',
    'Un Client ID son 32 caracteres, solo números y letras de la A a la F. Revisa que lo hayas copiado entero.': 'Um Client ID tem 32 caracteres, só números e letras de A a F. Confirma que o copiaste inteiro.',
    'Comprobando con Spotify…': 'A verificar com o Spotify…',
    'Spotify reconoce esta app.': 'O Spotify reconhece esta app.',
    'Spotify no conoce este Client ID. Cópialo de nuevo desde tu app.': 'O Spotify não conhece este Client ID. Copia-o de novo da tua app.',
    'No se pudo comprobar ahora. Puedes continuar: se verificará al iniciar sesión.': 'Não foi possível verificar agora. Podes continuar: será verificado ao iniciar sessão.',
    'Restablecer': 'Redefinir',
    // Cuenta y avisos del modo Free
    'Spotify Free': 'Spotify Free',
    'Spotify Premium': 'Spotify Premium',
    'Plan no disponible desde la API de Spotify': 'Plano indisponível pela API do Spotify',
    'Spotify no permite ver las canciones de este álbum (límite de Modo Desarrollo).':
        'O Spotify não permite ver as músicas deste álbum (limite do Modo de Desenvolvimento).',
    'Enlace copiado al portapapeles': 'Link copiado para a área de transferência',
    'Restablecer orden': 'Redefinir ordem',
    'Actualizar': 'Atualizar',
    'Instalar': 'Instalar',
    'Reiniciar': 'Reiniciar',
    'Mostrar todos': 'Mostrar tudo',
    'Mostrar menos': 'Mostrar menos',
    'Canción': 'Música',
    'Título': 'Título',
    'Cargando…': 'Carregando…',
    'Álbum': 'Álbum',
    'Duración': 'Duração',
    'Buscar en esta lista': 'Buscar nesta playlist',
    'Borrar filtro': 'Limpar filtro',
    'Iniciar sesión con Spotify': 'Entrar com o Spotify',
    'Esperando al navegador…': 'Aguardando o navegador…',
    'Solo la primera vez pide enlazar dos veces.':
        'Apenas na primeira vez pede para vincular duas vezes.',
    'Para cuentas Spotify Free puedes entrar directamente sin Client ID.':
        'Para contas Spotify Free você pode entrar direto sem Client ID.',
    'Entrar con Spotify Free (sin Client ID)':
        'Entrar com Spotify Free (sem Client ID)',
    'Con Spotify Premium se usa reproducción oficial directa; con Spotify Free, NeoFy conserva tu biblioteca y reproduce tus pistas.':
        'Com Spotify Premium a reprodução é oficial direta; com Spotify Free, o NeoFy mantém sua biblioteca e reproduz suas faixas.',
    '32 caracteres, letras y números': '32 caracteres, letras e números',
    'Tu suscripción Premium ha finalizado · Reproduciendo en modo Free':
        'Sua assinatura Premium terminou · Reproduzindo no modo Free',
    'Conectar sesión web': 'Conectar sessão web',
    'Conectando…': 'Conectando…',
    'Conecta la sesión web para tu biblioteca Free':
        'Conecte a sessão web para sua biblioteca Free',
    'Spotify limita esta lectura en cuentas Free. Conecta la sesión web una vez para cargar tus listas, Me gusta e Inicio.':
        'O Spotify limita esta leitura em contas Free. Conecte a sessão web uma vez para carregar suas playlists, Músicas Curtidas e Início.',
    'Tu cuenta usa modo Free con acceso limitado. Conecta la sesión web una vez para ver tus listas y actividad.':
        'Sua conta usa o modo Free com acesso limitado. Conecte a sessão web uma vez para ver suas playlists e atividades.',
  },
  'it': {
    'Inicio': 'Home',
    'Buscar': 'Cerca',
    'Biblioteca': 'Libreria',
    'Cola': 'Coda',
    'Abrir cola': 'Apri coda',
    'Añadir a la cola': 'Aggiungi alla coda',
    'Añadida a la cola': 'Aggiunto alla coda',
    'La cola está vacía.': 'La coda è vuota.',
    'Letra': 'Testo',
    'Seguir letra': 'Segui testo',
    'Vista previa de la letra': 'Anteprima testo',
    'Por letras': 'Per righe',
    'Por palabras': 'Per parole',
    'Pista instrumental': 'Traccia strumentale',
    'La letra sincronizada es de otra versión y no se usa.': 'Il testo sincronizzato è di un\'altra versione e non viene usato.',
    'Reproducir': 'Riproduci',
    'Reproducir aquí': 'Riproduci qui',
    'Reproduciendo': 'In riproduzione',
    'Reproducción Actual': 'In riproduzione',
    'Nada sonando': 'Nessuna riproduzione',
    'SONANDO AHORA': 'IN RIPRODUZIONE',
    'A continuación': 'Successivi',
    'A CONTINUACIÓN': 'SUCCESSIVI',
    'A continuación en la cola': 'Prossimo in coda',
    'Recientes': 'Ascoltati di recente',
    'Última escucha': 'Ascoltato di recente',
    'Aleatorio': 'Casuale',
    'Canciones que te gustan': 'Brani che ti piacciono',
    'Artistas seguidos': 'Artisti seguiti',
    'TUS ARTISTAS SEGUIDOS': 'ARTISTI SEGUITI',
    'Playlists': 'Playlist',
    'TUS PLAYLISTS': 'LE TUE PLAYLIST',
    'Seguir': 'Segui',
    'Siguiendo': 'Segui già',
    'Tema': 'Tema',
    'Temas': 'Temi',
    'Automático': 'Automatico',
    'Claro': 'Chiaro',
    'Oscuro': 'Scuro',
    'Ajustes': 'Impostazioni',
    'Apariencia e idioma': 'Aspetto e lingua',
    'Cuenta': 'Account',
    'Cuenta conectada': 'Account collegato',
    'Cuenta de Spotify': 'Account Spotify',
    'Sesión conectada': 'Accesso effettuato',
    'Cerrar sesión': 'Esci',
    'Iniciar sesión': 'Accedi',
    'Volver a iniciar sesión': 'Accedi di nuovo',
    'Salir': 'Esci',
    'Temporizador de apagado': 'Timer di spegnimento',
    'Desactivar temporizador': 'Disattiva timer',
    'Al final de la canción': 'Alla fine del brano',
    'Modo rendimiento': 'Modalità prestazioni',
    'Calidad de streaming': 'Qualità streaming',
    'Rama de actualizaciones': 'Canale di aggiornamento',
    'Estable': 'Stabile',
    'Menús dentro del elemento': 'Menu integrati',
    'Créditos': 'Crediti',
    'Ver créditos': 'Mostra crediti',
    'De gira': 'In tour',
    'Información sobre el artista': 'Informazioni sull’artista',
    'Ir al artista': 'Vai all’artista',
    'Ir al álbum': 'Vai all’album',
    'Ir a radio de la canción': 'Vai alla radio del brano',
    'Añadir a lista': 'Aggiungi alla playlist',
    'Añadir a una playlist': 'Aggiungi a una playlist',
    'Mover a carpeta': 'Sposta nella cartella',
    'Nueva carpeta': 'Nuova cartella',
    'Nueva playlist': 'Nuova playlist',
    'Cancelar': 'Annulla',
    'Confirmar': 'Conferma',
    'Guardar': 'Salva',
    'Cerrar': 'Chiudi',
    'Reintentar': 'Riprova',
    'Cambiar': 'Cambia',
    'Copiar': 'Copia',
    'Copiado': 'Copiato',
    'Pegar': 'Incolla',
    '¿Solo tienes Spotify Free?': 'Hai solo Spotify Free?',
    'Para reproducir con tu cuenta Premium, Spotify pide una app propia. Se crea una sola vez.': 'Per riprodurre con il tuo account Premium, Spotify richiede un\'app tua. Si crea una volta sola.',
    'Crea una app en el panel de Spotify': 'Crea un\'app nel pannello di Spotify',
    'Pulsa «Create app» y marca «Web API». El nombre y la descripción dan igual.': 'Premi «Create app» e seleziona «Web API». Nome e descrizione non contano.',
    'Añade este Redirect URI': 'Aggiungi questo Redirect URI',
    'Pégalo tal cual, con 127.0.0.1: Spotify ya no acepta «localhost».': 'Incollalo così com\'è, con 127.0.0.1: Spotify non accetta più «localhost».',
    'Copia el Client ID': 'Copia il Client ID',
    'Está en «Settings», arriba del todo. No copies el Client Secret.': 'Si trova in «Settings», in alto. Non copiare il Client Secret.',
    'Pega aquí tu Client ID': 'Incolla qui il tuo Client ID',
    'Un Client ID son 32 caracteres, solo números y letras de la A a la F. Revisa que lo hayas copiado entero.': 'Un Client ID è di 32 caratteri, solo numeri e lettere da A a F. Controlla di averlo copiato per intero.',
    'Comprobando con Spotify…': 'Verifica con Spotify in corso…',
    'Spotify reconoce esta app.': 'Spotify riconosce questa app.',
    'Spotify no conoce este Client ID. Cópialo de nuevo desde tu app.': 'Spotify non conosce questo Client ID. Copialo di nuovo dalla tua app.',
    'No se pudo comprobar ahora. Puedes continuar: se verificará al iniciar sesión.': 'Impossibile verificare ora. Puoi continuare: sarà verificato all\'accesso.',
    'Restablecer': 'Ripristina',
    // Cuenta y avisos del modo Free
    'Spotify Free': 'Spotify Free',
    'Spotify Premium': 'Spotify Premium',
    'Plan no disponible desde la API de Spotify': 'Piano non disponibile tramite l’API di Spotify',
    'Spotify no permite ver las canciones de este álbum (límite de Modo Desarrollo).':
        'Spotify non consente di vedere i brani di questo album (limite della modalità sviluppo).',
    'Enlace copiado al portapapeles': 'Link copiato negli appunti',
    'Restablecer orden': 'Ripristina ordine',
    'Actualizar': 'Aggiorna',
    'Instalar': 'Installa',
    'Reiniciar': 'Riavvia',
    'Mostrar todos': 'Mostra tutto',
    'Mostrar menos': 'Mostra meno',
    'Canción': 'Brano',
    'Título': 'Titolo',
    'Cargando…': 'Caricamento…',
    'Álbum': 'Album',
    'Duración': 'Durata',
    'Buscar en esta lista': 'Cerca in questa playlist',
    'Borrar filtro': 'Cancella filtro',
    'Iniciar sesión con Spotify': 'Accedi con Spotify',
    'Esperando al navegador…': 'In attesa del browser…',
    'Solo la primera vez pide enlazar dos veces.':
        'Solo la prima volta chiede di collegare due volte.',
    'Para cuentas Spotify Free puedes entrar directamente sin Client ID.':
        'Per gli account Spotify Free puoi accedere direttamente senza Client ID.',
    'Entrar con Spotify Free (sin Client ID)':
        'Accedi con Spotify Free (senza Client ID)',
    'Con Spotify Premium se usa reproducción oficial directa; con Spotify Free, NeoFy conserva tu biblioteca y reproduce tus pistas.':
        'Con Spotify Premium la riproduzione è ufficiale diretta; con Spotify Free, NeoFy conserva la tua libreria e riproduce i tuoi brani.',
    '32 caracteres, letras y números': '32 caratteri, lettere e numeri',
    'Tu suscripción Premium ha finalizado · Reproduciendo en modo Free':
        'Il tuo abbonamento Premium è terminato · Riproduzione in modalità Free',
    'Conectar sesión web': 'Connetti sessione web',
    'Conectando…': 'Connessione…',
    'Conecta la sesión web para tu biblioteca Free':
        'Connetti la sessione web per la tua libreria Free',
    'Spotify limita esta lectura en cuentas Free. Conecta la sesión web una vez para cargar tus listas, Me gusta e Inicio.':
        'Spotify limita questa lettura sugli account Free. Connetti la sessione web una volta per caricare playlist, Brani preferiti e Home.',
    'Tu cuenta usa modo Free con acceso limitado. Conecta la sesión web una vez para ver tus listas y actividad.':
        'Il tuo account usa la modalità Free con accesso limitato. Connetti la sessione web una volta per vedere playlist e attività.',
  },
};

final _reSoloCanciones = RegExp(r'^(\d+) canciones?$');
final _reDetallePlaylist = RegExp(r'^(.+) · (\d+) canciones?$');
final _reSeguidores = RegExp(r'^(.+) seguidores$');
final _reOyentes = RegExp(r'^(.+) oyentes mensuales$');
final _reVolverA = RegExp(r'^Volver a (.+)$');
final _rePlaylistsDe = RegExp(r'^Listas de reproducción de (.+)$');
final _rePodcastDe = RegExp(r'^Pódcast · (.+)$');
final _reSinIdioma = RegExp(r'^Ningún idioma coincide con «(.+)»\.$');
final _reClientId = RegExp(r'^Client ID guardado: (.+)$');
final _reProgresoPlaylists = RegExp(r'^(\d+) de (\d+) playlists$');
final _reTotalPlaylists = RegExp(r'^(\d+) playlists$');
final _reDescargando = RegExp(r'^Descargando… (\d+) %$');
final _reEstableDisp = RegExp(r'^Versión estable disponible: (.+)$');
final _rePreviewDisp = RegExp(r'^Hay una versión preview nueva: (.+)$');
final _reNuevaDisp = RegExp(r'^Hay una versión nueva: (.+)$');

String _etiquetaCanciones(String idioma, int n) => switch (idioma) {
  'en' => n == 1 ? '1 song' : '$n songs',
  'fr' => n == 1 ? '1 titre' : '$n titres',
  'de' => n == 1 ? '1 Titel' : '$n Titel',
  'pt' => n == 1 ? '1 música' : '$n músicas',
  'it' => n == 1 ? '1 brano' : '$n brani',
  _ => '$n canciones',
};

String? _traducirPatron(String idioma, String texto) {
  if (!_diccionarioPorIdioma.containsKey(idioma)) return null;

  if (_reSoloCanciones.firstMatch(texto) case final m?) {
    final n = int.parse(m.group(1)!);
    return _etiquetaCanciones(idioma, n);
  }
  if (_reDetallePlaylist.firstMatch(texto) case final m?) {
    final autor = m.group(1)!;
    final n = int.parse(m.group(2)!);
    return '$autor · ${_etiquetaCanciones(idioma, n)}';
  }
  if (_reSeguidores.firstMatch(texto) case final m?) {
    final cuenta = m.group(1)!;
    return switch (idioma) {
      'en' => '$cuenta followers',
      'fr' => '$cuenta abonnés',
      'de' => '$cuenta Follower',
      'pt' => '$cuenta seguidores',
      'it' => '$cuenta follower',
      _ => null,
    };
  }
  if (_reOyentes.firstMatch(texto) case final m?) {
    final cuenta = m.group(1)!;
    return switch (idioma) {
      'en' => '$cuenta monthly listeners',
      'fr' => '$cuenta auditeurs mensuels',
      'de' => '$cuenta monatliche Hörer',
      'pt' => '$cuenta ouvintes mensais',
      'it' => '$cuenta ascoltatori mensili',
      _ => null,
    };
  }
  if (_reVolverA.firstMatch(texto) case final m?) {
    final destino = m.group(1)!;
    return switch (idioma) {
      'en' => 'Back to $destino',
      'fr' => 'Retour à $destino',
      'de' => 'Zurück zu $destino',
      'pt' => 'Voltar para $destino',
      'it' => 'Torna a $destino',
      _ => null,
    };
  }
  if (_rePlaylistsDe.firstMatch(texto) case final m?) {
    final artista = m.group(1)!;
    return switch (idioma) {
      'en' => 'Playlists featuring $artista',
      'fr' => 'Playlists avec $artista',
      'de' => 'Playlists mit $artista',
      'pt' => 'Playlists com $artista',
      'it' => 'Playlist con $artista',
      _ => null,
    };
  }
  if (_rePodcastDe.firstMatch(texto) case final m?) {
    final autor = m.group(1)!;
    return switch (idioma) {
      'en' => 'Podcast · $autor',
      'fr' => 'Podcast · $autor',
      'de' => 'Podcast · $autor',
      'pt' => 'Podcast · $autor',
      'it' => 'Podcast · $autor',
      _ => null,
    };
  }
  if (_reSinIdioma.firstMatch(texto) case final m?) {
    final q = m.group(1)!;
    return switch (idioma) {
      'en' => 'No language matches “$q”.',
      'fr' => 'Aucune langue ne correspond à « $q ».',
      'de' => 'Keine Sprache entspricht „$q“.',
      'pt' => 'Nenhum idioma corresponde a “$q”.',
      'it' => 'Nessuna lingua corrisponde a “$q”.',
      _ => null,
    };
  }
  if (_reClientId.firstMatch(texto) case final m?) {
    final id = m.group(1)!;
    return switch (idioma) {
      'en' => 'Saved Client ID: $id',
      'fr' => 'Client ID enregistré : $id',
      'de' => 'Gespeicherte Client-ID: $id',
      'pt' => 'Client ID salvo: $id',
      'it' => 'Client ID salvato: $id',
      _ => null,
    };
  }
  if (_reProgresoPlaylists.firstMatch(texto) case final m?) {
    final a = m.group(1)!;
    final b = m.group(2)!;
    return switch (idioma) {
      'en' => '$a of $b playlists',
      'fr' => '$a sur $b playlists',
      'de' => '$a von $b Playlists',
      'pt' => '$a de $b playlists',
      'it' => '$a di $b playlist',
      _ => null,
    };
  }
  if (_reTotalPlaylists.firstMatch(texto) case final m?) {
    final n = m.group(1)!;
    return switch (idioma) {
      'en' => '$n playlists',
      'fr' => '$n playlists',
      'de' => '$n Playlists',
      'pt' => '$n playlists',
      'it' => '$n playlist',
      _ => null,
    };
  }
  if (_reDescargando.firstMatch(texto) case final m?) {
    final p = m.group(1)!;
    return switch (idioma) {
      'en' => 'Downloading… $p%',
      'fr' => 'Téléchargement… $p %',
      'de' => 'Wird heruntergeladen… $p %',
      'pt' => 'Baixando… $p%',
      'it' => 'Download in corso… $p%',
      _ => null,
    };
  }
  if (_reEstableDisp.firstMatch(texto) case final m?) {
    final v = m.group(1)!;
    return switch (idioma) {
      'en' => 'Stable version available: $v',
      'fr' => 'Version stable disponible : $v',
      'de' => 'Stabile Version verfügbar: $v',
      'pt' => 'Versão estável disponível: $v',
      'it' => 'Versione stabile disponibile: $v',
      _ => null,
    };
  }
  if (_rePreviewDisp.firstMatch(texto) case final m?) {
    final v = m.group(1)!;
    return switch (idioma) {
      'en' => 'New preview version available: $v',
      'fr' => 'Nouvelle version preview disponible : $v',
      'de' => 'Neue Preview-Version verfügbar: $v',
      'pt' => 'Nova versão preview disponível: $v',
      'it' => 'Nuova versione preview disponibile: $v',
      _ => null,
    };
  }
  if (_reNuevaDisp.firstMatch(texto) case final m?) {
    final v = m.group(1)!;
    return switch (idioma) {
      'en' => 'New version available: $v',
      'fr' => 'Nouvelle version disponible : $v',
      'de' => 'Neue Version verfügbar: $v',
      'pt' => 'Nova versão disponível: $v',
      'it' => 'Nuova versione disponibile: $v',
      _ => null,
    };
  }

  return null;
}
