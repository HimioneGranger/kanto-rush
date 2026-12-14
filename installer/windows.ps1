# Windows PowerShell 5.1. Setup-Windows.cmd opens this in the checkout root.
$ErrorActionPreference = 'Stop'
$setupArgs = $args

function Find-Python {
    $candidates = @('py', 'python', 'python3', "$env:LOCALAPPDATA\Programs\Python\Python314\python.exe",
                    "$env:ProgramFiles\Python314\python.exe")
    foreach ($candidate in $candidates) {
        $cmd = Get-Command $candidate -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (!$cmd) { continue }
        $options = @()
        if ($candidate -eq 'py') { $options = @('-3') }
        & $cmd.Source @options -c "import sys, venv, ensurepip; sys.exit(sys.version_info < (3, 11))"
        if ($LASTEXITCODE -eq 0) {
            return @{ Exe = $cmd.Source; Options = $options }
        }
    }
}

function Install-Dependency($id) {
    if (!(Get-Command winget -CommandType Application -ErrorAction SilentlyContinue)) {
        throw "Install Microsoft's App Installer to enable WinGet, or install $id manually, then rerun Setup."
    }
    Write-Host "Installing $id using WinGet."
    & winget install --id $id --exact --source winget --accept-source-agreements --accept-package-agreements
    if ($LASTEXITCODE -ne 0) { throw "WinGet could not install $id. Complete the installation, then rerun Setup." }
    $newPath = @([Environment]::GetEnvironmentVariable('Path', 'User'),
                 [Environment]::GetEnvironmentVariable('Path', 'Machine'))
    $env:Path = ($newPath + $env:Path) -join ';'
}

try {
    if (!(Get-ChildItem -LiteralPath 'ROMs' -File -Force | Where-Object Extension -eq '.gba' | Select-Object -First 1)) {
        throw "Copy your unzipped FireRed and Red Rescue Team .gba files into $(Get-Location)\ROMs, then run Setup again."
    }
    if (!(Get-Command git -CommandType Application -ErrorAction SilentlyContinue)) {
        Install-Dependency 'Git.Git'
        if (!(Get-Command git -CommandType Application -ErrorAction SilentlyContinue)) {
            throw 'Open a new terminal after installing Git, then rerun Setup.'
        }
    }
    $python = Find-Python
    if (!$python) {
        Install-Dependency 'Python.Python.3.14'
        $python = Find-Python
        if (!$python) { throw 'Python 3.11+ with venv is required. Open a new terminal and rerun Setup.' }
    }
    $exe = $python.Exe
    $options = $python.Options
    & $exe @options -m installer.bootstrap @setupArgs
    exit $LASTEXITCODE
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
