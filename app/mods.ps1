# ============================================================================================================
#  Las Vegas · lanzador de 1lence (cuenta de GitHub: 1ilence)
#  Copyright (c) 2026 1lence. Todos los derechos reservados. Ver LICENCIA.txt.
# ============================================================================================================
#
# Vista "Mods": instala y quita mods en cada emulador, y las copias automáticas de partidas.
# Se carga desde LasVegas.ps1 (usa sus controles, colores y funciones).
#
# Cada emulador tiene sus propios mods: arriba se elige de cuál se ven (arranca en el elegido en Inicio).
# Cada mod se baja de la última versión de su repo en GitHub y se verifica con la huella que publica GitHub
# (o el SHA256SUMS del autor). Va todo en la carpeta del .exe del emulador (la misma que usan sus instaladores):
#   VISE      xinput1_4.dll, vise_core.dll, ViceHook.dll, vise-bundle.json, vise.ini, profiles\, plugins\ (su menú, mouse y teclado, Luau, VFS).
#   Plugins   NoCompileBar, ViceMon y Modmee: en plugins\ (necesitan VISE).
#   Kerosene  xinput1_4.dll (su cargador, que arranca ViceHook) y mods\ (ViceHook.dll, Kerosene.asi, Kerosene\).
#   Otros     SumoNoir Achievements y Protagonist Swap: un .dll en mods\ (el emulador los carga solo).
# VISE y Kerosene usan el mismo archivo para arrancar (xinput1_4.dll): va uno u otro. El launcher guarda una copia
# del cargador de cada uno en datos\mods\<emulador>\, así se puede pasar de uno al otro sin volver a bajar nada.
# Los demás choques salen de los datos de cada mod (usa: lo que toca; tecla): si dos chocan, al prender uno se
# apaga el otro (sus archivos quedan como .apagado, instalados).
# Lo que se instala queda anotado (datos\mods\<emulador>\<mod>.json) y al quitarlo se borra solo eso.
# Si ya había un xinput1_4.dll que no es de ningún mod, se guarda y vuelve cuando no queda ningún cargador.

$ModsDir = Join-Path $Datos 'mods'
$ModsEmus = @('vodka', 'larpcity' | Where-Object { $Emuladores.Contains($_) })   # el orden de Inicio
$ConVise = @('vodka', 'larpcity')
$ModsCat = [ordered]@{
  vise = @{ id = 'vise'; nombre = 'VISE'; repo = 'letilav0/VISE'; asset = '^VISE-Runner-Bundle-.*-windows-x64\.zip$'; sumas = '^SHA256SUMS\.txt$'; cargador = $true
    emus = $ConVise; usa = @('xinput1_4.dll'); tecla = 'F4'
    chip = (T 'LA BASE'); desc = (T 'Carga los otros mods (plugins y scripts) y trae su propio menú de trucos: tecla F4.') }
  nocompilebar = @{ id = 'nocompilebar'; nombre = 'NoCompileBar'; repo = 'zro-zro-zro-zro/NoCompileBar'; asset = '^NoCompileBar-.*\.zip$'; sumas = $null; necesita = 'vise'
    emus = $ConVise; desc = (T 'Saca la barra de "Compilando pipelines" de arriba (las sigue armando igual).') }
  vicemon = @{ id = 'vicemon'; nombre = 'ViceMon'; repo = 'PEVsufferer/ViceMon'; asset = '^ViceMon-.*-win64\.zip$'; sumas = '^SHA256SUMS\.txt$'; necesita = 'vise'
    emus = $ConVise; desc = (T 'Muestra los FPS, el tiempo de cada cuadro y la memoria de video, arriba a la izquierda.') }
  kerosene = @{ id = 'kerosene'; nombre = 'Kerosene'; repo = 'ACDevkit/Kerosene'; asset = '^Kerosene-.*-larp\.zip$'; sumas = 'SHA256SUMS\.txt$'; cargador = $true
    emus = $ConVise; usa = @('xinput1_4.dll'); tecla = 'F4'
    desc = (T 'Menú de trucos completo (F4): modo dios, autos, ropa, clima, teletransporte y más.') }
  logros = @{ id = 'logros'; nombre = 'SumoNoir Achievements'; repo = 'Sumo1433/SumoNoir-Achievements'; asset = '^SumoNoir-Achievements-.*\.zip$'; sumas = $null
    emus = @('vodka', 'larpcity'); usa = @('mods\Achievements.dll'); tecla = 'F11'
    desc = (T 'Logros como en la consola: aviso al ganar uno y lista con tu progreso y el 100% (F11).') }
  modmee = @{ id = 'modmee'; nombre = 'Modmee Character Editor'; repo = 'Modmee/modmee-character-editor'; asset = '^ModmeeCharacterEditor-.*\.zip$'; sumas = $null; necesita = 'vise'
    emus = $ConVise; usa = @('aspecto'); tecla = 'F5'
    desc = (T 'Editor de personaje (F5): cara, cuerpo, pelo, ropa y looks guardados.') }
  protagonist = @{ id = 'protagonist'; nombre = 'Protagonist Swap'; repo = 'Sweet-Victory/protagonist-swap-mod'; asset = '^protagonist-swap\.dll$'; sumas = $null
    emus = @('vodka'); usa = @('aspecto'); tecla = 'Re Pág'
    desc = (T 'Jugá con otro personaje de la historia en lugar de Lucia o Jason. Menú en Re Pág. Pesa unos 800 MB.') }
}
# Los que son solo para un emulador que no está en el catálogo (VODKA sin instalar) no se muestran.
foreach ($k in @($ModsCat.Keys)) { if (-not @($ModsCat[$k].emus | Where-Object { $ModsEmus -contains $_ }).Count) { $ModsCat.Remove($k) } }

