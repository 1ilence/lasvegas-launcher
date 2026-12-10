# Compilación de LarpCity desde el código (git.larpcity.xyz/larpcity/larp), igual que el launcher clásico de Xbox PC.
# Desde el 09/12 LarpCity dejó de publicar paquetes: se compila del código. Desde el 10/12 su casa es el repo
# propio del proyecto (Gitea en git.larpcity.xyz), no GitHub. Instala git, Rust y Build Tools de C++ si faltan
# (winget), clona el repo, hace checkout de la última versión estable (tag vX.Y.Z) y corre
# "cargo build --release --locked -p larp". Lo usan instalar.ps1 y LasVegas.ps1 (estado y arranque).

$UrlLarp  = 'https://git.larpcity.xyz/larpcity/larp'
$ApiLarp  = 'https://git.larpcity.xyz/api/v1/repos/larpcity/larp'   # API de Gitea (tags, etc.)
$AgilityLarp = '1.620.2'

# Avisa el progreso si estamos dentro de la ventana de instalación (la función Prog la define instalar.ps1).
function Avance($txt) {
  Write-Host "  • $txt"
  if (Get-Command Prog -ErrorAction SilentlyContinue) { Prog -2 $txt }
}
# Lo mismo con porcentaje real (0-100) para la barra.
function Avance-Pct($pct, $txt) {
  $p = [int][Math]::Min(99, [Math]::Max(0, $pct))
  if (Get-Command Prog -ErrorAction SilentlyContinue) { Prog $p $txt }
}
# Corre un programa leyendo al vuelo su salida de errores, donde git y cargo informan el avance (renglones que se
# pisan con \r). Llama a $alLeer con cada renglón. Devuelve el código de salida.
function Correr-Leyendo($exe, [string[]]$argumentos, $wd, [scriptblock]$alLeer, $vars = @{}) {
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $exe
  $psi.Arguments = ($argumentos | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' '
  $psi.WorkingDirectory = $wd; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
  $psi.RedirectStandardError = $true; $psi.StandardErrorEncoding = New-Object System.Text.UTF8Encoding $false
  foreach ($k in $vars.Keys) { $psi.EnvironmentVariables[$k] = [string]$vars[$k] }
  $p = [System.Diagnostics.Process]::Start($psi)
  $sr = $p.StandardError; $sb = New-Object System.Text.StringBuilder
  while (($ch = $sr.Read()) -ne -1) {
    if ($ch -eq 13 -or $ch -eq 10) { if ($sb.Length) { & $alLeer $sb.ToString(); [void]$sb.Clear() } }
    else { [void]$sb.Append([char]$ch) }
  }
  if ($sb.Length) { & $alLeer $sb.ToString() }
  $p.WaitForExit(); $p.ExitCode
}

# ---------- detección del toolchain ----------
function Refrescar-Path {
  $env:PATH = [Environment]::GetEnvironmentVariable('PATH', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('PATH', 'User') + ";$env:USERPROFILE\.cargo\bin"
}
function Git-Exe {
  $c = Get-Command git -ErrorAction SilentlyContinue
  if ($c) { return $c.Source }
  foreach ($p in "$env:ProgramFiles\Git\cmd\git.exe", "${env:ProgramFiles(x86)}\Git\cmd\git.exe") { if (Test-Path $p) { return $p } }
  $null
}
function Cargo-Exe { "$env:USERPROFILE\.cargo\bin\cargo.exe" }
# MSVC con enlazador y librerías estáticas, en Visual Studio / Build Tools.
function Buscar-Msvc {
  $raices = @()
  $vsw = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
  if (Test-Path $vsw) { $raices += & $vsw -all -products * -property installationPath 2>$null }
  # Como el clásico: también las Build Tools de la carpeta del launcher, y las que se anoten en datos\buildtools.txt
  # (una ruta por línea; sirve para usar las Build Tools de otro launcher sin reinstalarlas).
  $raices += (Join-Path (Split-Path $PSScriptRoot -Parent) 'BuildTools')
  $extra = Join-Path (Split-Path $PSScriptRoot -Parent) 'datos\buildtools.txt'
  if (Test-Path $extra) { $raices += @(Get-Content $extra | Where-Object { $_.Trim() } | ForEach-Object { $_.Trim() }) }
  foreach ($r in $raices) {
    $d = Join-Path $r 'VC\Tools\MSVC'
    if (-not (Test-Path $d)) { continue }
    foreach ($v in (Get-ChildItem $d -Directory | Sort-Object Name -Descending)) {
      if ((Test-Path "$($v.FullName)\bin\Hostx64\x64\link.exe") -and (Test-Path "$($v.FullName)\lib\x64\libcmt.lib")) { return $v.FullName }
    }
  }
  $null
}
# Windows SDK con librerías x64 y DXC (el compilador de shaders que usa el build.rs de larp).
function Buscar-Sdk {
  $k = "${env:ProgramFiles(x86)}\Windows Kits\10"
  if (-not (Test-Path "$k\Lib")) { return $null }
  $vers = Get-ChildItem "$k\Lib" -Directory | Where-Object Name -match '^10\.' | Sort-Object { [version]$_.Name } -Descending
  foreach ($v in $vers) {
    $n = $v.Name
    if ((Test-Path "$k\Lib\$n\um\x64\kernel32.lib") -and (Test-Path "$k\Lib\$n\ucrt\x64\libucrt.lib") -and (Test-Path "$k\bin\$n\x64\dxcompiler.dll")) {
      return @{ raiz = $k; ver = $n }
    }
  }
  $null
}
function Tiene-Git        { [bool](Git-Exe) }
function Tiene-Rust       { Test-Path (Cargo-Exe) }
function Tiene-Compilador { [bool](Buscar-Msvc) -and [bool](Buscar-Sdk) }
function Tiene-Toolchain  { (Tiene-Git) -and (Tiene-Rust) -and (Tiene-Compilador) }

# Prepara las variables de entorno para que cargo encuentre el enlazador, las librerías y el SDK.
function Preparar-Compilador {
  Refrescar-Path
  $m = Buscar-Msvc; $s = Buscar-Sdk
  if (-not $m -or -not $s) { return $false }
  $k = $s.raiz; $v = $s.ver
  $env:LIB     = "$m\lib\x64;$k\Lib\$v\ucrt\x64;$k\Lib\$v\um\x64"
  $env:INCLUDE = "$m\include;$k\Include\$v\ucrt;$k\Include\$v\um;$k\Include\$v\shared"
  $env:PATH    = "$m\bin\Hostx64\x64;$k\bin\$v\x64;" + $env:PATH
  $env:RUSTFLAGS = '-C target-feature=+crt-static'
  $env:CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_LINKER = "$m\bin\Hostx64\x64\link.exe"
  $true
}

# ---------- instalación del toolchain (winget) ----------
function Winget-Instalar($id, [string[]]$extra = @()) {
  if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    throw (T 'No encuentro winget. Instalá "Instalador de aplicación" desde la Microsoft Store y volvé a probar.')
  }
  winget install --id $id -e --accept-source-agreements --accept-package-agreements @extra
  Refrescar-Path
}
# Instala git, Rust y Build Tools de C++ si faltan. Devuelve $true si quedaron los tres.
function Asegurar-Toolchain {
  if (-not (Tiene-Git)) { Avance (T 'Instalando Git…'); Winget-Instalar 'Git.Git' }
  if (-not (Tiene-Rust)) {
    Avance (T 'Instalando Rust…'); Winget-Instalar 'Rustlang.Rustup'
    $ru = "$env:USERPROFILE\.cargo\bin\rustup.exe"
    if (Test-Path $ru) { & $ru default stable-x86_64-pc-windows-msvc }
  }
  if (-not (Tiene-Compilador)) {
    Avance (T 'Instalando Build Tools de C++ (puede tardar y pedir permiso de Windows)…')
    Winget-Instalar 'Microsoft.VisualStudio.2022.BuildTools' @('--override', '--passive --wait --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended')
  }
  Refrescar-Path
  (Tiene-Git) -and (Tiene-Rust) -and (Tiene-Compilador)
}

# LarpCity se sigue por los commits de su rama principal (main), como el launcher clásico antes del 09/12:
# cada commit nuevo en main es una actualización. Un solo criterio para buscar, mostrar los cambios y compilar.
$RamaLarp = 'main'
# El commit de main en el repo (sin bajar nada). $null si el repo no contesta.
function Main-Larp-Remota {
  $git = Git-Exe
  if ($git) {
    try { $o = & $git ls-remote $UrlLarp "refs/heads/$RamaLarp" 2>$null; if ($LASTEXITCODE -eq 0 -and $o -match '^([0-9a-f]{40})') { return $Matches[1] } } catch {}
  }
  try { $r = Invoke-RestMethod "$ApiLarp/branches/$RamaLarp" -TimeoutSec 12 -Headers $CabeceraWeb; if ($r.commit.id) { return [string]$r.commit.id } } catch {}
  $null
}
# El commit instalado (lee .git\HEAD, sin llamar a git: es instantáneo). $null si no es un repo.
function Larp-Head($src) {
  $h = Join-Path $src '.git\HEAD'
  if (-not (Test-Path $h)) { return $null }
  $t = ([IO.File]::ReadAllText($h)).Trim()
  if ($t -match '^[0-9a-f]{40}$') { return $t }
  $git = Git-Exe; if ($git) { [string](& $git -C $src rev-parse HEAD 2>$null) } else { $null }
}
# El nombre de un commit como lo mostraba el clásico: la última versión publicada y cuántos cambios lleva encima
# ("v1.3.0 +251"), o la versión sola si es justo esa.
function Etiqueta-Larp($src, $ref = 'HEAD') {
  $git = Git-Exe; if (-not $git -or -not (Test-Path (Join-Path $src '.git'))) { return $null }
  $t = & $git -C $src describe --tags --match 'v*' --exclude '*-*' $ref 2>$null
  if ($t -match '^(v[\d.]+)-(\d+)-g[0-9a-f]+$') {
    # Se cuentan los mismos cambios que muestra la lista (sin los commits de unión).
    $n = & $git -C $src rev-list --count --no-merges "$($Matches[1])..$ref" 2>$null
    "$($Matches[1]) +$(if ($n -match '^\d+$') { $n } else { $Matches[2] })"
  } elseif ($t) { [string]$t } else { $null }
}
# Baja de main lo nuevo (sin cambiar lo instalado). Mientras espera no traba la ventana. $true si pudo.
function Bajar-Main-Larp($src) {
  $git = Git-Exe
  if (-not $git -or -not (Test-Path (Join-Path $src '.git'))) { return $false }
  & $git -C $src remote set-url origin $UrlLarp 2>$null
  $p = Start-Process -FilePath $git -ArgumentList @('-C', "`"$src`"", 'fetch', '--quiet', '--tags', '--force', 'origin', $RamaLarp) -WindowStyle Hidden -PassThru
  $t0 = Get-Date
  while (-not $p.HasExited -and ((Get-Date) - $t0).TotalSeconds -lt 60) {
    try { [System.Windows.Forms.Application]::DoEvents() } catch {}
    Start-Sleep -Milliseconds 80
  }
  if (-not $p.HasExited) { try { $p.Kill() } catch {}; return $false }
  $p.ExitCode -eq 0
}

# Los cambios entre la versión instalada y una nueva: los asuntos de los commits (git log HEAD..<tag>),
# igual que el launcher clásico (no hay "release notes": los cambios salen de git). $src = la copia compilada con .git.
# Devuelve una lista de líneas "dd/mm  asunto" (lo más nuevo primero), o @() si no se puede (ej. instalación importada).
function Cambios-Larp($src, $tag) {
  $git = Git-Exe
  if (-not $git -or -not (Test-Path (Join-Path $src '.git')) -or -not $tag) { return @() }
  # (lo nuevo ya lo bajó Bajar-Main-Larp; acá solo se listan los commits)
  # A git solo se le pasa texto ASCII (%x09 = tabulación) y su salida se lee como UTF-8: así no salen caracteres raros
  # con acentos ni con el separador, sea cual sea la codificación de la consola.
  $enc = [Console]::OutputEncoding
  try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
    $out = & $git -C $src -c i18n.logOutputEncoding=UTF-8 log --no-merges --date=format:%d/%m '--format=%ad%x09%s' "HEAD..$tag" 2>$null
  } finally { [Console]::OutputEncoding = $enc }
  @($out | Where-Object { $_ } | ForEach-Object { $p = $_ -split "`t", 2; "$($p[0])  ·  $($p[1])" })
}

# Baja el runtime de Direct3D 12 de Microsoft (Agility) al lado del larp.exe compilado (una sola vez).
function Bajar-Agility($relDir) {
  $d3d = Join-Path $relDir 'D3D12'
  if (Test-Path (Join-Path $d3d 'D3D12Core.dll')) { return $true }
  Avance ((T "Bajando runtime de Direct3D 12 (Agility {0}, ~20 MB)…") -f $AgilityLarp)
  $tmp = Join-Path $env:TEMP ('lasvegas-agility-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
  New-Item -ItemType Directory -Force $tmp | Out-Null
  $zip = Join-Path $tmp 'agility.zip'
  try {
    Invoke-WebRequest "https://www.nuget.org/api/v2/package/Microsoft.Direct3D.D3D12/$AgilityLarp" -OutFile $zip -UseBasicParsing -Headers $CabeceraWeb
    Expand-Archive $zip (Join-Path $tmp 'x') -Force
    New-Item -ItemType Directory -Force $d3d | Out-Null
    Copy-Item (Join-Path $tmp 'x\build\native\bin\x64\D3D12Core.dll'), (Join-Path $tmp 'x\build\native\bin\x64\d3d12SDKLayers.dll') $d3d -Force
    $true
  } catch {
    Write-Host ((T "No se pudo bajar el runtime de Direct3D 12: {0}") -f $($_.Exception.Message)) -ForegroundColor Red
    $false
  } finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

# Clona/actualiza larpcity/larp en <src>, hace checkout de la última versión estable y compila larp.
# Igual que Proyecto + Paso-Larp del clásico. Devuelve $true si quedó el larp.exe + D3D12Core.dll.
function Compilar-Larp($src, $version = '') {
  Avance (T 'Preparando las herramientas para compilar…')
  if (-not (Asegurar-Toolchain)) { Write-Host (T 'Faltan git, Rust o el compilador de C++.') -ForegroundColor Red; return $false }
  if (-not (Preparar-Compilador)) { Write-Host (T 'No encuentro el compilador de C++ o el Windows SDK.') -ForegroundColor Red; return $false }
  $git = Git-Exe
  New-Item -ItemType Directory -Force (Split-Path $src) | Out-Null

  # Barra: bajar el código 0-15 %, armar LarpCity 15-97 %, runtime de Direct3D 97-100 %. Los números salen de lo que
  # informan git (porcentaje recibido) y cargo (partes armadas de las que hay que armar): no son estimados.
  $verbo = if (Test-Path (Join-Path $src 'target\release\larp.exe')) { (T 'Actualizando') } else { (T 'Instalando') }
  $leerGit = { param($l)
    if ($l -match '^Receiving objects:\s+(\d+)%') { Avance-Pct ([int]$Matches[1] * 12 / 100) ((T "Bajando el código de LarpCity… {0} %") -f $($Matches[1])) }
    elseif ($l -match '^Resolving deltas:\s+(\d+)%') { Avance-Pct (12 + [int]$Matches[1] * 3 / 100) ((T "Preparando el código de LarpCity… {0} %") -f $($Matches[1])) } }
  Avance-Pct 0 (T 'Bajando el código de LarpCity…')
  if (Test-Path "$src\.git") {
    & $git -C $src remote set-url origin $UrlLarp
  } elseif ((Test-Path $src) -and (Get-ChildItem $src -Force -ErrorAction SilentlyContinue)) {
    # La carpeta ya tiene cosas pero no es un repo (emulador importado): se vuelve repo ahí mismo, sin borrar nada.
    & $git init --quiet $src
    & $git -C $src remote add origin $UrlLarp
  } else {
    [void](Correr-Leyendo $git @('clone', '--progress', $UrlLarp, $src) (Split-Path $src) $leerGit)
  }
  if (-not (Test-Path "$src\.git")) { Write-Host (T 'No se pudo bajar el código de LarpCity.') -ForegroundColor Red; return $false }
  if ((Correr-Leyendo $git @('-C', $src, 'fetch', '--progress', '--tags', '--force', 'origin', $RamaLarp) $src $leerGit) -ne 0) {
    Write-Host (T 'No se pudo bajar el código de LarpCity (¿sin internet?).') -ForegroundColor Red; return $false }
  Avance-Pct 15 (T 'Código de LarpCity listo.')

  # Lo último de la rama principal (main), con todos sus commits nuevos; o la versión elegida en ⋯ → Versión.
  $ref = if ($version) { "refs/tags/$version" } else { "origin/$RamaLarp" }
  # Si alguien tocó el código a mano, no piso sus cambios.
  if (& $git -C $src status --porcelain --untracked-files=no) {
    Write-Host (T 'Hay archivos cambiados a mano en el código de LarpCity; no lo actualizo.') -ForegroundColor Red; return $false
  }
  & $git -C $src checkout --quiet --force --detach $ref
  if ($LASTEXITCODE -ne 0) { Write-Host ((T "No pude pasar a lo último de {0}.") -f $RamaLarp) -ForegroundColor Red; return $false }
  $tag = Etiqueta-Larp $src; if (-not $tag) { $tag = $RamaLarp }
  Write-Host ((T "Versión de LarpCity: {0}") -f $tag) -ForegroundColor Green

  # Actualizar LarpCity es armar (compilar) el código nuevo, igual que en el launcher clásico: no publica programas listos.
  Avance-Pct 15 ((T "{0} LarpCity {1}…") -f $verbo, $tag)
  $leerCargo = { param($l)
    if ($l -match 'Building \[[^\]]*\]\s*(\d+)/(\d+)') {
      $n = [int]$Matches[1]; $m = [int]$Matches[2]
      if ($m -gt 0) { $pc = [int](100 * $n / $m); Avance-Pct (15 + 82 * $n / $m) ((T "{0} LarpCity {1}… {2} % ({3} de {4} partes)") -f $verbo, $tag, $pc, $n, $m) }
    } elseif ($l.Trim()) { Write-Host $l } }
  try {
    $c = Correr-Leyendo (Cargo-Exe) @('build', '--release', '--locked', '-p', 'larp') $src $leerCargo @{
      CARGO_TERM_PROGRESS_WHEN = 'always'; CARGO_TERM_PROGRESS_WIDTH = '160'; CARGO_TERM_COLOR = 'never' }
    if ($c -ne 0) { Write-Host (T 'Falló la compilación de LarpCity.') -ForegroundColor Red; return $false }
  } finally { Get-Process vctip -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue }

  Avance-Pct 97 ((T "LarpCity {0} armado. Revisando el runtime de Direct3D 12…") -f $tag)
  $rel = Join-Path $src 'target\release'
  if (-not (Bajar-Agility $rel)) { return $false }
  # Ya es una versión compilada de verdad: deja de figurar como "importado".
  Remove-Item (Join-Path $src 'importado.txt') -Force -ErrorAction SilentlyContinue
  (Test-Path (Join-Path $rel 'larp.exe')) -and (Test-Path (Join-Path $rel 'D3D12\D3D12Core.dll'))
}

# La versión instalada de LarpCity (tag de git si la hay, si no "commit corto"), o $null si no está compilado.
# Se guarda en memoria según el commit instalado (.git\HEAD): preguntarle a git tarda ~0,4 s y la ventana la pide
# muchas veces; así se calcula una sola vez y se vuelve a calcular solo si cambió lo instalado (al actualizar).
$CacheVersionLarp = @{}
function Version-Larp-Compilada($src) {
  if (Test-Path (Join-Path $src 'importado.txt')) { return 'importado' }
  $head = Join-Path $src '.git\HEAD'
  if (-not (Test-Path $head)) { return $null }
  $clave = "$src|" + ([IO.File]::ReadAllText($head)).Trim()
  if ($script:CacheVersionLarp.ContainsKey($clave)) { return $script:CacheVersionLarp[$clave] }
  $v = Etiqueta-Larp $src
  if (-not $v) { $v = Version-Larp-Git $src }
  if ($v) { $script:CacheVersionLarp[$clave] = $v }
  $v
}
function Version-Larp-Git($src) {
  $git = Git-Exe; if (-not $git) { return $null }
  $t = & $git -C $src describe --tags --exact-match 2>$null
  if ($t) { return [string]$t }
  $t = & $git -C $src describe --tags --match 'v*' --exclude '*-*' 2>$null
  if ($t) { return [string]$t }
  $c = & $git -C $src rev-parse --short HEAD 2>$null
  if ($c) { return "commit $c" }
  $null
}
