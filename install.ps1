[CmdletBinding()]
param(
    $badParam,
    [Parameter(Mandatory=$False)][switch]$disableMetrics = $false,
    [Parameter(Mandatory=$False)][switch]$Offline = $false
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Start-Transcript -Path "$PSScriptRoot\install-log.txt" -Append

$OPENCV_VERSION  = "4.10.0"
$OPENCV_ROOT     = "C:\opencv"
$OPENCV_SRC      = "C:\opencv\src"
$OPENCV_CONTRIB  = "C:\opencv\contrib"
$OPENCV_BUILD    = "C:\opencv\build"
$OPENCV_INSTALL  = "C:\opencv\install"
$DPP_VERSION     = "v10.0.35"
$DPP_ROOT        = "C:\dpp"
$DPP_SRC         = "C:\dpp\src"
$DPP_BUILD       = "C:\dpp\build"
$DPP_INSTALL     = "C:\dpp\install"

if ($badParam) {
    if ($disableMetrics -and $badParam -eq "1") {
        Write-Warning "'disableMetrics 1' is deprecated, use -disableMetrics switch instead."
    } else {
        throw "Only named parameters are allowed."
    }
}

$GitForWindows = @(
    "https://github.com/git-for-windows/git/releases/download/v2.44.0.windows.1/Git-2.44.0-64-bit.exe",
    "https://gitforwindows.org"
)

$CMakeSource = @(
    "https://github.com/Kitware/CMake",
    "https://cmake.org"
)

$OpenCVSource = @(
    "https://github.com/opencv/opencv"
)

$DPPSource = @(
    "https://github.com/brainboxdotcc/DPP"
)

$Hashes = @{
    "Git-2.44.0-64-bit.exe" = "2a916914d7c58b6fc1bde34e34bc3bdf1de4e74ee3ea1efbe9a3b7ebf5cf8e56"
}

Write-Host ""
Write-Host "================================================"
Write-Host "  GoyBot "
Write-Host "================================================"
Write-Host ""

if ($Offline) {
    Write-Host "  [OFFLINE MODE] Skipping all downloads" -ForegroundColor Yellow
    Write-Host ""
}

function Get-Architecture() {
    if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64" -or $env:PROCESSOR_IDENTIFIER -match "ARMv[8,9] \(64-bit\)") {
        return "arm64-windows"
    }
    if ($env:PROCESSOR_ARCHITECTURE -eq "x86") {
        return "x86-windows"
    }
    return "x64-windows"
}