# ---------- dónde y qué hay ----------
# El emulador que se está viendo en Mods (no cambia con cuál se juega).
$script:modsEmu = $script:sel
function ModsEm { Emu $script:modsEmu }
function Mod-Disponible($emuId, $modId) { @($ModsCat[$modId].emus) -contains $emuId }
# La carpeta del .exe del emulador (ahí van los mods), o $null si no está instalado o no lleva mods.
function Mods-Carpeta($emuId) {
  if ($ModsEmus -notcontains $emuId -or -not (Emu-Instalado $emuId)) { return $null }
  $e = Emu $emuId
  switch ($emuId) { 'larpcity' { Larp-Rel $e } 'larpamd' { Join-Path $e.dir 'bin' } default { $e.dir } }
}
function Mods-Datos($emuId) { $d = Join-Path $ModsDir $emuId; New-Item -ItemType Directory -Force $d | Out-Null; $d }
function Mod-Registro($emuId, $modId) {
  $a = Join-Path (Join-Path $ModsDir $emuId) "$modId.json"
  if (Test-Path $a) { try { return (Get-Content $a -Raw | ConvertFrom-Json) } catch {} }
  $null
}
function Huella($a) { if ($a -and (Test-Path -LiteralPath $a)) { (Get-FileHash -LiteralPath $a -Algorithm SHA256).Hash } else { $null } }
# El primer archivo propio del mod (no el cargador): con él se sabe si está y si está apagado.
function Mod-Primero($r) { @(@($r.archivos) | Where-Object { $_ -ne 'xinput1_4.dll' }) | Select-Object -First 1 }
function Mod-Instalado($emuId, $modId) {
  $r = Mod-Registro $emuId $modId; $g = Mods-Carpeta $emuId
  if (-not $r -or -not $g) { return $false }
  # Si el emulador se reinstaló y se llevó los archivos, ya no cuenta como instalado.
  $x = Mod-Primero $r; if (-not $x) { return $true }
  $a = Join-Path $g $x
  (Test-Path -LiteralPath $a) -or (Test-Path -LiteralPath "$a.apagado")
}
function Mod-Apagado($emuId, $modId) {
  $r = Mod-Registro $emuId $modId; $g = Mods-Carpeta $emuId
  if (-not $r -or -not $g) { return $false }
  $x = Mod-Primero $r; if (-not $x) { return $false }
  Test-Path -LiteralPath (Join-Path $g "$x.apagado")
}
# El cargador que está puesto ahora: 'vise', 'kerosene' u $null.
function Cargador-Activo($emuId) {
  $g = Mods-Carpeta $emuId; if (-not $g) { return $null }
  $h = Huella (Join-Path $g 'xinput1_4.dll'); if (-not $h) { return $null }
  foreach ($id in 'vise', 'kerosene') { if ($h -eq (Huella (Join-Path (Join-Path $ModsDir $emuId) "xinput-$id.dll"))) { return $id } }
  $null
}
function Mod-Activo($emuId, $modId) {
  if (-not (Mod-Instalado $emuId $modId)) { return $false }
  $m = $ModsCat[$modId]
  if ($m.cargador) { return (Cargador-Activo $emuId) -eq $modId }
  if (Mod-Apagado $emuId $modId) { return $false }
  if ($m.necesita) { return (Cargador-Activo $emuId) -eq $m.necesita }
  $true
}

# ---------- choques ----------
# Por qué dos mods no pueden ir juntos (o $null si pueden): lo que tocan los dos (usa) o la misma tecla.
function Mods-Choque($a, $b) {
  if ($a.id -eq $b.id) { return $null }
  $comun = @(@($a.usa) | Where-Object { $_ -and @($b.usa) -contains $_ })
  if ($comun -contains 'xinput1_4.dll') { return (T 'los dos arrancan con el mismo archivo') }
  if ($comun -contains 'aspecto') { return (T 'los dos cambian el aspecto del personaje') }
  if ($comun.Count) { return (T 'usan el mismo archivo') }
  # VISE y Kerosene usan F4 pero nunca van juntos (los separa el cargador).
  if ($a.tecla -and $a.tecla -eq $b.tecla -and -not ($a.cargador -or $b.cargador)) { return ((T 'los dos usan la tecla {0}') -f $a.tecla) }
  $null
}
# Las etiquetas de la tarjeta, sacadas de los datos: la base, qué necesita, con qué no va y si su tecla ya la usa el emulador.
function Mod-Chips($emuId, $m) {
  $l = @()
  if ($m.chip) { $l += $m.chip }
  if ($m.necesita) { $l += ((T 'NECESITA {0}') -f $ModsCat[$m.necesita].nombre.ToUpper()) }
  foreach ($o in $ModsCat.Values) { if ((Mod-Disponible $emuId $o.id) -and (Mods-Choque $m $o)) { $l += ((T 'NO VA CON {0}') -f $o.nombre.ToUpper()) } }
  foreach ($tk in @((Emu $emuId).teclas)) { if ($m.tecla -and $tk[0] -eq $m.tecla) { $l += ((T '{0} YA LA USA {1}') -f $m.tecla, (Emu $emuId).nombre.ToUpper()) } }
  $l -join '   ·   '
}
# Apaga o prende un mod que no es cargador: sus archivos pasan a .apagado (siguen instalados) y vuelven.
function Mod-Apagar-Archivos($emuId, $modId) {
  $g = Mods-Carpeta $emuId; $r = Mod-Registro $emuId $modId
  foreach ($x in @(@($r.archivos) | Where-Object { $_ -ne 'xinput1_4.dll' })) { $a = Join-Path $g $x; if (Test-Path -LiteralPath $a) { Move-Item -LiteralPath $a "$a.apagado" -Force } }
}
function Mod-Prender-Archivos($emuId, $modId) {
  $g = Mods-Carpeta $emuId; $r = Mod-Registro $emuId $modId
  foreach ($x in @(@($r.archivos) | Where-Object { $_ -ne 'xinput1_4.dll' })) { $a = Join-Path $g $x; if (Test-Path -LiteralPath "$a.apagado") { Move-Item -LiteralPath "$a.apagado" $a -Force } }
}
# Antes de instalar o prender un mod: si alguno prendido choca con él, pregunta y lo apaga.
# (VISE y Kerosene entre ellos no: eso lo maneja el cargador.)
function Mods-Despejar($emuId, $modId) {
  $m = $ModsCat[$modId]
  $otros = @(foreach ($o in $ModsCat.Values) {
    if ($m.cargador -and $o.cargador) { continue }
    $mot = Mods-Choque $m $o
    if ($mot -and (Mod-Disponible $emuId $o.id) -and (Mod-Activo $emuId $o.id)) { @{ m = $o; mot = $mot } }
  })
  foreach ($x in $otros) {
    $r = [System.Windows.Forms.MessageBox]::Show(((T "{0} y {1} no pueden ir juntos: {2}.`n`n¿Apago {1}? Queda instalado y lo podés volver a prender cuando quieras.") -f $m.nombre, $x.m.nombre, $x.mot), 'Las Vegas', 'YesNo')
    if ($r -ne 'Yes') { return $false }
  }
  foreach ($x in $otros) { Mod-Apagar-Archivos $emuId $x.m.id }
  $true
}

