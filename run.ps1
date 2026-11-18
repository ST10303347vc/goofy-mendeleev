$ErrorActionPreference = 'Stop'
$desktop = $args.Count -gt 0 -and $args[0] -eq '-Desktop'
$serverArgs = @(if ($desktop) { $args | Select-Object -Skip 1 } else { $args })
$launchLock = $null
$ownsLaunchLock = $false

Push-Location -LiteralPath $PSScriptRoot
try {
    if ($desktop) {
        $sha256 = [Security.Cryptography.SHA256]::Create()
        try {
            $pathHash = [Convert]::ToBase64String($sha256.ComputeHash([Text.Encoding]::UTF8.GetBytes($PSScriptRoot.ToLowerInvariant()))).Replace('/', '_')
        } finally {
            $sha256.Dispose()
        }
        $launchLock = [Threading.Mutex]::new($false, "Local\GoofyMendeleev-$pathHash")
        try { $ownsLaunchLock = $launchLock.WaitOne(0) }
        catch [Threading.AbandonedMutexException] { $ownsLaunchLock = $true }
        if (!$ownsLaunchLock) { exit 0 }
    }

    $python = if ($env:GOOFY_PYTHON) { $env:GOOFY_PYTHON } else { 'python' }
    # Keep environments for different interpreters separate.
    $pythonKey, $requirementsHash, $lockHash, $assetHash = & $python -c @'
import hashlib
import sys
from pathlib import Path

if sys.version_info < (3, 10):
    sys.exit(1)
print(hashlib.sha256((sys.executable + sys.version).encode()).hexdigest()[:16])
def digest(filenames):
    return hashlib.sha256(b''.join(hashlib.sha256(Path(name).read_bytes()).digest() for name in filenames)).hexdigest()

print(digest(('requirements.txt', 'requirements-windows.txt')))
print(hashlib.sha256(Path('package-lock.json').read_bytes()).hexdigest())
print(digest(('package-lock.json', 'scripts/build-frontend.mjs', 'scripts/tailwind.config.cjs', 'frontend/index.html', 'frontend/app.js')))
'@
    if ($LASTEXITCODE -ne 0) { throw 'Install Python 3.10+ or set GOOFY_PYTHON to its executable.' }

    $venv = Join-Path $PSScriptRoot ".build/windows/$pythonKey"
    $venvPython = Join-Path $venv 'Scripts/python.exe'
    $pythonStamp = Join-Path $venv 'requirements.sha256'
    if (!(Test-Path -LiteralPath $venvPython) -or !(Test-Path -LiteralPath $pythonStamp)) {
        & $python -m venv $venv
        if ($LASTEXITCODE -ne 0) { throw 'Could not create the Python environment.' }
    }
    if (!(Test-Path -LiteralPath $pythonStamp) -or (Get-Content -LiteralPath $pythonStamp -Raw).Trim() -ne $requirementsHash) {
        if (Test-Path -LiteralPath $pythonStamp) { Remove-Item -LiteralPath $pythonStamp }
        & $venvPython -m pip --disable-pip-version-check install --quiet -r requirements.txt -r requirements-windows.txt
        if ($LASTEXITCODE -ne 0) { throw 'Could not install the Python dependencies.' }
        Set-Content -LiteralPath $pythonStamp -Value $requirementsHash
    }

    if (!($serverArgs -match '^--import-legacy(?:=|$)|^(?:-h|--help)$')) {
        $assetStamp = '.build/windows/frontend.sha256'
        $previousAssetHash, $assets = if (Test-Path -LiteralPath $assetStamp) { Get-Content -LiteralPath $assetStamp }
        $missingAssets = $assets | Where-Object { !(Test-Path -LiteralPath "frontend/assets/$_" -PathType Leaf) }
        if (!$assets -or $missingAssets -or $previousAssetHash -ne $assetHash) {
            $npm = Get-Command npm.cmd -ErrorAction SilentlyContinue
            if (!$npm) { throw 'Install Node.js with npm to build the browser assets.' }

            $npmStamp = '.build/windows/npm.sha256'
            if (!(Test-Path -LiteralPath 'node_modules/.package-lock.json') -or !(Test-Path -LiteralPath $npmStamp) -or
                (Get-Content -LiteralPath $npmStamp -Raw).Trim() -ne $lockHash) {
                if (Test-Path -LiteralPath $npmStamp) { Remove-Item -LiteralPath $npmStamp }
                & $npm.Source ci --ignore-scripts --no-fund --no-audit
                if ($LASTEXITCODE -ne 0) { throw 'Could not install the frontend dependencies.' }
                Set-Content -LiteralPath $npmStamp -Value $lockHash
            }
            if (Test-Path -LiteralPath $assetStamp) { Remove-Item -LiteralPath $assetStamp }
            & $npm.Source run build
            if ($LASTEXITCODE -ne 0) { throw 'Could not build the browser assets.' }
            $assets = Get-ChildItem -LiteralPath 'frontend/assets' -File -Name
            Set-Content -LiteralPath $assetStamp -Value (@($assetHash) + $assets)
        }
    }

    if ($desktop -and !($serverArgs -match '^--import-legacy(?:=|$)|^(?:-h|--help)$')) {
        & $venvPython scripts/windows-desktop.py @serverArgs
    } else {
        & $venvPython -m backend.server @serverArgs
    }
    exit $LASTEXITCODE
} catch {
    if ($desktop -and $env:GOOFY_SHOW_LAUNCH_ERROR -eq '1') {
        Add-Type -AssemblyName System.Windows.Forms
        [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Goofy Mendeleev', 'OK', 'Error')
    }
    throw
} finally {
    if ($ownsLaunchLock) { $launchLock.ReleaseMutex() }
    if ($launchLock) { $launchLock.Dispose() }
    Pop-Location
}
