# Compilación de LarpCity desde el código (larpcity/larp), igual que el launcher clásico de Xbox PC.
# Desde el 09/12 LarpCity dejó de publicar paquetes en GitHub Releases: se compila del código.
# Instala git, Rust y Build Tools de C++ si faltan (winget), clona el repo, hace checkout de la
# última versión estable (tag vX.Y.Z) y corre "cargo build --release --locked -p larp".
# Lo usan instalar.ps1 (para instalar/actualizar/reparar LarpCity) y LasVegas.ps1 (para el estado y el arranque).

$RepoLarp = 'larpcity/larp'
$UrlLarp  = 'https://github.com/larpcity/larp'
$AgilityLarp = '1.620.2'

# Avisa el progreso si estamos dentro de la ventana de instalación (la función Prog la define instalar.ps1).
function Avance($txt) {
  Write-Host "  • $txt"
  if (Get-Command Prog -ErrorAction SilentlyContinue) { Prog -2 $txt }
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
    throw 'No encuentro winget. Instalá "Instalador de aplicación" desde la Microsoft Store y volvé a probar.'
  }
  winget install --id $id -e --accept-source-agreements --accept-package-agreements @extra
  Refrescar-Path
}
# Instala git, Rust y Build Tools de C++ si faltan. Devuelve $true si quedaron los tres.
function Asegurar-Toolchain {
  if (-not (Tiene-Git)) { Avance 'Instalando Git…'; Winget-Instalar 'Git.Git' }
  if (-not (Tiene-Rust)) {
    Avance 'Instalando Rust…'; Winget-Instalar 'Rustlang.Rustup'
    $ru = "$env:USERPROFILE\.cargo\bin\rustup.exe"
    if (Test-Path $ru) { & $ru default stable-x86_64-pc-windows-msvc }
  }
  if (-not (Tiene-Compilador)) {
    Avance 'Instalando Build Tools de C++ (puede tardar y pedir permiso de Windows)…'
    Winget-Instalar 'Microsoft.VisualStudio.2022.BuildTools' @('--override', '--passive --wait --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended')
  }
  Refrescar-Path
  (Tiene-Git) -and (Tiene-Rust) -and (Tiene-Compilador)
}

# La última versión estable publicada: la "Latest" de GitHub si existe; si no (LarpCity publica por tags),
# la tag vX.Y.Z más alta sin sufijo que ya bajó git.
function Ultima-Tag-Larp($src) {
  try {
    $r = Invoke-RestMethod "https://api.github.com/repos/$RepoLarp/releases/latest" -TimeoutSec 10 -Headers $CabeceraWeb
    if ($r.tag_name) { return [string]$r.tag_name }
  } catch {}
  & (Git-Exe) -C $src tag --list 'v*' --sort=-v:refname | Where-Object { $_ -notlike '*-*' } | Select-Object -First 1
}

# La última versión estable de LarpCity en GitHub (tag vX.Y.Z más alta), para avisar si hay una nueva. $null si no se pudo.
function Ultima-Tag-Larp-Remota {
  # Primero por git (git ls-remote no tiene el límite de 60/hora de la API de GitHub, y git ya está para LarpCity).
  $git = Git-Exe
  if ($git) {
    try {
      $out = & $git ls-remote --tags --refs $UrlLarp 2>$null
      if ($LASTEXITCODE -eq 0 -and $out) {
        $tag = @($out | ForEach-Object { if ($_ -match 'refs/tags/(v[0-9]+\.[0-9]+\.[0-9]+)$') { $Matches[1] } }) |
          Sort-Object { [version]($_ -replace '^v', '') } -Descending | Select-Object -First 1
        if ($tag) { return $tag }
      }
    } catch {}
  }
  # Si no hay git o falló, por la API de tags.
  try {
    $ts = Invoke-RestMethod "https://api.github.com/repos/$RepoLarp/tags?per_page=100" -TimeoutSec 12 -Headers $CabeceraWeb
    @($ts.name) | Where-Object { $_ -match '^v[0-9]+\.[0-9]+\.[0-9]+$' } | Sort-Object { [version]($_ -replace '^v', '') } -Descending | Select-Object -First 1
  } catch { $null }
}