# ---------- bajar ----------
function Mods-Esperar($tarea, $texto) {
  $lblModsInfo.Text = $texto; $lblModsInfo.ForeColor = $Lila
  while (-not $tarea.IsCompleted) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 60 }
  if ($tarea.IsFaulted) { throw $tarea.Exception.InnerException }
}
function Mods-Web { $wc = New-Object System.Net.WebClient; $wc.Headers.Add('User-Agent', 'LasVegas-Lanzador'); $wc.Encoding = [Text.Encoding]::UTF8; $wc }
# Baja la última versión del mod y la deja descomprimida. Devuelve @{ dir; version }.
function Bajar-Mod($m) {
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $wc = Mods-Web
  $j = $null; $t = $wc.DownloadStringTaskAsync("https://api.github.com/repos/$($m.repo)/releases/latest")
  Mods-Esperar $t ((T "Buscando la última versión de {0}…") -f $m.nombre)
  $j = $t.Result | ConvertFrom-Json
  $as = @($j.assets | Where-Object { $_.name -match $m.asset }) | Select-Object -First 1
  if (-not $as) { throw ((T "No encontré el archivo de {0} en su página de GitHub.") -f $m.nombre) }
  $baj = Join-Path $ModsDir 'descargas'; New-Item -ItemType Directory -Force $baj | Out-Null
  $zip = Join-Path $baj $as.name
  $wc2 = Mods-Web; $t2 = $wc2.DownloadFileTaskAsync($as.browser_download_url, $zip)
  Mods-Esperar $t2 ((T "Bajando {0} {1} ({2} MB)…") -f $m.nombre, $j.tag_name, ([Math]::Round($as.size / 1MB, 1)))
  $esperada = $null
  # La huella que guarda GitHub del archivo subido por el autor; si no está, la de su SHA256SUMS.
  if ([string]$as.digest -match '^sha256:([0-9a-fA-F]{64})$') { $esperada = $Matches[1].ToUpper() }
  elseif ($m.sumas) {
    $sa = @($j.assets | Where-Object { $_.name -match $m.sumas }) | Select-Object -First 1
    if ($sa) {
      $wc3 = Mods-Web; $t3 = $wc3.DownloadStringTaskAsync($sa.browser_download_url)
      Mods-Esperar $t3 (T 'Verificando el archivo…')
      $linea = @($t3.Result -split "`n" | Where-Object { $_ -match [regex]::Escape($as.name) }) | Select-Object -First 1
      if ($linea -match '^\s*([0-9a-fA-F]{64})') { $esperada = $Matches[1].ToUpper() }
    }
  }
  if ($esperada -and (Huella $zip) -ne $esperada) { Remove-Item $zip -Force -ErrorAction SilentlyContinue; throw ((T "El archivo de {0} no coincide con el que publicó su autor: no lo instalo.") -f $m.nombre) }
  $dir = Join-Path $baj ($m.id + '-' + (Get-Date -Format 'yyyyMMddHHmmss'))
  # Un mod publicado como un solo .dll (Protagonist Swap) no se descomprime: va tal cual.
  if ($zip -notmatch '\.zip$') { New-Item -ItemType Directory -Force $dir | Out-Null; Move-Item -LiteralPath $zip (Join-Path $dir $as.name) -Force }
  else {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $dir)
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
  }
  @{ dir = $dir; version = [string]$j.tag_name }
}

