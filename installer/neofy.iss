#define Nombre    "NeoFy"
#ifndef Version
  #define Version "0.0.0"
#endif
#define Autor     "neogex.xyz"
#define Ejecutable "neofy.exe"
#define RedirectUri "http://127.0.0.1:8898/callback"

[Setup]
AppId={{8C3A1F52-7D64-4E9B-9A21-NEOFY0000001}
AppName={#Nombre}
AppVersion={#Version}
AppVerName={#Nombre} {#Version}
AppPublisher={#Autor}
DefaultDirName={autopf}\{#Nombre}
DefaultGroupName={#Nombre}
DisableProgramGroupPage=yes
DisableDirPage=auto
DisableWelcomePage=no
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir=..\dist
OutputBaseFilename=NeoFy-{#Version}-windows-x64
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#Ejecutable}
UninstallDisplayName={#Nombre}
Compression=lzma2/max
SolidCompression=yes
; Asistente moderno con imágenes de NeoFy. En Inno Setup >= 6.6 sigue el modo
; claro/oscuro de Windows; en versiones anteriores queda en claro.
#if Ver >= 0x06060000
WizardStyle=modern dynamic
#else
WizardStyle=modern
#endif
#if Ver >= 0x06050200
WizardImageFile=assets\panel-164x314.png,assets\panel-192x386.png,assets\panel-246x459.png,assets\panel-273x556.png,assets\panel-328x604.png,assets\panel-355x632.png,assets\panel-410x797.png
WizardSmallImageFile=assets\pequena-55.png,assets\pequena-64.png,assets\pequena-83.png,assets\pequena-92.png,assets\pequena-110.png,assets\pequena-119.png,assets\pequena-138.png
#else
WizardImageFile=assets\panel.bmp
WizardSmallImageFile=assets\pequena.bmp
#endif
#if Ver >= 0x06060000
WizardImageFileDynamicDark=assets\panel-164x314.png,assets\panel-192x386.png,assets\panel-246x459.png,assets\panel-273x556.png,assets\panel-328x604.png,assets\panel-355x632.png,assets\panel-410x797.png
WizardSmallImageFileDynamicDark=assets\pequena-55.png,assets\pequena-64.png,assets\pequena-83.png,assets\pequena-92.png,assets\pequena-110.png,assets\pequena-119.png,assets\pequena-138.png
WizardImageBackColorDynamicDark=#090909
#endif
WizardImageBackColor=#090909
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763

[Languages]
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"
Name: "de"; MessagesFile: "compiler:Languages\German.isl"
Name: "it"; MessagesFile: "compiler:Languages\Italian.isl"
Name: "pt"; MessagesFile: "compiler:Languages\Portuguese.isl"

[Messages]
es.WelcomeLabel1=Instala [name]
es.WelcomeLabel2=Se instalará [name/ver] en tu equipo.%n%nSi NeoFy está abierto, el instalador lo cierra. Tus ajustes y tu sesión se conservan.
es.FinishedHeadingLabel=[name] está listo
es.FinishedLabel=[name] se ha instalado. Ábrelo desde el menú Inicio o con su acceso directo.
es.FinishedLabelNoIcons=[name] se ha instalado. Ábrelo desde el menú Inicio.
en.WelcomeLabel1=Install [name]
en.WelcomeLabel2=[name/ver] will be installed on your computer.%n%nIf NeoFy is open, the installer closes it. Your settings and sign-in are kept.
en.FinishedHeadingLabel=[name] is ready
en.FinishedLabel=[name] has been installed. Open it from the Start menu or its shortcut.
en.FinishedLabelNoIcons=[name] has been installed. Open it from the Start menu.
fr.WelcomeLabel1=Installer [name]
fr.WelcomeLabel2=[name/ver] sera installé sur votre ordinateur.%n%nSi NeoFy est ouvert, il sera fermé. Vos paramètres et votre session seront conservés.
fr.FinishedHeadingLabel=[name] est prêt
fr.FinishedLabel=[name] a été installé. Ouvrez-le depuis le menu Démarrer ou son raccourci.
fr.FinishedLabelNoIcons=[name] a été installé. Ouvrez-le depuis le menu Démarrer.
de.WelcomeLabel1=[name] installieren
de.WelcomeLabel2=[name/ver] wird auf Ihrem Computer installiert.%n%nFalls NeoFy geöffnet ist, wird es geschlossen. Ihre Einstellungen und Ihre Anmeldung bleiben erhalten.
de.FinishedHeadingLabel=[name] ist bereit
de.FinishedLabel=[name] wurde installiert. Öffnen Sie es über das Startmenü oder die Verknüpfung.
de.FinishedLabelNoIcons=[name] wurde installiert. Öffnen Sie es über das Startmenü.
it.WelcomeLabel1=Installa [name]
it.WelcomeLabel2=[name/ver] verrà installato sul computer.%n%nSe NeoFy è aperto, verrà chiuso. Le impostazioni e la sessione verranno conservate.
it.FinishedHeadingLabel=[name] è pronto
it.FinishedLabel=[name] è stato installato. Aprilo dal menu Start o dal collegamento.
it.FinishedLabelNoIcons=[name] è stato installato. Aprilo dal menu Start.
pt.WelcomeLabel1=Instalar [name]
pt.WelcomeLabel2=O [name/ver] será instalado no seu computador.%n%nSe o NeoFy estiver aberto, será fechado. As suas definições e a sua sessão serão mantidas.
pt.FinishedHeadingLabel=O [name] está pronto
pt.FinishedLabel=O [name] foi instalado. Abra-o a partir do menu Iniciar ou do atalho.
pt.FinishedLabelNoIcons=O [name] foi instalado. Abra-o a partir do menu Iniciar.

[CustomMessages]
es.TareaInicio=Iniciar NeoFy al encender el equipo
es.GrupoInicio=Inicio
es.ClientIdTitulo=Tu app de Spotify
es.ClientIdSubtitulo=Opcional. Con Spotify Free puedes saltarte este paso y entrar desde NeoFy.
es.Paso1=1. Crea una app en el panel de Spotify
es.Paso1Detalle=Pulsa «Create app» y marca «Web API». El nombre y la descripción dan igual.
es.AbrirPanel=Abrir el panel
es.Paso2=2. Añade este Redirect URI
es.Paso2Detalle=Pégalo tal cual, con 127.0.0.1: Spotify ya no acepta «localhost».
es.Paso3=3. Copia el Client ID
es.Paso3Detalle=Está en «Settings», arriba del todo. No copies el Client Secret.
es.Copiar=Copiar
es.Copiado=Copiado
es.EstadoVacio=Déjalo vacío si solo usas Spotify Free.
es.EstadoLongitud=%1/32 caracteres
es.EstadoFormato=Un Client ID son 32 caracteres, solo números y letras de la A a la F.
es.EstadoCorrecto=Formato correcto. Se comprobará con Spotify al iniciar sesión.
es.ErrorLongitud=El Client ID debe tener 32 caracteres. El que has pegado tiene %1.
es.ErrorFormato=Un Client ID solo tiene números y letras de la A a la F. Revisa que lo hayas copiado entero y que no sea el Client Secret.
en.TareaInicio=Start NeoFy when Windows starts
en.GrupoInicio=Startup
en.ClientIdTitulo=Your Spotify app
en.ClientIdSubtitulo=Optional. With Spotify Free you can skip this step and sign in from NeoFy.
en.Paso1=1. Create an app in the Spotify dashboard
en.Paso1Detalle=Press "Create app" and tick "Web API". The name and description don't matter.
en.AbrirPanel=Open dashboard
en.Paso2=2. Add this Redirect URI
en.Paso2Detalle=Paste it exactly as is, with 127.0.0.1: Spotify no longer accepts "localhost".
en.Paso3=3. Copy the Client ID
en.Paso3Detalle=It's under "Settings", right at the top. Don't copy the Client Secret.
en.Copiar=Copy
en.Copiado=Copied
en.EstadoVacio=Leave it empty if you only use Spotify Free.
en.EstadoLongitud=%1/32 characters
en.EstadoFormato=A Client ID is 32 characters, only digits and letters from A to F.
en.EstadoCorrecto=Format is correct. It will be checked with Spotify when you sign in.
en.ErrorLongitud=The Client ID must be 32 characters. The one you pasted has %1.
en.ErrorFormato=A Client ID only has digits and letters from A to F. Check that you copied all of it and that it isn't the Client Secret.
fr.TareaInicio=Lancer NeoFy au démarrage de Windows
fr.GrupoInicio=Démarrage
fr.ClientIdTitulo=Votre application Spotify
fr.ClientIdSubtitulo=Facultatif. Avec Spotify Free, passez cette étape et connectez-vous dans NeoFy.
fr.Paso1=1. Créez une application dans le tableau de bord Spotify
fr.Paso1Detalle=Cliquez sur « Create app » et cochez « Web API ». Choisissez un nom et une description.
fr.AbrirPanel=Ouvrir le tableau de bord
fr.Paso2=2. Ajoutez cet URI de redirection
fr.Paso2Detalle=Collez-le tel quel avec 127.0.0.1. Spotify n’accepte plus « localhost ».
fr.Paso3=3. Copiez le Client ID
fr.Paso3Detalle=En haut de « Settings ». Ne copiez pas le Client Secret.
fr.Copiar=Copier
fr.Copiado=Copié
fr.EstadoVacio=Laissez ce champ vide si vous utilisez uniquement Spotify Free.
fr.EstadoLongitud=%1/32 caractères
fr.EstadoFormato=Le Client ID contient 32 caractères, uniquement des chiffres et des lettres de A à F.
fr.EstadoCorrecto=Format correct. Spotify vérifiera cet identifiant à la connexion.
fr.ErrorLongitud=Le Client ID doit contenir 32 caractères. Vous en avez collé %1.
fr.ErrorFormato=Le Client ID ne contient que des chiffres et des lettres de A à F. Vérifiez que vous avez tout copié et qu’il ne s’agit pas du Client Secret.
de.TareaInicio=NeoFy beim Start von Windows öffnen
de.GrupoInicio=Autostart
de.ClientIdTitulo=Ihre Spotify-App
de.ClientIdSubtitulo=Optional. Mit Spotify Free können Sie diesen Schritt überspringen und sich in NeoFy anmelden.
de.Paso1=1. Erstellen Sie eine App im Spotify-Dashboard
de.Paso1Detalle=Klicken Sie auf „Create app“ und wählen Sie „Web API“. Name und Beschreibung sind frei wählbar.
de.AbrirPanel=Dashboard öffnen
de.Paso2=2. Fügen Sie diese Redirect URI hinzu
de.Paso2Detalle=Kopieren Sie sie exakt mit 127.0.0.1. Spotify akzeptiert „localhost“ nicht mehr.
de.Paso3=3. Kopieren Sie die Client ID
de.Paso3Detalle=Oben unter „Settings“. Kopieren Sie nicht das Client Secret.
de.Copiar=Kopieren
de.Copiado=Kopiert
de.EstadoVacio=Lassen Sie das Feld leer, wenn Sie nur Spotify Free nutzen.
de.EstadoLongitud=%1/32 Zeichen
de.EstadoFormato=Eine Client ID besteht aus 32 Zeichen, nur Ziffern und Buchstaben von A bis F.
de.EstadoCorrecto=Das Format stimmt. Spotify prüft die ID bei der Anmeldung.
de.ErrorLongitud=Die Client ID muss 32 Zeichen haben. Sie haben %1 eingefügt.
de.ErrorFormato=Eine Client ID enthält nur Ziffern und Buchstaben von A bis F. Prüfen Sie, ob Sie die ganze ID und nicht das Client Secret kopiert haben.
it.TareaInicio=Avvia NeoFy all’avvio di Windows
it.GrupoInicio=Avvio
it.ClientIdTitulo=La tua app Spotify
it.ClientIdSubtitulo=Facoltativo. Con Spotify Free puoi saltare questo passaggio e accedere da NeoFy.
it.Paso1=1. Crea un’app nella dashboard di Spotify
it.Paso1Detalle=Premi «Create app» e seleziona «Web API». Scegli liberamente il nome e la descrizione.
it.AbrirPanel=Apri la dashboard
it.Paso2=2. Aggiungi questo Redirect URI
it.Paso2Detalle=Incollalo così com’è, con 127.0.0.1. Spotify non accetta più «localhost».
it.Paso3=3. Copia il Client ID
it.Paso3Detalle=È in alto in «Settings». Non copiare il Client Secret.
it.Copiar=Copia
it.Copiado=Copiato
it.EstadoVacio=Lascia vuoto se usi solo Spotify Free.
it.EstadoLongitud=%1/32 caratteri
it.EstadoFormato=Il Client ID contiene 32 caratteri, solo cifre e lettere dalla A alla F.
it.EstadoCorrecto=Formato corretto. Spotify lo verificherà al momento dell’accesso.
it.ErrorLongitud=Il Client ID deve contenere 32 caratteri. Ne hai incollati %1.
it.ErrorFormato=Il Client ID contiene solo cifre e lettere dalla A alla F. Verifica di averlo copiato per intero e che non sia il Client Secret.
pt.TareaInicio=Iniciar o NeoFy com o Windows
pt.GrupoInicio=Arranque
pt.ClientIdTitulo=A sua aplicação Spotify
pt.ClientIdSubtitulo=Opcional. Com o Spotify Free, pode ignorar este passo e iniciar sessão no NeoFy.
pt.Paso1=1. Crie uma aplicação no painel do Spotify
pt.Paso1Detalle=Clique em «Create app» e selecione «Web API». Escolha o nome e a descrição que quiser.
pt.AbrirPanel=Abrir o painel
pt.Paso2=2. Adicione este Redirect URI
pt.Paso2Detalle=Cole-o tal como está, com 127.0.0.1. O Spotify já não aceita «localhost».
pt.Paso3=3. Copie o Client ID
pt.Paso3Detalle=Está no topo de «Settings». Não copie o Client Secret.
pt.Copiar=Copiar
pt.Copiado=Copiado
pt.EstadoVacio=Deixe em branco se utilizar apenas o Spotify Free.
pt.EstadoLongitud=%1/32 caracteres
pt.EstadoFormato=O Client ID tem 32 caracteres, apenas algarismos e letras de A a F.
pt.EstadoCorrecto=Formato correto. O Spotify irá verificá-lo ao iniciar sessão.
pt.ErrorLongitud=O Client ID deve ter 32 caracteres. Colou %1.
pt.ErrorFormato=O Client ID contém apenas algarismos e letras de A a F. Verifique se o copiou por inteiro e se não é o Client Secret.

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "startup"; Description: "{cm:TareaInicio}"; GroupDescription: "{cm:GrupoInicio}"; Flags: unchecked

[Files]
Source: "..\tool\librespot\LICENSE"; DestDir: "{app}"; DestName: "LICENSE-librespot"; Flags: ignoreversion; BeforeInstall: ApartarAnterior
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Excludes: "librespot.exe,metadata-sidecar.exe,audio-fallback-sidecar.exe,libmpv-2.dll,media_kit_libs_windows_audio_plugin.dll"; Flags: ignoreversion recursesubdirs createallsubdirs; BeforeInstall: ApartarAnterior

[InstallDelete]
; Hasta la 1.7.3.123 eran programas aparte; ahora son DLL de neofy.exe.
Type: files; Name: "{app}\librespot.exe"
Type: files; Name: "{app}\metadata-sidecar.exe"
Type: files; Name: "{app}\audio-fallback-sidecar.exe"
Type: files; Name: "{app}\libmpv-2.dll"
Type: files; Name: "{app}\media_kit_libs_windows_audio_plugin.dll"
; Lo que apartó una actualización anterior y no se pudo borrar entonces.
Type: filesandordirs; Name: "{app}\anterior-*"

[Icons]
Name: "{group}\{#Nombre}"; Filename: "{app}\{#Ejecutable}"
Name: "{group}\{cm:UninstallProgram,{#Nombre}}"; Filename: "{uninstallexe}"; IconFilename: "{app}\{#Ejecutable}"
Name: "{autodesktop}\{#Nombre}"; Filename: "{app}\{#Ejecutable}"; Tasks: desktopicon
Name: "{userstartup}\{#Nombre}"; Filename: "{app}\{#Ejecutable}"; Tasks: startup

[Run]
Filename: "{app}\{#Ejecutable}"; Description: "{cm:LaunchProgram,{#Nombre}}"; Flags: nowait postinstall skipifsilent
Filename: "{app}\{#Ejecutable}"; Parameters: "{code:TrasActualizar}"; Flags: nowait runasoriginaluser; Check: AbrirAlTerminar

[UninstallRun]
Filename: "{sys}\taskkill.exe"; Parameters: "/F /IM neofy.exe"; Flags: runhidden; RunOnceId: "MatarApp"
Filename: "{sys}\taskkill.exe"; Parameters: "/F /IM librespot.exe"; Flags: runhidden; RunOnceId: "MatarAudio"
Filename: "{sys}\taskkill.exe"; Parameters: "/F /IM metadata-sidecar.exe"; Flags: runhidden; RunOnceId: "MatarMeta"
Filename: "{sys}\taskkill.exe"; Parameters: "/F /IM audio-fallback-sidecar.exe"; Flags: runhidden; RunOnceId: "MatarFallbackAudio"

[UninstallDelete]
Type: filesandordirs; Name: "{app}\anterior-*"
Type: filesandordirs; Name: "{userappdata}\neofy\art"
Type: filesandordirs; Name: "{userappdata}\neofy\librespot\audio"

[Code]
var
  PaginaClientId: TWizardPage;
  EditRedirect: TNewEdit;
  EditClientId: TNewEdit;
  EstadoClientId: TNewStaticText;
  UltimoProgreso: Integer;
  CarpetaPrograma: String;
  CarpetaAnterior: String;
  Apartados: TStringList;
  Instalado: Boolean;

{ NeoFy pasa /SINCERRAR=1 cuando sigue abierto durante la instalación. }
function SinCerrar(): Boolean;
begin
  Result := ExpandConstant('{param:sincerrar|0}') = '1';
end;

{ Con /SINCERRAR la versión nueva la abre el propio NeoFy, que le cede el sitio. }
function AbrirAlTerminar(): Boolean;
begin
  Result := WizardSilent and not SinCerrar;
end;

{ Windows no deja sobrescribir un programa abierto, pero sí moverlo dentro del
  mismo disco: el NeoFy que está en marcha sigue con sus archivos de siempre y
  los nuevos ocupan su sitio. }
procedure ApartarAnterior();
var
  Destino, Relativo: String;
begin
  if not SinCerrar then Exit;
  Destino := ExpandConstant(CurrentFileName);
  if not FileExists(Destino) then Exit;
  if Apartados = nil then
  begin
    Apartados := TStringList.Create;
    CarpetaPrograma := ExpandConstant('{app}');
    CarpetaAnterior := CarpetaPrograma + '\anterior-' +
                       GetDateTimeString('yyyymmddhhnnss', #0, #0);
  end;
  Relativo := Copy(Destino, Length(CarpetaPrograma) + 1, Length(Destino));
  if ForceDirectories(ExtractFileDir(CarpetaAnterior + Relativo)) and
     RenameFile(Destino, CarpetaAnterior + Relativo) then
    Apartados.Add(Relativo);
end;

{ Si la instalación no termina, los archivos apartados vuelven a su sitio. }
procedure DeinitializeSetup();
var
  i: Integer;
begin
  if Instalado or (Apartados = nil) then Exit;
  for i := Apartados.Count - 1 downto 0 do
  begin
    DeleteFile(CarpetaPrograma + Apartados[i]);
    RenameFile(CarpetaAnterior + Apartados[i], CarpetaPrograma + Apartados[i]);
  end;
  DelTree(CarpetaAnterior, True, True, True);
end;

{ NeoFy pinta su propia pantalla al actualizar: pasa /PROGRESO=archivo y el
  instalador, invisible, va escribiendo ahí de 0 a 100. }
procedure EscribirProgreso(Valor: Integer);
var
  Ruta: String;
begin
  Ruta := ExpandConstant('{param:progreso|}');
  if Ruta <> '' then
    SaveStringToFile(Ruta, IntToStr(Valor), False);
end;

procedure CurInstallProgressChanged(CurProgress, MaxProgress: Integer);
var
  Valor: Integer;
begin
  if MaxProgress <= 0 then Exit;
  { Se divide antes: con instaladores grandes, multiplicar por 100 se desborda. }
  if MaxProgress >= 100 then
    Valor := CurProgress div (MaxProgress div 100)
  else
    Valor := CurProgress * 100 div MaxProgress;
  if Valor > 100 then Valor := 100;
  if Valor = UltimoProgreso then Exit;
  UltimoProgreso := Valor;
  EscribirProgreso(Valor);
end;

function TrasActualizar(Param: String): String;
begin
  if ExpandConstant('{param:progreso|}') <> '' then
    Result := '--tras-actualizar'
  else
    Result := '';
end;

function ProcesoVivo(Nombre: String): Boolean;
var
  Codigo: Integer;
begin
  Result := Exec(ExpandConstant('{cmd}'),
                 '/C tasklist /FI "IMAGENAME eq ' + Nombre + '" /NH | ' +
                 'find /I "' + Nombre + '" >nul',
                 '', SW_HIDE, ewWaitUntilTerminated, Codigo) and (Codigo = 0);
end;

function EsperarAQueMuera(Nombre: String; Intentos: Integer): Boolean;
var
  i: Integer;
begin
  for i := 1 to Intentos do
  begin
    if not ProcesoVivo(Nombre) then
    begin
      Result := True;
      Exit;
    end;
    Sleep(250);
  end;
  Result := not ProcesoVivo(Nombre);
end;

function InitializeSetup(): Boolean;
var
  Codigo: Integer;
begin
  UltimoProgreso := -1;
  EscribirProgreso(0);
  if SinCerrar then
  begin
    Result := True;
    Exit;
  end;
  EsperarAQueMuera('neofy.exe', 16);

  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM neofy.exe', '',
       SW_HIDE, ewWaitUntilTerminated, Codigo);
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM librespot.exe', '',
       SW_HIDE, ewWaitUntilTerminated, Codigo);
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM metadata-sidecar.exe', '',
       SW_HIDE, ewWaitUntilTerminated, Codigo);
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM audio-fallback-sidecar.exe', '',
       SW_HIDE, ewWaitUntilTerminated, Codigo);

  EsperarAQueMuera('neofy.exe', 40);
  EsperarAQueMuera('librespot.exe', 40);
  EsperarAQueMuera('metadata-sidecar.exe', 40);
  EsperarAQueMuera('audio-fallback-sidecar.exe', 40);
  Result := True;
end;

procedure AbrirPanel(Sender: TObject);
var
  Codigo: Integer;
begin
  ShellExec('open', 'https://developer.spotify.com/dashboard', '', '',
            SW_SHOWNORMAL, ewNoWait, Codigo);
end;

function ClientIdGuardado(): String;
var
  Contenido: AnsiString;
  Inicio, Fin: Integer;
begin
  Result := '';
  if not LoadStringFromFile(ExpandConstant('{userappdata}\neofy\config.json'),
                            Contenido) then
    Exit;
  Inicio := Pos('"clientId"', Contenido);
  if Inicio = 0 then Exit;
  Inicio := Inicio + Length('"clientId"');
  while (Inicio <= Length(Contenido)) and (Contenido[Inicio] <> '"') do
    Inicio := Inicio + 1;
  Inicio := Inicio + 1;
  Fin := Inicio;
  while (Fin <= Length(Contenido)) and (Contenido[Fin] <> '"') do
    Fin := Fin + 1;
  Result := Copy(Contenido, Inicio, Fin - Inicio);
end;

{ Devuelve 0 si el texto es un Client ID bien formado (32 hexadecimales),
  1 si la longitud es otra, 2 si hay caracteres que no son 0-9 / A-F. }
function FormatoClientId(Valor: String): Integer;
var
  i: Integer;
  C: Char;
begin
  Result := 0;
  for i := 1 to Length(Valor) do
  begin
    C := Valor[i];
    if not (((C >= '0') and (C <= '9')) or
            ((C >= 'a') and (C <= 'f')) or
            ((C >= 'A') and (C <= 'F'))) then
    begin
      Result := 2;
      Exit;
    end;
  end;
  if Length(Valor) <> 32 then
    Result := 1;
end;

{ Sustituye %1 por un número en un texto traducido. }
function ConNumero(Texto: String; Numero: Integer): String;
begin
  Result := Texto;
  StringChangeEx(Result, '%1', IntToStr(Numero), True);
end;

{ Muestra el estado del campo y deja pasar solo si está vacío o bien formado. }
procedure ActualizarEstadoClientId(Sender: TObject);
var
  Valor: String;
  Formato: Integer;
begin
  Valor := Trim(EditClientId.Text);
  Formato := FormatoClientId(Valor);
  if Valor = '' then
  begin
    EstadoClientId.Font.Color := clGrayText;
    EstadoClientId.Caption := CustomMessage('EstadoVacio');
  end
  else if Formato = 2 then
  begin
    EstadoClientId.Font.Color := $4D48E5;
    EstadoClientId.Caption := CustomMessage('EstadoFormato');
  end
  else if Formato = 1 then
  begin
    if Length(Valor) > 32 then
      EstadoClientId.Font.Color := $4D48E5
    else
      EstadoClientId.Font.Color := clGrayText;
    if Length(Valor) > 32 then
      EstadoClientId.Caption := CustomMessage('EstadoFormato')
    else
      EstadoClientId.Caption := ConNumero(CustomMessage('EstadoLongitud'),
                                          Length(Valor));
  end
  else
  begin
    EstadoClientId.Font.Color := $4F9E2E;
    EstadoClientId.Caption := CustomMessage('EstadoCorrecto');
  end;

  if (WizardForm <> nil) and (WizardForm.CurPageID = PaginaClientId.ID) then
    WizardForm.NextButton.Enabled := (Valor = '') or (Formato = 0);
end;

{ TNewEdit no copia al portapapeles: se usa clip.exe, sin salto de línea final. }
procedure CopiarRedirect(Sender: TObject);
var
  Codigo: Integer;
begin
  Exec(ExpandConstant('{cmd}'),
       '/C <nul set /p="{#RedirectUri}"| clip', '', SW_HIDE,
       ewWaitUntilTerminated, Codigo);
  TNewButton(Sender).Caption := CustomMessage('Copiado');
end;

{ Crea una etiqueta de la página; devuelve su borde inferior. }
function Etiqueta(Pagina: TWizardPage; Texto: String; Y: Integer;
                  Negrita: Boolean): TNewStaticText;
begin
  Result := TNewStaticText.Create(Pagina);
  Result.Parent := Pagina.Surface;
  Result.Left := 0;
  Result.Top := Y;
  Result.Width := Pagina.SurfaceWidth;
  Result.AutoSize := False;
  Result.WordWrap := True;
  Result.Caption := Texto;
  if Negrita then
    Result.Font.Style := [fsBold];
  Result.Height := ScaleY(16);
end;

procedure InitializeWizard();
var
  E: TNewStaticText;
  Boton: TNewButton;
  Y, Ancho, AnchoBoton, Hueco: Integer;
begin
  PaginaClientId := CreateCustomPage(wpSelectTasks,
    CustomMessage('ClientIdTitulo'), CustomMessage('ClientIdSubtitulo'));

  Hueco := ScaleX(8);
  AnchoBoton := ScaleX(96);
  Ancho := PaginaClientId.SurfaceWidth - AnchoBoton - Hueco;

  { Paso 1: panel de Spotify }
  E := Etiqueta(PaginaClientId, CustomMessage('Paso1'), 0, True);
  Y := E.Top + E.Height + ScaleY(2);
  E := Etiqueta(PaginaClientId, CustomMessage('Paso1Detalle'), Y, False);
  E.Font.Color := clGrayText;
  E.Height := ScaleY(28);
  Y := E.Top + E.Height + ScaleY(4);

  Boton := TNewButton.Create(PaginaClientId);
  Boton.Parent := PaginaClientId.Surface;
  Boton.Left := 0;
  Boton.Top := Y;
  Boton.Width := AnchoBoton + ScaleX(72);
  Boton.Height := ScaleY(23);
  Boton.Caption := CustomMessage('AbrirPanel');
  Boton.OnClick := @AbrirPanel;
  Y := Boton.Top + Boton.Height + ScaleY(18);

  { Paso 2: Redirect URI }
  E := Etiqueta(PaginaClientId, CustomMessage('Paso2'), Y, True);
  Y := E.Top + E.Height + ScaleY(2);
  E := Etiqueta(PaginaClientId, CustomMessage('Paso2Detalle'), Y, False);
  E.Font.Color := clGrayText;
  E.Height := ScaleY(28);
  Y := E.Top + E.Height + ScaleY(4);

  EditRedirect := TNewEdit.Create(PaginaClientId);
  EditRedirect.Parent := PaginaClientId.Surface;
  EditRedirect.Left := 0;
  EditRedirect.Top := Y;
  EditRedirect.Width := Ancho;
  EditRedirect.ReadOnly := True;
  EditRedirect.Text := '{#RedirectUri}';

  Boton := TNewButton.Create(PaginaClientId);
  Boton.Parent := PaginaClientId.Surface;
  Boton.Left := Ancho + Hueco;
  Boton.Top := Y - ScaleY(1);
  Boton.Width := AnchoBoton;
  Boton.Height := EditRedirect.Height + ScaleY(2);
  Boton.Caption := CustomMessage('Copiar');
  Boton.OnClick := @CopiarRedirect;
  Y := EditRedirect.Top + EditRedirect.Height + ScaleY(18);

  { Paso 3: Client ID }
  E := Etiqueta(PaginaClientId, CustomMessage('Paso3'), Y, True);
  Y := E.Top + E.Height + ScaleY(2);
  E := Etiqueta(PaginaClientId, CustomMessage('Paso3Detalle'), Y, False);
  E.Height := ScaleY(28);
  E.Font.Color := clGrayText;
  Y := E.Top + E.Height + ScaleY(4);

  EditClientId := TNewEdit.Create(PaginaClientId);
  EditClientId.Parent := PaginaClientId.Surface;
  EditClientId.Left := 0;
  EditClientId.Top := Y;
  EditClientId.Width := PaginaClientId.SurfaceWidth;
  EditClientId.MaxLength := 64;
  if ExpandConstant('{param:clientid|}') <> '' then
    EditClientId.Text := ExpandConstant('{param:clientid|}')
  else
    EditClientId.Text := ClientIdGuardado();
  EditClientId.OnChange := @ActualizarEstadoClientId;

  Y := EditClientId.Top + EditClientId.Height + ScaleY(6);

  EstadoClientId := Etiqueta(PaginaClientId, '', Y, False);
  EstadoClientId.Height := ScaleY(30);
  ActualizarEstadoClientId(nil);
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if CurPageID = PaginaClientId.ID then
  begin
    ActualizarEstadoClientId(nil);
    // El cursor queda ya en el campo: se puede pegar sin hacer clic antes.
    WizardForm.ActiveControl := EditClientId;
  end;
end;

function NextButtonClick(PageID: Integer): Boolean;
var
  Valor: String;
begin
  Result := True;
  if PageID <> PaginaClientId.ID then Exit;

  Valor := Trim(EditClientId.Text);
  if Valor = '' then Exit; // Se permite seguir y configurarlo luego.

  if FormatoClientId(Valor) = 2 then
  begin
    MsgBox(CustomMessage('ErrorFormato'), mbError, MB_OK);
    Result := False;
  end
  else if Length(Valor) <> 32 then
  begin
    MsgBox(ConNumero(CustomMessage('ErrorLongitud'), Length(Valor)),
           mbError, MB_OK);
    Result := False;
  end;
end;

procedure GuardarClientId(Valor: String);
var
  Ruta, Dir: String;
  Contenido: AnsiString;
  Inicio, Fin: Integer;
begin
  Dir := ExpandConstant('{userappdata}\neofy');
  if not DirExists(Dir) then
    ForceDirectories(Dir);
  Ruta := Dir + '\config.json';

  if LoadStringFromFile(Ruta, Contenido) and (Pos('"clientId"', Contenido) > 0) then
  begin
    Inicio := Pos('"clientId"', Contenido) + Length('"clientId"');
    while (Inicio <= Length(Contenido)) and (Contenido[Inicio] <> '"') do
      Inicio := Inicio + 1;
    Inicio := Inicio + 1;
    Fin := Inicio;
    while (Fin <= Length(Contenido)) and (Contenido[Fin] <> '"') do
      Fin := Fin + 1;
    Contenido := Copy(Contenido, 1, Inicio - 1) + Valor +
                 Copy(Contenido, Fin, Length(Contenido) - Fin + 1);
  end
  else
  begin
    // Sin clave clientId: se inserta en el JSON existente y se conserva el resto
    // de ajustes del usuario. Solo se crea un JSON nuevo si no hay objeto.
    Inicio := 0;
    if Length(Contenido) > 0 then
      Inicio := Pos('{', Contenido);
    if Inicio > 0 then
    begin
      Fin := Inicio + 1;
      while (Fin <= Length(Contenido)) and
            ((Contenido[Fin] = ' ') or (Contenido[Fin] = #9) or
             (Contenido[Fin] = #13) or (Contenido[Fin] = #10)) do
        Fin := Fin + 1;
      if (Fin <= Length(Contenido)) and (Contenido[Fin] = '}') then
        Contenido := Copy(Contenido, 1, Inicio) + '"clientId":"' + Valor + '"' +
                     Copy(Contenido, Inicio + 1, Length(Contenido))
      else
        Contenido := Copy(Contenido, 1, Inicio) + '"clientId":"' + Valor + '",' +
                     Copy(Contenido, Inicio + 1, Length(Contenido));
    end
    else
      Contenido := '{"clientId":"' + Valor + '"}';
  end;

  SaveStringToFile(Ruta, Contenido, False);
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Valor: String;
begin
  if CurStep <> ssPostInstall then Exit;
  Instalado := True;
  Valor := Trim(EditClientId.Text);
  if Valor <> '' then
    GuardarClientId(Valor);
end;