# Baja el runtime de Direct3D 12 de Microsoft (Agility) al lado del larp.exe compilado (una sola vez).
function Bajar-Agility($relDir) {
  $d3d = Join-Path $relDir 'D3D12'
  if (Test-Path (Join-Path $d3d 'D3D12Core.dll')) { return $true }
  Avance "Bajando runtime de Direct3D 12 (Agility $AgilityLarp, ~20 MB)…"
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
    Write-Host "No se pudo bajar el runtime de Direct3D 12: $($_.Exception.Message)" -ForegroundColor Red
    $false
  } finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

# Clona/actualiza larpcity/larp en <src>, hace checkout de la última versión estable y compila larp.
# Igual que Proyecto + Paso-Larp del clásico. Devuelve $true si quedó el larp.exe + D3D12Core.dll.
function Compilar-Larp($src) {
  Avance 'Preparando las herramientas para compilar…'
  if (-not (Asegurar-Toolchain)) { Write-Host 'Faltan git, Rust o el compilador de C++.' -ForegroundColor Red; return $false }
  if (-not (Preparar-Compilador)) { Write-Host 'No encuentro el compilador de C++ o el Windows SDK.' -ForegroundColor Red; return $false }
  $git = Git-Exe
  New-Item -ItemType Directory -Force (Split-Path $src) | Out-Null

  Avance 'Bajando el código de LarpCity…'
  if (Test-Path "$src\.git") {
    & $git -C $src remote set-url origin $UrlLarp
  } else {
    & $git clone $UrlLarp $src
  }
  if (-not (Test-Path "$src\.git")) { Write-Host 'No se pudo bajar el código de LarpCity.' -ForegroundColor Red; return $false }
  & $git -C $src fetch --quiet --tags --force origin

  $tag = Ultima-Tag-Larp $src
  if (-not $tag) { Write-Host 'No encontré una versión estable de LarpCity.' -ForegroundColor Red; return $false }
  # Si alguien tocó el código a mano, no piso sus cambios.
  if (& $git -C $src status --porcelain --untracked-files=no) {
    Write-Host 'Hay archivos cambiados a mano en el código de LarpCity; no cambio de versión.' -ForegroundColor Red; return $false
  }
  & $git -C $src checkout --quiet --detach $tag
  if ($LASTEXITCODE -ne 0) { Write-Host "No pude pasar a la versión $tag." -ForegroundColor Red; return $false }
  Write-Host "Versión de LarpCity: $tag" -ForegroundColor Green

  Avance "Compilando LarpCity $tag (la primera vez tarda 20-40 min)…"
  Push-Location $src
  try {
    & (Cargo-Exe) build --release --locked -p larp
    if ($LASTEXITCODE -ne 0) { Write-Host 'Falló la compilación de LarpCity.' -ForegroundColor Red; return $false }
  } finally { Pop-Location; Get-Process vctip -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue }

  $rel = Join-Path $src 'target\release'
  if (-not (Bajar-Agility $rel)) { return $false }
  (Test-Path (Join-Path $rel 'larp.exe')) -and (Test-Path (Join-Path $rel 'D3D12\D3D12Core.dll'))
}

# La versión instalada de LarpCity (tag de git si la hay, si no "commit corto"), o $null si no está compilado.
function Version-Larp-Compilada($src) {
  if (Test-Path (Join-Path $src 'importado.txt')) { return 'importado' }
  if (-not (Test-Path "$src\.git")) { return $null }
  $git = Git-Exe; if (-not $git) { return $null }
  $t = & $git -C $src describe --tags --exact-match 2>$null
  if ($t) { return [string]$t }
  $t = & $git -C $src describe --tags --match 'v*' --exclude '*-*' 2>$null
  if ($t) { return [string]$t }
  $c = & $git -C $src rev-parse --short HEAD 2>$null
  if ($c) { return "commit $c" }
  $null
}