# ---------- instalar y quitar ----------
# Copia un archivo del mod a la carpeta del emulador y lo anota. $siNoHay: no pisa uno que ya esté (vise.ini, SDL3.dll).
function Mod-Copiar($desde, $g, $rel, $lista, [switch]$siNoHay) {
  $dst = Join-Path $g $rel
  if ($siNoHay -and (Test-Path -LiteralPath $dst)) { return }
  New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
  Copy-Item -LiteralPath $desde $dst -Force
  Remove-Item -LiteralPath "$dst.apagado" -Force -ErrorAction SilentlyContinue
  [void]$lista.Add($rel)
}
function Mod-Copiar-Carpeta($desde, $g, $relBase, $lista) {
  if (-not (Test-Path -LiteralPath $desde)) { return }
  $desde = (Get-Item -LiteralPath $desde).FullName   # ruta larga (sin ADMINI~1), igual que la de los archivos
  foreach ($a in Get-ChildItem -LiteralPath $desde -Recurse -File) {
    Mod-Copiar $a.FullName $g (Join-Path $relBase $a.FullName.Substring($desde.Length).TrimStart('\')) $lista
  }
}
# Pone el cargador de un mod (VISE o Kerosene). Si había un xinput1_4.dll ajeno, lo guarda antes.
function Poner-Cargador($emuId, $modId) {
  $g = Mods-Carpeta $emuId; $dd = Mods-Datos $emuId
  $dst = Join-Path $g 'xinput1_4.dll'
  if ((Test-Path $dst) -and -not (Cargador-Activo $emuId) -and -not (Test-Path (Join-Path $dd 'xinput-original.dll'))) { Copy-Item $dst (Join-Path $dd 'xinput-original.dll') -Force }
  Copy-Item (Join-Path $dd "xinput-$modId.dll") $dst -Force
}
function Pregunta-Cargador($emuId, $base) {
  $otro = if ($base -eq 'vise') { 'kerosene' } else { 'vise' }
  if ((Cargador-Activo $emuId) -ne $otro) { return $true }
  $r = [System.Windows.Forms.MessageBox]::Show(((T "{0} y {1} no pueden ir juntos: los dos arrancan con el mismo archivo.`n`n¿Desactivo {1}? Queda instalado y lo podés volver a activar cuando quieras.") -f $ModsCat[$base].nombre, $ModsCat[$otro].nombre), 'Las Vegas', 'YesNo')
  $r -eq 'Yes'
}
function Instalar-Mod($modId) {
  $em = ModsEm; $m = $ModsCat[$modId]; $g = Mods-Carpeta $em.id
  if (-not $g -or -not (Mod-Disponible $em.id $modId)) { return $false }
  if (Get-Process -Name $em.proceso -ErrorAction SilentlyContinue) { Mensaje ((T "Cerrá el juego antes de instalar mods: {0} está abierto.") -f $($em.nombre)); return $false }
  # Plugins: primero VISE (y que sea el cargador puesto).
  if ($m.necesita) {
    if (-not (Mod-Instalado $em.id $m.necesita)) { if (-not (Instalar-Mod $m.necesita)) { return $false } }
    elseif ((Cargador-Activo $em.id) -ne $m.necesita) { if (-not (Activar-Mod $m.necesita)) { return $false } }
  }
  if ($m.cargador -and -not (Pregunta-Cargador $em.id $modId)) { return $false }
  if (-not (Mods-Despejar $em.id $modId)) { return $false }
  try {
    $b = Bajar-Mod $m
    $lblModsInfo.Text = ((T "Instalando {0}…") -f $m.nombre)
    $lista = New-Object System.Collections.ArrayList
    $dd = Mods-Datos $em.id
    switch ($modId) {
      'vise' {
        $raiz = @(Get-ChildItem -LiteralPath $b.dir -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'vise_core.dll') }) | Select-Object -First 1
        if (-not $raiz) { throw 'VISE: falta vise_core.dll' }
        $r = $raiz.FullName
        Copy-Item (Join-Path $r 'xinput1_4.dll') (Join-Path $dd 'xinput-vise.dll') -Force
        Mod-Copiar (Join-Path $r 'vise_core.dll') $g 'vise_core.dll' $lista
        # desde la 1.x: el puente de ViceHook (lo usan ViceMon y otros plugins), su manifiesto y los idiomas de su menú
        foreach ($x in 'ViceHook.dll', 'vise-bundle.json') { if (Test-Path -LiteralPath (Join-Path $r $x)) { Mod-Copiar (Join-Path $r $x) $g $x $lista } }
        Mod-Copiar (Join-Path $r 'vise.ini') $g 'vise.ini' $lista -siNoHay
        Mod-Copiar-Carpeta (Join-Path $r 'plugins\locales') $g 'plugins\locales' $lista
        Mod-Copiar-Carpeta (Join-Path $r 'profiles') $g 'profiles' $lista
        foreach ($a in Get-ChildItem -LiteralPath (Join-Path $r 'plugins') -Filter '*.asi' -File) { Mod-Copiar $a.FullName $g "plugins\$($a.Name)" $lista }
        foreach ($c in 'scripts', 'mods') { New-Item -ItemType Directory -Force (Join-Path $g $c) | Out-Null }
        [void]$lista.Add('xinput1_4.dll')
      }
      'nocompilebar' { Mod-Copiar (Join-Path $b.dir 'plugins\NoCompileBar.asi') $g 'plugins\NoCompileBar.asi' $lista }
      'vicemon' { Mod-Copiar (Join-Path $b.dir 'ViceMon.asi') $g 'plugins\ViceMon.asi' $lista }
      'kerosene' {
        Copy-Item (Join-Path $b.dir 'bin\xinput1_4.dll') (Join-Path $dd 'xinput-kerosene.dll') -Force
        Mod-Copiar-Carpeta (Join-Path $b.dir 'mods') $g 'mods' $lista
        if (Test-Path (Join-Path $b.dir 'sdl3\SDL3.dll')) { Mod-Copiar (Join-Path $b.dir 'sdl3\SDL3.dll') $g 'SDL3.dll' $lista -siNoHay }
        [void]$lista.Add('xinput1_4.dll')
      }
      # Todo (nombres, descripciones e íconos) va dentro del .dll.
      'logros' { Mod-Copiar (Join-Path $b.dir 'mods\Achievements.dll') $g 'mods\Achievements.dll' $lista }
      # Solo la carpeta plugins del zip (assets y source no hacen falta para jugar).
      'modmee' {
        if (-not (Test-Path (Join-Path $b.dir 'plugins\modmee.asi'))) { throw 'Modmee: falta plugins\modmee.asi' }
        Mod-Copiar (Join-Path $b.dir 'plugins\modmee.asi') $g 'plugins\modmee.asi' $lista
        foreach ($a in Get-ChildItem -LiteralPath (Join-Path $b.dir 'plugins') -File | Where-Object { $_.Name -ne 'modmee.asi' }) { Mod-Copiar $a.FullName $g "plugins\$($a.Name)" $lista }
        Mod-Copiar-Carpeta (Join-Path $b.dir 'plugins\modmee_core') $g 'plugins\modmee_core' $lista
      }
      'protagonist' { Mod-Copiar (Join-Path $b.dir 'protagonist-swap.dll') $g 'mods\protagonist-swap.dll' $lista }
    }
    if (-not $lista.Count) { throw ((T "No encontré el archivo de {0} en su página de GitHub.") -f $m.nombre) }
    if ($m.cargador) { Poner-Cargador $em.id $modId }
    @{ id = $modId; version = $b.version; fecha = (Get-Date -Format 's'); archivos = @($lista) } | ConvertTo-Json | Set-Content (Join-Path $dd "$modId.json") -Encoding UTF8
    Remove-Item -LiteralPath $b.dir -Recurse -Force -ErrorAction SilentlyContinue
    Avisar ((T "{0} {1} instalado en {2}. Abrí el juego para usarlo.") -f $m.nombre, $b.version, $($em.nombre)) $Verde
    $ok = $true
  } catch {
    Avisar ((T "No se pudo instalar {0}: {1}") -f $m.nombre, $_.Exception.Message) $Rosa
    $ok = $false
  }
  Refrescar-Mods
  $ok
}
# Prende un mod instalado: pone su cargador (el otro queda instalado pero apagado) y saca el .apagado de sus archivos.
function Activar-Mod($modId) {
  $em = ModsEm; $m = $ModsCat[$modId]
  $base = if ($m.cargador) { $modId } else { $m.necesita }
  if (Get-Process -Name $em.proceso -ErrorAction SilentlyContinue) { Mensaje ((T "Cerrá el juego antes de cambiar los mods: {0} está abierto.") -f $($em.nombre)); return $false }
  if ($base -and (Cargador-Activo $em.id) -ne $base -and -not (Pregunta-Cargador $em.id $base)) { return $false }
  if (-not (Mods-Despejar $em.id $modId)) { return $false }
  if ($base -and (Cargador-Activo $em.id) -ne $base) { Poner-Cargador $em.id $base }
  if (-not $m.cargador) { Mod-Prender-Archivos $em.id $modId }
  Avisar ((T "{0} activado.") -f $m.nombre) $Verde
  Refrescar-Mods
  $true
}
function Quitar-Mod($modId) {
  $em = ModsEm; $m = $ModsCat[$modId]; $g = Mods-Carpeta $em.id; $dd = Mods-Datos $em.id
  if (Get-Process -Name $em.proceso -ErrorAction SilentlyContinue) { Mensaje ((T "Cerrá el juego antes de quitar mods: {0} está abierto.") -f $($em.nombre)); return }
  # Sin VISE no andan sus plugins: se quitan con él.
  $deps = @($ModsCat.Values | Where-Object { $_.necesita -eq $modId -and (Mod-Instalado $em.id $_.id) })
  if ($deps.Count) {
    $r = [System.Windows.Forms.MessageBox]::Show(((T "Sin {0} no andan {1}: se quitan también.`n`n¿Sigo?") -f $m.nombre, (($deps | ForEach-Object { $_.nombre }) -join ', ')), 'Las Vegas', 'YesNo')
    if ($r -ne 'Yes') { return }
    foreach ($x in $deps) { Quitar-Archivos $em.id $x.id }
  }
  $eraActivo = (Cargador-Activo $em.id) -eq $modId
  Quitar-Archivos $em.id $modId
  if ($m.cargador) {
    $otro = if ($modId -eq 'vise') { 'kerosene' } else { 'vise' }
    if ($eraActivo) {
      # Si el otro cargador está instalado, vuelve; si no, vuelve el xinput1_4.dll que había antes (si había).
      if (Mod-Instalado $em.id $otro) { Poner-Cargador $em.id $otro }
      elseif (Test-Path (Join-Path $dd 'xinput-original.dll')) { Move-Item (Join-Path $dd 'xinput-original.dll') (Join-Path $g 'xinput1_4.dll') -Force }
    }
    Remove-Item (Join-Path $dd "xinput-$modId.dll") -Force -ErrorAction SilentlyContinue
  }
  Avisar ((T "{0} quitado de {1}.") -f $m.nombre, $($em.nombre)) $Verde
  Refrescar-Mods
}
# Borra lo que anotó la instalación (también si está .apagado; el xinput1_4.dll solo si es el de este mod)
# y las carpetas que quedaron vacías.
function Quitar-Archivos($emuId, $modId) {
  $g = Mods-Carpeta $emuId; $r = Mod-Registro $emuId $modId; $dd = Mods-Datos $emuId
  if ($r -and $g) {
    foreach ($x in @($r.archivos)) {
      $a = Join-Path $g $x
      if ($x -eq 'xinput1_4.dll') { if ((Huella $a) -eq (Huella (Join-Path $dd "xinput-$modId.dll"))) { Remove-Item -LiteralPath $a -Force -ErrorAction SilentlyContinue } }
      else { Remove-Item -LiteralPath $a -Force -ErrorAction SilentlyContinue; Remove-Item -LiteralPath "$a.apagado" -Force -ErrorAction SilentlyContinue }
    }
    foreach ($x in @($r.archivos | ForEach-Object { Split-Path $_ } | Where-Object { $_ } | Sort-Object { $_.Length } -Descending -Unique)) {
      $c = Join-Path $g $x
      while ($c.Length -gt $g.Length -and (Test-Path -LiteralPath $c) -and -not (Get-ChildItem -LiteralPath $c -Force)) { Remove-Item -LiteralPath $c -Force; $c = Split-Path $c }
    }
  }
  Remove-Item (Join-Path $dd "$modId.json") -Force -ErrorAction SilentlyContinue
}
function Accion-Mod($modId) {
  $em = ModsEm
  if (-not (Mods-Carpeta $em.id) -or -not (Mod-Disponible $em.id $modId)) { return }
  if (-not (Mod-Instalado $em.id $modId)) { [void](Instalar-Mod $modId) }
  elseif (-not (Mod-Activo $em.id $modId)) { [void](Activar-Mod $modId) }
  else {
    $r = [System.Windows.Forms.MessageBox]::Show(((T "¿Quito {0} de {1}?") -f $ModsCat[$modId].nombre, $($em.nombre)), 'Las Vegas', 'YesNo')
    if ($r -eq 'Yes') { Quitar-Mod $modId }
  }
}