function Test-Command($Name) {
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Confirm-FileHash($FilePath, $ExpectedHash) {
    Write-Host "  Verifying hash..." -NoNewline
    $actual = (Get-FileHash -Path $FilePath -Algorithm SHA256).Hash
    if ($actual -eq $ExpectedHash.ToUpper()) {
        Write-Host " OK" -ForegroundColor Green
        return $true
    }
    Write-Host " MISMATCH" -ForegroundColor Red
    Write-Host "  Expected: $($ExpectedHash.ToUpper())"
    Write-Host "  Got:      $actual"
    return $false
}

function Test-MirrorList($Urls, $Label = "source", $TimeoutSeconds = 5) {
    if ($Offline) {
        Write-Host "  [OFFLINE] Skipping connectivity check for $Label" -ForegroundColor Yellow
        return $true
    }

    Write-Host "  Checking $Label connectivity..."

    foreach ($url in $Urls) {
        Write-Host "    $url" -NoNewline
        try {
            $uri      = [Uri]$url
            $hostname = $uri.Host
            Resolve-DnsName -Name $hostname -ErrorAction Stop | Out-Null
            $tcp = Test-NetConnection -ComputerName $hostname -Port 443 -WarningAction SilentlyContinue
            if (-not $tcp.TcpTestSucceeded) {
                Write-Host " [TCP FAIL]" -ForegroundColor Red
                continue
            }
            $stopwatch = [Diagnostics.Stopwatch]::StartNew()
            Invoke-WebRequest -Uri $url -Method Head -TimeoutSec $TimeoutSeconds -UseBasicParsing -ErrorAction Stop | Out-Null
            $stopwatch.Stop()
            $ms = [Math]::Round($stopwatch.Elapsed.TotalMilliseconds, 1)
            Write-Host " [OK ${ms}ms]" -ForegroundColor Green
            return $true
        } catch {
            Write-Host " [FAIL] $($_.Exception.Message)" -ForegroundColor Red
        }
    }
    return $false
}

function Update-SessionPath() {
    $env:PATH = [Environment]::GetEnvironmentVariable("PATH", "Machine") + ";" + [Environment]::GetEnvironmentVariable("PATH", "User")
}

function Add-ToSystemPath($NewPath) {
    $current = [Environment]::GetEnvironmentVariable("PATH", "Machine")
    if ($current -notlike "*$NewPath*") {
        Write-Host "  Adding $NewPath to system PATH..."
        [Environment]::SetEnvironmentVariable("PATH", "$current;$NewPath", "Machine")
        Update-SessionPath
    } else {
        Write-Host "  $NewPath already in system PATH." -ForegroundColor Green
    }
}

function Install-ViaWinget($PackageId) {
    Write-Host "  Installing $PackageId via winget..." -NoNewline
    if (-not (Test-Command winget)) {
        Write-Host " winget not available" -ForegroundColor Yellow
        return $false
    }
    $argList = @("install", "--id", $PackageId, "--silent", "--accept-package-agreements", "--accept-source-agreements")
    winget @argList | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Host " OK" -ForegroundColor Green
        return $true
    }
    Write-Host " Failed (exit $LASTEXITCODE)" -ForegroundColor Red
    return $false
}

