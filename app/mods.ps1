# ============================================================================================================
#  Las Vegas · lanzador de 1lence (cuenta de GitHub: 1ilence)
#  Copyright (c) 2026 1lence. Todos los derechos reservados. Ver LICENCIA.txt.
# ============================================================================================================
#
# Vista "Mods": instala y quita mods en el emulador elegido, y las copias automáticas de partidas.
# Se carga desde LasVegas.ps1 (usa sus controles, colores y funciones).
#
# Cada mod se baja de la última versión de su repo en GitHub y, si el autor publica SHA256SUMS, se verifica.
# Va todo en la carpeta del .exe del emulador (la misma que usan sus instaladores oficiales):
#   VISE      xinput1_4.dll, vise_core.dll, vise.ini, profiles\, plugins\ (su menú, mouse y teclado, Luau, VFS).
#   Plugins   NoCompileBar y ViceMon: un .asi en plugins\ (necesitan VISE).
#   Kerosene  xinput1_4.dll (su cargador, que arranca ViceHook) y mods\ (ViceHook.dll, Kerosene.asi, Kerosene\).
# VISE y Kerosene usan el mismo archivo para arrancar (xinput1_4.dll): va uno u otro. El launcher guarda una copia
# del cargador de cada uno en datos\mods\<emulador>\, así se puede pasar de uno al otro sin volver a bajar nada.
# Lo que se instala queda anotado (datos\mods\<emulador>\<mod>.json) y al quitarlo se borra solo eso.
# Si ya había un xinput1_4.dll que no es de ningún mod, se guarda y vuelve cuando no queda ningún cargador.

$ModsDir = Join-Path $Datos 'mods'
$ModsEmus = @('larpcity', 'larpamd', 'vodka')
$ModsCat = [ordered]@{
  vise = @{ id = 'vise'; nombre = 'VISE'; repo = 'letilav0/VISE'; asset = '^VISE-Runner-Bundle-.*-windows-x64\.zip$'; sumas = '^SHA256SUMS\.txt$'; cargador = $true
    chip = (T 'LA BASE'); desc = (T 'Carga los otros mods (plugins y scripts) y trae su propio menú de trucos: tecla F4.') }
  nocompilebar = @{ id = 'nocompilebar'; nombre = 'NoCompileBar'; repo = 'zro-zro-zro-zro/NoCompileBar'; asset = '^NoCompileBar-.*\.zip$'; sumas = $null; necesita = 'vise'
    chip = (T 'NECESITA VISE'); desc = (T 'Saca la barra de "Compilando pipelines" de arriba de la pantalla (las sigue armando igual).') }
  vicemon = @{ id = 'vicemon'; nombre = 'ViceMon'; repo = 'PEVsufferer/ViceMon'; asset = '^ViceMon-.*-win64\.zip$'; sumas = '^SHA256SUMS\.txt$'; necesita = 'vise'
    chip = (T 'NECESITA VISE'); desc = (T 'Muestra los FPS, el tiempo de cada cuadro y la memoria de video, arriba a la izquierda.') }
  kerosene = @{ id = 'kerosene'; nombre = 'Kerosene'; repo = 'ACDevkit/Kerosene'; asset = '^Kerosene-.*-larp\.zip$'; sumas = 'SHA256SUMS\.txt$'; cargador = $true
    chip = (T 'NO VA CON VISE'); desc = (T 'Menú de trucos completo (F4): modo dios, autos, ropa, clima, teletransporte y más.') }
}

# ---------- dónde y qué hay ----------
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
function Mod-Instalado($emuId, $modId) {
  $r = Mod-Registro $emuId $modId; $g = Mods-Carpeta $emuId
  if (-not $r -or -not $g) { return $false }
  # Si el emulador se reinstaló y se llevó los archivos, ya no cuenta como instalado.
  foreach ($x in @($r.archivos)) { if ($x -ne 'xinput1_4.dll') { return (Test-Path -LiteralPath (Join-Path $g $x)) } }
  $true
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
  $base = if ($m.cargador) { $modId } else { $m.necesita }
  (Cargador-Activo $emuId) -eq $base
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
  if ($m.sumas) {
    $sa = @($j.assets | Where-Object { $_.name -match $m.sumas }) | Select-Object -First 1
    if ($sa) {
      $wc3 = Mods-Web; $t3 = $wc3.DownloadStringTaskAsync($sa.browser_download_url)
      Mods-Esperar $t3 (T 'Verificando el archivo…')
      $linea = @($t3.Result -split "`n" | Where-Object { $_ -match [regex]::Escape($as.name) }) | Select-Object -First 1
      if ($linea -match '^\s*([0-9a-fA-F]{64})') {
        if ((Huella $zip) -ne $Matches[1].ToUpper()) { Remove-Item $zip -Force -ErrorAction SilentlyContinue; throw ((T "El archivo de {0} no coincide con el que publicó su autor: no lo instalo.") -f $m.nombre) }
      }
    }
  }
  $dir = Join-Path $baj ($m.id + '-' + (Get-Date -Format 'yyyyMMddHHmmss'))
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  [IO.Compression.ZipFile]::ExtractToDirectory($zip, $dir)
  Remove-Item $zip -Force -ErrorAction SilentlyContinue
  @{ dir = $dir; version = [string]$j.tag_name }
}

