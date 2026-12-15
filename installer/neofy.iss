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

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "startup"; Description: "{cm:TareaInicio}"; GroupDescription: "{cm:GrupoInicio}"; Flags: unchecked

[Files]
Source: "..\tool\librespot\LICENSE"; DestDir: "{app}"; DestName: "LICENSE-librespot"; Flags: ignoreversion
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Excludes: "yt-dlp.exe,libmpv-2.dll,media_kit_libs_windows_audio_plugin.dll"; Flags: ignoreversion recursesubdirs createallsubdirs

[InstallDelete]
Type: files; Name: "{app}\yt-dlp.exe"
Type: files; Name: "{app}\libmpv-2.dll"
Type: files; Name: "{app}\media_kit_libs_windows_audio_plugin.dll"

[Icons]
Name: "{group}\{#Nombre}"; Filename: "{app}\{#Ejecutable}"
Name: "{group}\{cm:UninstallProgram,{#Nombre}}"; Filename: "{uninstallexe}"; IconFilename: "{app}\{#Ejecutable}"
Name: "{autodesktop}\{#Nombre}"; Filename: "{app}\{#Ejecutable}"; Tasks: desktopicon
Name: "{userstartup}\{#Nombre}"; Filename: "{app}\{#Ejecutable}"; Tasks: startup

[Run]
Filename: "{app}\{#Ejecutable}"; Description: "{cm:LaunchProgram,{#Nombre}}"; Flags: nowait postinstall skipifsilent
Filename: "{app}\{#Ejecutable}"; Flags: nowait runasoriginaluser; Check: WizardSilent

[UninstallRun]
Filename: "{sys}\taskkill.exe"; Parameters: "/F /IM neofy.exe"; Flags: runhidden; RunOnceId: "MatarApp"
Filename: "{sys}\taskkill.exe"; Parameters: "/F /IM librespot.exe"; Flags: runhidden; RunOnceId: "MatarAudio"
Filename: "{sys}\taskkill.exe"; Parameters: "/F /IM metadata-sidecar.exe"; Flags: runhidden; RunOnceId: "MatarMeta"
Filename: "{sys}\taskkill.exe"; Parameters: "/F /IM audio-fallback-sidecar.exe"; Flags: runhidden; RunOnceId: "MatarFallbackAudio"

[UninstallDelete]
Type: filesandordirs; Name: "{userappdata}\neofy\art"
Type: filesandordirs; Name: "{userappdata}\neofy\librespot\audio"

[Code]
var
  PaginaClientId: TWizardPage;
  EditRedirect: TNewEdit;
  EditClientId: TNewEdit;
  EstadoClientId: TNewStaticText;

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
  Boton.Width := AnchoBoton + ScaleX(24);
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
  Valor := Trim(EditClientId.Text);
  if Valor <> '' then
    GuardarClientId(Valor);
end;
