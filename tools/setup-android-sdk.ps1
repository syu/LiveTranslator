# Installs the Android SDK pieces RTranslator needs to build (NDK + CMake pinned in app/build.gradle).
# Uses Google's official sdkmanager; downloads command-line tools first if missing.
# Run in a normal PowerShell (not a sandboxed shell) so files land in the real %LOCALAPPDATA%.

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # the PS 5.1 progress bar makes Invoke-WebRequest extremely slow

$sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
$packages = @('ndk/28.0.12674087', 'cmake/3.22.1', 'platforms/android-36', 'build-tools/35.0.0')

# sdkmanager needs a JDK; use the one bundled with Android Studio.
$jbr = 'C:\Program Files\Android\Android Studio\jbr'
if (-not (Test-Path "$jbr\bin\java.exe")) { throw "Android Studio JBR not found at $jbr" }
$env:JAVA_HOME = $jbr

$sdkmanager = Join-Path $sdk 'cmdline-tools\latest\bin\sdkmanager.bat'
if (-not (Test-Path $sdkmanager)) {
    Write-Host 'Command-line tools missing; looking up the latest version from dl.google.com ...'
    $repoBase = 'https://dl.google.com/android/repository/'
    [xml]$repo = (Invoke-WebRequest -UseBasicParsing ($repoBase + 'repository2-3.xml')).Content
    $pkg = $repo.SelectNodes('//remotePackage') | Where-Object { $_.path -eq 'cmdline-tools;latest' } | Select-Object -First 1
    $archive = $pkg.archives.archive | Where-Object { $_.'host-os' -eq 'windows' } | Select-Object -First 1
    $url = $repoBase + $archive.complete.url
    Write-Host "Downloading $url"

    $tmp = Join-Path $env:TEMP ('android-cmdline-tools-' + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $tmp | Out-Null
    $zip = Join-Path $tmp 'cmdline-tools.zip'
    Invoke-WebRequest -UseBasicParsing $url -OutFile $zip

    $hash = (Get-FileHash $zip -Algorithm SHA1).Hash.ToLower()
    if ($hash -ne $archive.complete.checksum.'#text'.ToLower() -and $hash -ne ([string]$archive.complete.checksum).ToLower()) {
        throw "Checksum mismatch for $zip"
    }

    Expand-Archive $zip -DestinationPath $tmp
    $dest = Join-Path $sdk 'cmdline-tools\latest'
    New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
    Move-Item (Join-Path $tmp 'cmdline-tools') $dest
    Remove-Item -Recurse -Force $tmp
}

# sdkmanager.bat now forwards to the new Android CLI and mangles 'pkg;version' arguments,
# so call android.exe directly with its own 'path/version' package names.
$android = Join-Path $sdk 'cmdline-tools\latest\bin\android.exe'
foreach ($p in $packages) {
    if (Test-Path (Join-Path $sdk $p)) { Write-Host "Already installed: $p"; continue }
    Write-Host "Installing: $p"
    & $android "--sdk=$sdk" sdk install --no-metrics $p
    if ($LASTEXITCODE -ne 0) { throw "android sdk install $p failed with exit code $LASTEXITCODE" }
}

Write-Host ''
& $android "--sdk=$sdk" sdk list --no-metrics
