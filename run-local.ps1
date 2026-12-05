param(
    [int]$Port = 18766,
    [switch]$ImportLegacy,
    [switch]$NoBrowser
)

$ErrorActionPreference = 'Stop'
Push-Location -LiteralPath $PSScriptRoot
try {
    if (!(Test-Path 'node_modules')) {
        Write-Host 'Installing workspace dependencies...'
        npm install
        if ($LASTEXITCODE -ne 0) { throw 'npm install failed.' }
    }
    if (!(Test-Path 'apps/api/dist/index.js')) {
        Write-Host 'Building TypeScript production workspaces...'
        npm run build
        if ($LASTEXITCODE -ne 0) { throw 'TypeScript build failed.' }
    }
    if ($ImportLegacy) {
        Write-Host 'Importing legacy SQLite database (read-only copy)...'
        npm run import:legacy
        if ($LASTEXITCODE -ne 0) { throw 'Legacy SQLite import failed.' }
    }

    $desktopExe = 'apps/desktop/target/release/goofy-desktop.exe'
    if (Get-Command cargo -ErrorAction SilentlyContinue) {
        if (!(Test-Path $desktopExe)) {
            Write-Host 'Building Rust desktop supervisor...'
            Push-Location 'apps/desktop'
            try {
                cargo build --release 2>$null
                if ($LASTEXITCODE -ne 0) {
                    cargo +stable-x86_64-pc-windows-gnu build --release
                }
                if ($LASTEXITCODE -ne 0) { throw 'Rust desktop supervisor build failed.' }
            } finally {
                Pop-Location
            }
        }
        $desktopArgs = @('--port', $Port)
        if ($NoBrowser) { $desktopArgs += '--no-browser' }
        & $desktopExe @desktopArgs
        exit $LASTEXITCODE
    }

    $env:APP_MODE = 'local'
    $env:PORT = "$Port"
    $env:HOST = '127.0.0.1'
    if (!$NoBrowser) {
        Start-Process "http://127.0.0.1:$Port/"
    }
    node apps/api/dist/index.js
} finally {
    Pop-Location
}