# ---------- copias automáticas de partidas ----------
# Antes de cada partida (al tocar Jugar) se guarda una copia de las partidas del emulador en datos\copias\<emulador>.
# Quedan las últimas 10. Restaurar guarda antes una copia de las actuales, así nada se pierde.
$CopiasDir = Join-Path $Datos 'copias'
$CopiasMax = 10
function Copias-De($emuId) {
  $d = Join-Path $CopiasDir $emuId
  if (-not (Test-Path $d)) { return @() }
  @(Get-ChildItem -LiteralPath $d -Directory | Sort-Object Name -Descending)
}
function Copiar-Partidas($emuId, $sufijo = '') {
  $src = Carpeta-Partidas $emuId
  if (-not (Cuenta-Partidas $src)) { return $null }
  $dst = Join-Path (Join-Path $CopiasDir $emuId) ((Get-Date -Format 'yyyyMMdd-HHmmss') + $sufijo)
  New-Item -ItemType Directory -Force $dst | Out-Null
  Copy-Item -Path (Join-Path $src '*') -Destination $dst -Recurse -Force
  foreach ($v in @(Copias-De $emuId | Select-Object -Skip $CopiasMax)) { Remove-Item -LiteralPath $v.FullName -Recurse -Force -ErrorAction SilentlyContinue }
  $dst
}
function Copia-Auto-Partidas($emuId) { if ($cfg.copias) { try { [void](Copiar-Partidas $emuId) } catch {} } }
function Cambiar-Copias {
  $cfg.copias = -not $cfg.copias; Guardar-Config
  $swCopias.Tag.on = $cfg.copias; $swCopias.Invalidate()
  Avisar $(if ($cfg.copias) { (T 'Copias automáticas prendidas') } else { (T 'Copias automáticas apagadas') })
  Refrescar-Mods
}
function Nombre-Copia($dir) {
  if ($dir.Name -match '^(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})') {
    $t = "$($Matches[3])/$($Matches[2])/$($Matches[1])  $($Matches[4]):$($Matches[5])"
    if ($dir.Name -match 'antes-de-restaurar') { $t += '  ·  ' + (T 'antes de restaurar') }
    return $t
  }
  $dir.Name
}
function Ventana-Restaurar {
  $em = ModsEm; $lista = @(Copias-De $em.id)
  if (-not $lista.Count) { Avisar ((T "Todavía no hay copias de {0}: se hace una cada vez que tocás Jugar.") -f $($em.nombre)) $Naranja; return }
  $d = New-Object System.Windows.Forms.Form
  $d.Text = (T 'Restaurar una copia')
  $d.StartPosition = 'CenterParent'; $d.FormBorderStyle = 'FixedDialog'; $d.MaximizeBox = $false; $d.MinimizeBox = $false; $d.ShowInTaskbar = $false
  $d.AutoScaleMode = 'None'; $d.BackColor = $Fondo; $d.ForeColor = $Texto; $d.Font = F 9.5; $d.ClientSize = Tam 440 360
  try { $d.Icon = $f.Icon } catch {}
  $d.Add_HandleCreated({ $v = 1; [Win.Api]::DwmSetWindowAttribute($this.Handle, 20, [ref]$v, 4) | Out-Null })
  $t = New-Object System.Windows.Forms.Label; $t.Text = ((T "Partidas de {0}") -f $($em.nombre)); $t.Location = Punto 20 18; $t.Size = Tam 400 26; $t.Font = F 13 'titulo'; $t.BackColor = $Fondo; $d.Controls.Add($t)
  $s = New-Object System.Windows.Forms.Label; $s.Text = (T 'Elegí la copia que querés volver a poner. Las partidas de ahora se guardan antes como otra copia.'); $s.Location = Punto 20 48; $s.Size = Tam 400 36; $s.Font = F 9; $s.ForeColor = $Tenue; $s.BackColor = $Fondo; $d.Controls.Add($s)
  $lb = New-Object System.Windows.Forms.ListBox; $lb.Location = Punto 20 90; $lb.Size = Tam 400 200; $lb.BackColor = $Tarjeta; $lb.ForeColor = $Texto; $lb.BorderStyle = 'FixedSingle'; $lb.Font = F 10
  foreach ($c in $lista) { [void]$lb.Items.Add((Nombre-Copia $c) + '   (' + (Cuenta-Partidas $c.FullName) + ' ' + (T 'archivos') + ')') }
  $lb.SelectedIndex = 0; $d.Controls.Add($lb)
  $script:rest = @{ dlg = $d; lb = $lb; lista = $lista; em = $em }
  $ok = New-Object System.Windows.Forms.Button; $ok.Text = (T 'Restaurar'); $ok.Location = Punto 220 306; $ok.Size = Tam 96 34; $ok.FlatStyle = 'Flat'; $ok.BackColor = $Violeta; $ok.ForeColor = $Blanco; $ok.FlatAppearance.BorderSize = 0
  $no = New-Object System.Windows.Forms.Button; $no.Text = (T 'Cancelar'); $no.Location = Punto 324 306; $no.Size = Tam 96 34; $no.FlatStyle = 'Flat'; $no.BackColor = $Hover; $no.ForeColor = $Texto; $no.FlatAppearance.BorderColor = $Borde
  $ok.Add_Click({
    $r = $script:rest; $c = $r.lista[$r.lb.SelectedIndex]; $em = $r.em
    if (Get-Process -Name $em.proceso -ErrorAction SilentlyContinue) { Mensaje ((T "Cerrá el juego antes de restaurar: {0} está abierto.") -f $($em.nombre)); return }
    try {
      [void](Copiar-Partidas $em.id '-antes-de-restaurar')
      $dst = Carpeta-Partidas $em.id
      if (Test-Path $dst) { Remove-Item -Path (Join-Path $dst '*') -Recurse -Force }
      New-Item -ItemType Directory -Force $dst | Out-Null
      Copy-Item -Path (Join-Path $c.FullName '*') -Destination $dst -Recurse -Force
      Avisar ((T "Partidas de {0} restauradas a la copia del {1}.") -f $($em.nombre), (Nombre-Copia $c)) $Verde
    } catch { Avisar ((T "No se pudo restaurar: {0}") -f $_.Exception.Message) $Rosa }
    $r.dlg.Close(); Refrescar-Mods
  })
  $no.Add_Click({ $script:rest.dlg.Close() })
  $d.Controls.Add($ok); $d.Controls.Add($no)
  [void]$d.ShowDialog($f)
}