function Install-ViaDirectDownload($Url, $InstallerArgs = "/VERYSILENT /NORESTART /NOCANCEL /SP-", $ExpectedHash = $null) {
    $fileName = [IO.Path]::GetFileName(([Uri]$Url).LocalPath)
    $outFile  = "$env:TEMP\$fileName"
    Write-Host "  Downloading $fileName..." -NoNewline
    try {
        Invoke-WebRequest -Uri $Url -OutFile $outFile -UseBasicParsing -ErrorAction Stop
        Write-Host " OK" -ForegroundColor Green
    } catch {
        Write-Host " FAILED: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
    if ($ExpectedHash) {
        $hashOk = Confirm-FileHash $outFile $ExpectedHash
        if (-not $hashOk) {
            Remove-Item $outFile -Force
            Write-Host "  File deleted due to hash mismatch." -ForegroundColor Red
            return $false
        }
    }
    Write-Host "  Running installer silently..."
    Start-Process $outFile -ArgumentList $InstallerArgs -Wait
    Remove-Item $outFile -Force -ErrorAction SilentlyContinue
    return $true
}

function Install-Git() {
    Write-Host "`n[GIT]"
    if (Test-Command git) {
        Write-Host "  Already installed: $(git --version)" -ForegroundColor Green
        return $true
    }
    if ($Offline) {
        Write-Host "  Git not found and offline mode is active." -ForegroundColor Red
        return $false
    }
    $reachable = Test-MirrorList $GitForWindows "Git"
    if (-not $reachable) {
        Write-Host "  Cannot reach any Git source." -ForegroundColor Red
        return $false
    }
    $ok = Install-ViaWinget "Git.Git"
    if (-not $ok) {
        Write-Host "  Falling back to direct download..." -ForegroundColor Yellow
        $ok = Install-ViaDirectDownload $GitForWindows[0] "/VERYSILENT /NORESTART /NOCANCEL /SP-" $Hashes["Git-2.44.0-64-bit.exe"]
    }
    if (-not $ok) {
        Write-Host "  All Git install methods failed." -ForegroundColor Red
        return $false
    }
    Update-SessionPath
    if (Test-Command git) {
        Write-Host "  Git ready: $(git --version)" -ForegroundColor Green
        return $true
    }
    Write-Host ""
    Write-Host "  Git installed but requires a terminal restart." -ForegroundColor Yellow
    Write-Host "  Please reopen PowerShell and run install.ps1 again."
    Stop-Transcript
    exit 0
}

function Install-CMake() {
    Write-Host "`n[CMAKE]"
    if (Test-Command cmake) {
        Write-Host "  Already installed: $(cmake --version | Select-Object -First 1)" -ForegroundColor Green
        return $true
    }
    if ($Offline) {
        Write-Host "  CMake not found and offline mode is active." -ForegroundColor Red
        return $false
    }
    $reachable = Test-MirrorList $CMakeSource "CMake"
    if (-not $reachable) {
        Write-Host "  Cannot reach CMake source." -ForegroundColor Red
        return $false
    }
    $ok = Install-ViaWinget "Kitware.CMake"
    if (-not $ok) {
        Write-Host "  All CMake install methods failed." -ForegroundColor Red
        return $false
    }
    Update-SessionPath
    if (Test-Command cmake) {
        Write-Host "  CMake ready: $(cmake --version | Select-Object -First 1)" -ForegroundColor Green
        return $true
    }
    Write-Host ""
    Write-Host "  CMake installed but requires a terminal restart." -ForegroundColor Yellow
    Write-Host "  Please reopen PowerShell and run install.ps1 again."
    Stop-Transcript
    exit 0
}

function Install-OpenCV() {
    Write-Host "`n[OPENCV]"

    if (Test-Path $OPENCV_INSTALL) {
        Write-Host "  Already built and installed at $OPENCV_INSTALL. Skipping OpenCV build." -ForegroundColor Green
        return $true
    }

    if (-not $Offline) {
        $reachable = Test-MirrorList $OpenCVSource "OpenCV"
        if (-not $reachable) {
            Write-Host "  Cannot reach OpenCV source." -ForegroundColor Red
            return $false
        }
    }

    New-Item -ItemType Directory -Force -Path $OPENCV_ROOT | Out-Null

    if (-not (Test-Path $OPENCV_SRC)) {
        Write-Host "  Cloning opencv $OPENCV_VERSION..."
        git clone --depth=1 --branch $OPENCV_VERSION https://github.com/opencv/opencv.git $OPENCV_SRC
        if ($LASTEXITCODE -ne 0) {
            Write-Host "  Clone failed." -ForegroundColor Red
            return $false
        }
    } else {
        Write-Host "  opencv source already present, skipping clone." -ForegroundColor Green
    }

    if (-not (Test-Path $OPENCV_CONTRIB)) {
        Write-Host "  Cloning opencv_contrib $OPENCV_VERSION..."
        git clone --depth=1 --branch $OPENCV_VERSION https://github.com/opencv/opencv_contrib.git $OPENCV_CONTRIB
        if ($LASTEXITCODE -ne 0) {
            Write-Host "  Clone failed." -ForegroundColor Red
            return $false
        }
    } else {
        Write-Host "  opencv_contrib source already present, skipping clone." -ForegroundColor Green
    }

    New-Item -ItemType Directory -Force -Path $OPENCV_BUILD   | Out-Null
    New-Item -ItemType Directory -Force -Path $OPENCV_INSTALL | Out-Null

    Write-Host "  Configuring OpenCV $OPENCV_VERSION..."
    cmake -S $OPENCV_SRC -B $OPENCV_BUILD `
        -DCMAKE_INSTALL_PREFIX="$OPENCV_INSTALL" `
        -DOPENCV_EXTRA_MODULES_PATH="$OPENCV_CONTRIB\modules" `
        -DBUILD_TESTS=OFF `
        -DBUILD_PERF_TESTS=OFF `
        -DBUILD_EXAMPLES=OFF `
        -DBUILD_DOCS=OFF `
        -DWITH_CUDA=OFF `
        -DBUILD_opencv_python3=OFF `
        -DBUILD_opencv_python2=OFF `
        -DBUILD_SHARED_LIBS=ON `
        -DOPENCV_PYTHON_SKIP_DETECTION=ON `
        -DPYTHON_EXECUTABLE="" `
        -DPYTHON2_EXECUTABLE="" `
        -DPYTHON3_EXECUTABLE="" `
        -Wno-dev

    if ($LASTEXITCODE -ne 0) {
        Write-Host "  CMake configure failed." -ForegroundColor Red
        return $false
    }

    Write-Host "  Building OpenCV Debug (this will take a while)..."
    cmake --build $OPENCV_BUILD --config Debug --parallel
    if ($LASTEXITCODE -ne 0) {
        Write-Host "  Debug build failed." -ForegroundColor Red
        return $false
    }

    Write-Host "  Building OpenCV Release (this will take a while)..."
    cmake --build $OPENCV_BUILD --config Release --parallel
    if ($LASTEXITCODE -ne 0) {
        Write-Host "  Release build failed." -ForegroundColor Red
        return $false
    }

    Write-Host "  Installing OpenCV to $OPENCV_INSTALL..."
    cmake --install $OPENCV_BUILD --config Debug
    cmake --install $OPENCV_BUILD --config Release
    if ($LASTEXITCODE -ne 0) {
        Write-Host "  Install failed." -ForegroundColor Red
        return $false
    }

    Add-ToSystemPath "$OPENCV_INSTALL\bin"

    $current = [Environment]::GetEnvironmentVariable("CMAKE_PREFIX_PATH", "Machine")
    if ($current -notlike "*$OPENCV_INSTALL*") {
        $updated = if ([string]::IsNullOrEmpty($current)) { $OPENCV_INSTALL } else { "$current;$OPENCV_INSTALL" }
        [Environment]::SetEnvironmentVariable("CMAKE_PREFIX_PATH", $updated, "Machine")
        Write-Host "  Added $OPENCV_INSTALL to CMAKE_PREFIX_PATH" -ForegroundColor Green
    }

    Update-SessionPath

    Write-Host "  OpenCV $OPENCV_VERSION installed to $OPENCV_INSTALL" -ForegroundColor Green
    return $true
}

function Install-DPP() {
    Write-Host "`n[DPP]"
    
    # We check if it already compiled successfully before
    if (Test-Path "$DPP_INSTALL\lib\cmake\dpp\dpp-config.cmake") {
        Write-Host "  Already built and installed at $DPP_INSTALL. Skipping DPP build." -ForegroundColor Green
        return $true
    }

    if (-not $Offline) {
        $reachable = Test-MirrorList $DPPSource "DPP"
        if (-not $reachable) {
            Write-Host "  Cannot reach DPP source." -ForegroundColor Red
            return $false
        }
    }

    New-Item -ItemType Directory -Force -Path $DPP_ROOT -ErrorAction SilentlyContinue | Out-Null

    if (-not (Test-Path $DPP_SRC)) {
        Write-Host "  Cloning DPP $DPP_VERSION..."
        git clone --depth=1 --branch $DPP_VERSION https://github.com/brainboxdotcc/DPP.git $DPP_SRC
        if ($LASTEXITCODE -ne 0) {
            Write-Host "  Clone failed." -ForegroundColor Red
            return $false
        }
    } else {
        Write-Host "  DPP source already present, skipping clone." -ForegroundColor Green
    }

    New-Item -ItemType Directory -Force -Path $DPP_BUILD -ErrorAction SilentlyContinue | Out-Null
    New-Item -ItemType Directory -Force -Path $DPP_INSTALL -ErrorAction SilentlyContinue | Out-Null

    Write-Host "  Configuring DPP $DPP_VERSION..."
    cmake -S $DPP_SRC -B $DPP_BUILD `
        -DCMAKE_INSTALL_PREFIX="$DPP_INSTALL" `
        -DDPP_BUILD_TEST=OFF `
        -DWITH_VOICE=OFF `
        -Wno-dev

    if ($LASTEXITCODE -ne 0) {
        Write-Host "  CMake configure failed for DPP." -ForegroundColor Red
        return $false
    }

    Write-Host "  Building DPP Release (this will take a while)..."
    cmake --build $DPP_BUILD --config Release --parallel
    if ($LASTEXITCODE -ne 0) {
        Write-Host "  Release build failed." -ForegroundColor Red
        return $false
    }

    Write-Host "  Installing DPP to $DPP_INSTALL..."
    cmake --install $DPP_BUILD --config Release
    if ($LASTEXITCODE -ne 0) {
        Write-Host "  Install failed." -ForegroundColor Red
        return $false
    }

    Write-Host "  DPP $DPP_VERSION installed to $DPP_INSTALL" -ForegroundColor Green
    return $true
}

$arch = Get-Architecture

$gitOk = Install-Git
if (-not $gitOk) {
    Write-Host "`n[FATAL] Git is required. Cannot continue." -ForegroundColor Red
    Stop-Transcript
    exit 1
}

$cmakeOk = Install-CMake
if (-not $cmakeOk) {
    Write-Host "`n[FATAL] CMake is required. Cannot continue." -ForegroundColor Red
    Stop-Transcript
    exit 1
}

$opencvOk = Install-OpenCV

$dppOk = Install-DPP

function CMAKE-BUILD() {
    $buildType = "Debug"
    $sourceDir = "."
    $buildDir  = "build"
    $domain    = ""
    $noCompile = $false

    for ($i = 0; $i -lt $args.Count; $i++) {
        switch ($args[$i]) {
            "--type"      { $buildType = $args[$i + 1]; $i++ }
            "--source"    { $sourceDir = $args[$i + 1]; $i++ }
            "--build-dir" { $buildDir  = $args[$i + 1]; $i++ }
            "-n"          { $noCompile = $true }
            "-d"          { $domain    = $args[$i + 1]; $i++ }
            "/d"          { $domain    = $args[$i + 1]; $i++ }
            default       { Write-Host "  Unknown argument: $($args[$i])" -ForegroundColor Yellow }
        }
    }
    
    if (Test-Path $buildDir) {
        Write-Host "`n[CMAKE] Build directory '$buildDir' already exists. Skipping project build." -ForegroundColor Green
        return $true
    }

    $valid = @("DEBUG", "RELEASE", "RelWithDebInfo", "MinSizeRel", "SoftBuild", "HardBuild")
    if ($buildType -notin $valid) {
        Write-Host "  Invalid build type: $buildType" -ForegroundColor Red
        Write-Host "  Valid options: $($valid -join ', ')"
        return $false
    }

    Write-Host "`n[CMAKE] Configuring..."
    Write-Host "  Source:    $sourceDir"
    Write-Host "  Build dir: $buildDir"
    Write-Host "  Type:      $buildType"
    if ($domain) { Write-Host "  Domain:    $domain" }

    cmake -S $sourceDir -B $buildDir `
        -DCMAKE_BUILD_TYPE="$buildType" `
        -DBUILD_MODE="$buildType" `
        -DOpenCV_DIR="$OPENCV_INSTALL" `
        -Ddpp_DIR="$DPP_INSTALL\lib\cmake\dpp"

    if ($LASTEXITCODE -ne 0) {
        Write-Host " Cmake configure failed." -ForegroundColor Red
        return $false
    }

    if ($noCompile) {
        Write-Host "  -n passed, skipping build step." -ForegroundColor Yellow
        return $true
    }

    Write-Host "`n[CMAKE] Building..."
    cmake --build $buildDir --config "$buildType"

    if ($LASTEXITCODE -ne 0) {
        Write-Host "  Build failed." -ForegroundColor Red
        return $false
    }

    Write-Host "CMAKE Build finished" -ForegroundColor Green
    return $true
}

Write-Host ""
Write-Host "================================================"
Write-Host "  Install Summary"
Write-Host "================================================"
Write-Host "  Architecture:  $arch"
Write-Host "  Git:           $(if ($gitOk)    { 'OK' } else { 'FAILED' })"
Write-Host "  CMake:         $(if ($cmakeOk)  { 'OK' } else { 'FAILED' })"
Write-Host "  OpenCV:        $(if ($opencvOk) { 'OK' } else { 'FAILED' })"
Write-Host "  DPP:           $(if ($dppOk)    { 'OK' } else { 'FAILED' })"
Write-Host "================================================"
Write-Host ""

Write-Host "Building CMAKE"
CMAKE-BUILD

Stop-Transcript