# ---------- instalar y quitar ----------
# Copia un archivo del mod a la carpeta del emulador y lo anota. $siNoHay: no pisa uno que ya esté (vise.ini, SDL3.dll).
function Mod-Copiar($desde, $g, $rel, $lista, [switch]$siNoHay) {
  $dst = Join-Path $g $rel
  if ($siNoHay -and (Test-Path -LiteralPath $dst)) { return }
  New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
  Copy-Item -LiteralPath $desde $dst -Force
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
function Instalar-Mod($modId, [switch]$SinPreguntar) {
  $em = Sel; $m = $ModsCat[$modId]; $g = Mods-Carpeta $em.id
  if (-not $g) { return $false }
  if (Get-Process -Name $em.proceso -ErrorAction SilentlyContinue) { Mensaje ((T "Cerrá el juego antes de instalar mods: {0} está abierto.") -f $($em.nombre)); return $false }
  # Plugins: primero VISE (y que sea el cargador puesto).
  if ($m.necesita) {
    if (-not (Mod-Instalado $em.id $m.necesita)) { if (-not (Instalar-Mod $m.necesita)) { return $false } }
    elseif ((Cargador-Activo $em.id) -ne $m.necesita) { if (-not (Activar-Mod $m.necesita)) { return $false } }
  }
  if ($m.cargador) {
    $otro = if ($modId -eq 'vise') { 'kerosene' } else { 'vise' }
    if ((Cargador-Activo $em.id) -eq $otro -and -not $SinPreguntar) {
      $r = [System.Windows.Forms.MessageBox]::Show(((T "{0} y {1} no pueden ir juntos: los dos arrancan con el mismo archivo.`n`n¿Desactivo {1}? Queda instalado y lo podés volver a activar cuando quieras.") -f $m.nombre, $ModsCat[$otro].nombre), 'Las Vegas', 'YesNo')
      if ($r -ne 'Yes') { return $false }
    }
  }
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
        Mod-Copiar (Join-Path $r 'vise.ini') $g 'vise.ini' $lista -siNoHay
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
    }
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
# Vuelve a poner el cargador de un mod instalado (el otro queda instalado pero apagado).
function Activar-Mod($modId) {
  $em = Sel; $m = $ModsCat[$modId]
  $base = if ($m.cargador) { $modId } else { $m.necesita }
  if (Get-Process -Name $em.proceso -ErrorAction SilentlyContinue) { Mensaje ((T "Cerrá el juego antes de cambiar los mods: {0} está abierto.") -f $($em.nombre)); return $false }
  $otro = if ($base -eq 'vise') { 'kerosene' } else { 'vise' }
  if ((Cargador-Activo $em.id) -eq $otro) {
    $r = [System.Windows.Forms.MessageBox]::Show(((T "{0} y {1} no pueden ir juntos: los dos arrancan con el mismo archivo.`n`n¿Desactivo {1}? Queda instalado y lo podés volver a activar cuando quieras.") -f $ModsCat[$base].nombre, $ModsCat[$otro].nombre), 'Las Vegas', 'YesNo')
    if ($r -ne 'Yes') { return $false }
  }
  Poner-Cargador $em.id $base
  Avisar ((T "{0} activado.") -f $ModsCat[$base].nombre) $Verde
  Refrescar-Mods
  $true
}
function Quitar-Mod($modId) {
  $em = Sel; $m = $ModsCat[$modId]; $g = Mods-Carpeta $em.id; $dd = Mods-Datos $em.id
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
# Borra lo que anotó la instalación (el xinput1_4.dll solo si es el de este mod) y las carpetas que quedaron vacías.
function Quitar-Archivos($emuId, $modId) {
  $g = Mods-Carpeta $emuId; $r = Mod-Registro $emuId $modId; $dd = Mods-Datos $emuId
  if ($r -and $g) {
    foreach ($x in @($r.archivos)) {
      $a = Join-Path $g $x
      if ($x -eq 'xinput1_4.dll') { if ((Huella $a) -eq (Huella (Join-Path $dd "xinput-$modId.dll"))) { Remove-Item -LiteralPath $a -Force -ErrorAction SilentlyContinue } }
      else { Remove-Item -LiteralPath $a -Force -ErrorAction SilentlyContinue }
    }
    foreach ($x in @($r.archivos | ForEach-Object { Split-Path $_ } | Where-Object { $_ } | Sort-Object { $_.Length } -Descending -Unique)) {
      $c = Join-Path $g $x
      while ($c.Length -gt $g.Length -and (Test-Path -LiteralPath $c) -and -not (Get-ChildItem -LiteralPath $c -Force)) { Remove-Item -LiteralPath $c -Force; $c = Split-Path $c }
    }
  }
  Remove-Item (Join-Path $dd "$modId.json") -Force -ErrorAction SilentlyContinue
}
function Accion-Mod($modId) {
  $em = Sel
  if (-not (Mods-Carpeta $em.id)) { return }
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
  $em = Sel; $lista = @(Copias-De $em.id)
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
$lblModsInfo = Etiqueta '' $X0 98 $ANCHO 20 (F 9) $Tenue 'mods' $Fondo
$tarjetasMods = [ordered]@{}
$yM = 128
foreach ($m in $ModsCat.Values) {
  $c = @{}
  $c.nombre = Etiqueta $m.nombre ($X0 + 24) ($yM + 14) 300 24 (F 11.5 'fuerte') $Texto 'mods'
  $c.nombre.AutoSize = $true
  $c.chip = Etiqueta $m.chip ($X0 + 24) ($yM + 19) 200 16 (F 7.5 'fuerte') $Lila 'mods'
  $c.desc = Etiqueta $m.desc ($X0 + 24) ($yM + 42) 520 18 (F 9) $Suave 'mods'
  $c.estado = Etiqueta '' ($X0 + 24) ($yM + 64) 520 18 (F 9 'fuerte') $Tenue 'mods'
  $c.boton = Boton (T 'Instalar') ($xd - 130) ($yM + 27) 130 38 $Violeta ([scriptblock]::Create("if (-not `$this.Tag.apagado) { Accion-Mod '$($m.id)' }")) 'mods'
  $c.web = Boton (T 'Página') ($xd - 230) ($yM + 27) 90 38 $Texto ([scriptblock]::Create("Start-Process 'https://github.com/$($m.repo)'")) 'mods' 'fantasma'
  $tip.SetToolTip($c.web, "github.com/$($m.repo)")
  $tarjetasMods[$m.id] = $c
  $yM += 102
}
# Copias automáticas
$yC = $yM
Etiqueta (T 'Copias automáticas de partidas') ($X0 + 24) ($yC + 16) 420 24 (F 11.5 'fuerte') $Texto 'mods' | Out-Null
$lblCopiasDesc = Etiqueta '' ($X0 + 24) ($yC + 44) 600 18 (F 9) $Suave 'mods'
$lblCopias = Etiqueta '' ($X0 + 24) ($yC + 66) 600 18 (F 9 'fuerte') $Tenue 'mods'
$swCopias = Interruptor ($xd - 46) ($yC + 18) $cfg.copias { Cambiar-Copias } 'mods'
Boton (T 'Restaurar una copia…') ($X0 + 24) ($yC + 92) 190 34 $Texto { Ventana-Restaurar } 'mods' 'fantasma' | Out-Null
Boton (T 'Abrir carpeta de copias') ($X0 + 224) ($yC + 92) 190 34 $Texto { Abrir-Carpeta (Join-Path $CopiasDir (Sel).id) } 'mods' 'fantasma' | Out-Null
$tarjetas.mods = @()
foreach ($k in 0..($ModsCat.Count - 1)) { $tarjetas.mods += (Rect $X0 (128 + $k * 102) $ANCHO 92) }
$tarjetas.mods += (Rect $X0 $yC $ANCHO 140)

function Refrescar-Mods {
  $em = Sel; $g = Mods-Carpeta $em.id
  $lblModsInfo.Text = if ($ModsEmus -notcontains $em.id) { ((T "Los mods están para LarpCity, larp-amd y VODKA: {0} todavía no tiene. Elegí otro emulador en Inicio.") -f $($em.nombre)) }
    elseif (-not $g) { ((T "Instalá {0} primero (pestaña Instalar) y después volvé acá.") -f $($em.nombre)) }
    else { ((T "Para {0} · cada mod se baja de su página oficial en GitHub · cerrá el juego antes de instalar o quitar.") -f $($em.nombre)) }
  $lblModsInfo.ForeColor = if ($g) { $Tenue } else { $Naranja }
  $activo = if ($g) { Cargador-Activo $em.id } else { $null }
  foreach ($id in $tarjetasMods.Keys) {
    $c = $tarjetasMods[$id]; $m = $ModsCat[$id]
    $c.chip.Left = $c.nombre.Right + 10
    if (-not $g) { $c.estado.Text = (T '○  No disponible para este emulador'); $c.estado.ForeColor = $Tenue; Poner $c.boton (T 'Instalar') $Violeta $true 'lleno'; continue }
    $r = Mod-Registro $em.id $id
    if (-not (Mod-Instalado $em.id $id)) {
      $c.estado.Text = (T '○  Sin instalar'); $c.estado.ForeColor = $Tenue
      Poner $c.boton (T 'Instalar') $Violeta $false 'lleno'
    } elseif (-not (Mod-Activo $em.id $id)) {
      $base = if ($m.cargador) { $id } else { $m.necesita }
      $otro = if ($base -eq 'vise') { 'Kerosene' } else { 'VISE' }
      $c.estado.Text = ((T "●  Instalado {0} · apagado: está activo {1}") -f $r.version, $otro); $c.estado.ForeColor = $Naranja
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