# ---------- la vista ----------
# Cuántos mods tiene instalados cada emulador (para el selector de arriba y la etiqueta de su tarjeta en Inicio).
$script:cuentaMods = @{}; $script:modsHay = @{}
function Contar-Mods {
  foreach ($id in $ModsEmus) {
    $n = 0; $script:modsHay[$id] = [bool](Mods-Carpeta $id)
    if ($script:modsHay[$id]) { foreach ($m in $ModsCat.Values) { if ((Mod-Disponible $id $m.id) -and (Mod-Instalado $id $m.id)) { $n++ } } }
    $script:cuentaMods[$id] = $n
  }
  foreach ($c in $tarjetasEmu.Values) { $c.Invalidate() }
  $selMods.Invalidate()
}
# Selector de emulador: una cápsula con un segmento por emulador y cuántos mods tiene.
$selMods = New-Object System.Windows.Forms.Panel
$selMods.Location = Punto $X0 96; $selMods.Size = Tam $ANCHO 44; $selMods.BackColor = $Nada; $selMods.Cursor = 'Hand'; DobleBuffer $selMods
$selMods.Tag = @{ hover = -1 }
Pintura $selMods {
  param($s, $e); $g = $e.Graphics; Suavizar $g
  Vidrio $g (Rect 0.5 0.5 ($s.Width - 1) ($s.Height - 1)) 22
  $w = ($s.Width - 8) / $ModsEmus.Count
  $fn = F 10 'fuerte'; $fc = F 8 'fuerte'
  for ($k = 0; $k -lt $ModsEmus.Count; $k++) {
    $id = $ModsEmus[$k]; $x = 4 + $k * $w; $act = $script:modsEmu -eq $id; $hay = [bool]$script:modsHay[$id]
    $rr = Rect $x 4 $w ($s.Height - 8)
    # el elegido: cápsula de vidrio violeta; con el mouse encima, vidrio transparente
    if ($act) { $g.FillPath((New-Object System.Drawing.Drawing2D.LinearGradientBrush((Rect $rr.X ($rr.Y - 1) $rr.Width ($rr.Height + 2)), (C 150 92 255), (C 112 64 214), 90.0)), (RutaRedonda $rr ($rr.Height / 2))); [Lv.Cristal]::Capa($g, $rr, [float]($rr.Height / 2), $Nada, 1.0, 1.0) }
    elseif ($s.Tag.hover -eq $k) { [Lv.Cristal]::Capa($g, $rr, [float]($rr.Height / 2), (C 255 255 255 18), 0.6, 0.6) }
    $nom = (Emu $id).nombre; $n = [int]$script:cuentaMods[$id]
    $extra = if ($n) { [string]$n } elseif (-not $hay) { (T 'sin instalar') } else { '' }
    $wn = [System.Windows.Forms.TextRenderer]::MeasureText($nom, $fn).Width
    $we = if ($extra) { [System.Windows.Forms.TextRenderer]::MeasureText($extra, $fc).Width + $(if ($n) { 8 } else { 0 }) } else { 0 }
    $x0 = [int]($x + ($w - $wn - $(if ($extra) { $we + 6 } else { 0 })) / 2); $ym = [int]($s.Height / 2)
    $cn = if ($act) { $Blanco } elseif ($hay) { $Texto } else { $Tenue }
    Texto-Liso ($g) ($nom) ($fn) ((New-Object System.Drawing.Rectangle($x0, 0, ($wn + 2), $s.Height))) ($cn) ([System.Windows.Forms.TextFormatFlags]'Left, VerticalCenter, NoPadding, SingleLine')
    if ($n) {
      # la cantidad de mods en una pastilla
      $pr = Rect ($x0 + $wn + 6) ($ym - 9) ([Math]::Max(18, $we)) 18
      $g.FillPath((Pinc $(if ($act) { C 255 255 255 60 } else { C 150 92 255 80 })), (RutaRedonda $pr 9))
      Texto-Liso ($g) ($extra) ($fc) ((New-Object System.Drawing.Rectangle([int]$pr.X, [int]$pr.Y, [int]$pr.Width, 18))) ($Blanco) ([System.Windows.Forms.TextFormatFlags]'HorizontalCenter, VerticalCenter, NoPadding, SingleLine')
    } elseif ($extra) {
      Texto-Liso ($g) ($extra) ($fc) ((New-Object System.Drawing.Rectangle(($x0 + $wn + 6), 0, ($we + 2), $s.Height))) ($(if ($act) { C 235 225 255 } else { $Tenue })) ([System.Windows.Forms.TextFormatFlags]'Left, VerticalCenter, NoPadding, SingleLine')
    }
  }
}
$selMods.Add_MouseMove({ $k = [Math]::Min($ModsEmus.Count - 1, [Math]::Max(0, [int][Math]::Floor(($_.X - 4) / (($this.Width - 8) / $ModsEmus.Count))))
  if ($this.Tag.hover -ne $k) { $this.Tag.hover = $k; $this.Invalidate() } })
$selMods.Add_MouseLeave({ $this.Tag.hover = -1; $this.Invalidate() })
$selMods.Add_MouseClick({ $k = [Math]::Min($ModsEmus.Count - 1, [Math]::Max(0, [int][Math]::Floor(($_.X - 4) / (($this.Width - 8) / $ModsEmus.Count))))
  if ($script:modsEmu -ne $ModsEmus[$k]) { $script:modsEmu = $ModsEmus[$k]; $panelMods.AutoScrollPosition = Punto 0 0; Refrescar-Mods } })
Agregar $selMods 'mods' | Out-Null
$tip.SetToolTip($selMods, (T 'Cada emulador tiene sus propios mods. Elegir uno acá no cambia con cuál jugás.'))

$lblModsInfo = Etiqueta '' $X0 148 $ANCHO 20 (F 9) $Tenue 'mods' $Fondo
# Las tarjetas van en un panel con barra para bajar (los mods de un emulador pueden ser muchos).
$panelMods = New-Object System.Windows.Forms.Panel
$panelMods.Location = Punto $X0 176; $panelMods.Size = Tam $ANCHO ($AltoV - 176 - 12 - $DY); $panelMods.AutoScroll = $true; $panelMods.BackColor = $Fondo
# Fondo: el mismo resplandor de la ventana (fijo aunque se baje), para que las tarjetas de vidrio se vean igual.
$panelMods.Tag = @{ fondoVirtual = $true }
# El fondo se mueve con el contenido (igual que en las fotos de las tarjetas): al bajar, Windows corre lo ya dibujado
# y solo se pinta la franja nueva.
$panelMods.Add_Paint({ param($s, $e); $e.Graphics.DrawImage($FondoBmp, (-$s.Left), (-$s.Top + $s.AutoScrollPosition.Y), $AnchoV, $AltoV) })
$panelMods.Add_HandleCreated({ [Win.Api]::SetWindowTheme($this.Handle, 'DarkMode_Explorer', $null) | Out-Null })
Agregar $panelMods 'mods' | Out-Null
$AnchoTM = $ANCHO - 18   # lugar para la barra
function Tarjeta-Mods($alto) {
  $p = New-Object System.Windows.Forms.Panel
  $p.Size = Tam $AnchoTM $alto; $p.BackColor = $Fondo; DobleBuffer $p
  # su foto ya trae debajo el fondo de la ventana (ver Pintura)
  Pintura $p { param($s, $e); $g = $e.Graphics; Suavizar $g
    Vidrio $g (Rect 0.5 0.5 ($s.Width - 1) ($s.Height - 1)) $RadioPanel }
  $panelMods.Controls.Add($p); $p
}
$xdM = $AnchoTM - 24
$tarjetasMods = [ordered]@{}
foreach ($m in $ModsCat.Values) {
  $c = @{}
  $c.panel = Tarjeta-Mods 92
  $c.nombre = Etiqueta $m.nombre 24 14 300 24 (F 11.5 'fuerte') $Texto $null $Tarjeta $c.panel
  $c.nombre.AutoSize = $true
  $c.chip = Etiqueta '' 24 19 200 16 (F 7.5 'fuerte') $Lila $null $Tarjeta $c.panel
  $c.chip.AutoSize = $true
  $c.desc = Etiqueta $m.desc 24 42 ($xdM - 250) 18 (F 9) $Suave $null $Tarjeta $c.panel
  $c.estado = Etiqueta '' 24 64 ($xdM - 250) 18 (F 9 'fuerte') $Tenue $null $Tarjeta $c.panel
  $c.boton = Boton (T 'Instalar') ($xdM - 130) 27 130 38 $Violeta ([scriptblock]::Create("if (-not `$this.Tag.apagado) { Accion-Mod '$($m.id)' }")) $null 'lleno' $Tarjeta $null $c.panel
  # la página del mod: botón redondo con el ícono de enlace
  $c.web = Boton (Icono 0xE71B '🔗') ($xdM - 130 - 12 - 38) 27 38 38 $Texto ([scriptblock]::Create("Start-Process 'https://github.com/$($m.repo)'")) $null 'fantasma' $Tarjeta (F 12 'icono') $c.panel
  $tip.SetToolTip($c.web, "github.com/$($m.repo)")
  $tarjetasMods[$m.id] = $c
}
# Copias automáticas
$copiasP = Tarjeta-Mods 140
Etiqueta (T 'Copias automáticas de partidas') 24 16 420 24 (F 11.5 'fuerte') $Texto $null $Tarjeta $copiasP | Out-Null
$lblCopiasDesc = Etiqueta '' 24 44 600 18 (F 9) $Suave $null $Tarjeta $copiasP
$lblCopias = Etiqueta '' 24 66 600 18 (F 9 'fuerte') $Tenue $null $Tarjeta $copiasP
$swCopias = Interruptor ($xdM - 46) 18 $cfg.copias { Cambiar-Copias } $null $copiasP
Boton (T 'Restaurar una copia…') 24 92 190 34 $Texto { Ventana-Restaurar } $null 'fantasma' $Tarjeta $null $copiasP | Out-Null
Boton (T 'Abrir carpeta de copias') 224 92 190 34 $Texto { Abrir-Carpeta (Join-Path $CopiasDir (ModsEm).id) } $null 'fantasma' $Tarjeta $null $copiasP | Out-Null
$tarjetas.mods = @()

function Refrescar-Mods {
  $em = ModsEm; $g = Mods-Carpeta $em.id
  $lblModsInfo.Text = if (-not $g) { ((T "Instalá {0} primero (pestaña Instalar) y después volvé acá.") -f $($em.nombre)) }
    else { ((T "Para {0} · cada mod se baja de su página oficial en GitHub · cerrá el juego antes de instalar o quitar.") -f $($em.nombre)) }
  $lblModsInfo.ForeColor = if ($g) { $Tenue } else { $Naranja }
  Contar-Mods
  # Primero los mods de este emulador, después las copias y al final (apagados) los que no tiene.
  $panelMods.SuspendLayout()
  $oy = $panelMods.AutoScrollPosition.Y; $y = 0
  $si = @($ModsCat.Keys | Where-Object { Mod-Disponible $em.id $_ }); $no = @($ModsCat.Keys | Where-Object { -not (Mod-Disponible $em.id $_) })
  foreach ($id in $si) { $tarjetasMods[$id].panel.Location = Punto 0 ($y + $oy); $y += 102 }
  $copiasP.Location = Punto 0 ($y + $oy); $y += 150
  foreach ($id in $no) { $tarjetasMods[$id].panel.Location = Punto 0 ($y + $oy); $y += 102 }
  $panelMods.ResumeLayout()
  foreach ($id in $tarjetasMods.Keys) {
    $c = $tarjetasMods[$id]; $m = $ModsCat[$id]
    if (-not (Mod-Disponible $em.id $id)) {
      $c.nombre.ForeColor = $Tenue; $c.desc.ForeColor = $Tenue; $c.chip.ForeColor = $Tenue
      $c.chip.Text = if (@($m.emus).Count -eq 1) { ((T 'SOLO PARA {0}') -f (Emu $m.emus[0]).nombre.ToUpper()) } else { ((T 'NO DISPONIBLE PARA {0}') -f $em.nombre.ToUpper()) }
      $c.chip.Left = $c.nombre.Right + 10
      $c.estado.Text = (T '○  No disponible para este emulador'); $c.estado.ForeColor = $Tenue; Poner $c.boton (T 'Instalar') $Violeta $true 'lleno'
      continue
    }
    $c.nombre.ForeColor = $Texto; $c.desc.ForeColor = $Suave; $c.chip.ForeColor = $Lila
    $c.chip.Text = Mod-Chips $em.id $m
    $c.chip.Left = $c.nombre.Right + 10
    if (-not $g) { $c.estado.Text = ((T "○  Instalá {0} primero") -f $em.nombre); $c.estado.ForeColor = $Tenue; Poner $c.boton (T 'Instalar') $Violeta $true 'lleno'; continue }
    $r = Mod-Registro $em.id $id
    if (-not (Mod-Instalado $em.id $id)) {
      $c.estado.Text = (T '○  Sin instalar'); $c.estado.ForeColor = $Tenue
      Poner $c.boton (T 'Instalar') $Violeta $false 'lleno'
    } elseif (-not (Mod-Activo $em.id $id)) {
      if (Mod-Apagado $em.id $id) { $c.estado.Text = ((T "●  Instalado {0} · apagado") -f $r.version) }
      else {
        $base = if ($m.cargador) { $id } else { $m.necesita }
        $otro = if ($base -eq 'vise') { 'Kerosene' } else { 'VISE' }
        $c.estado.Text = ((T "●  Instalado {0} · apagado: está activo {1}") -f $r.version, $otro)
      }
      $c.estado.ForeColor = $Naranja
      Poner $c.boton (T 'Activar') $Violeta $false 'lleno'
    } else {
      $c.estado.Text = ((T "●  Instalado · {0}") -f $r.version); $c.estado.ForeColor = $Verde
      Poner $c.boton (T 'Quitar') $Texto $false 'fantasma'
    }
  }
  $lblCopiasDesc.Text = ((T "Antes de cada partida guarda una copia de tus partidas de {0}. Quedan las últimas {1}.") -f $($em.nombre), $CopiasMax)
  $cs = @(Copias-De $em.id)
  $lblCopias.Text = if (-not $cfg.copias) { (T '○  Apagadas') } elseif ($cs.Count) { ((T "●  Última copia: {0}  ·  {1} guardadas") -f (Nombre-Copia $cs[0]), $cs.Count) } else { (T '●  Prendidas · la primera copia se hace al tocar Jugar') }
  $lblCopias.ForeColor = if ($cfg.copias) { $Verde } else { $Tenue }
}
Contar-Mods
