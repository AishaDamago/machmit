<#
.SYNOPSIS
    Runs the Task-API on Windows - with Docker Desktop, without a Linux VM.

.DESCRIPTION
    Actions (default: Start):

      .\scripts\windows\task-api.ps1 Start    API + MariaDB with Docker Compose (like course day 4)
      .\scripts\windows\task-api.ps1 Dev      only MariaDB in Docker, API runs with uv on Windows
                                              (for development; Ctrl+C stops the API)
      .\scripts\windows\task-api.ps1 Test     uv sync, ruff and all tests (like the pipeline)
      .\scripts\windows\task-api.ps1 Status   what is running, is the API healthy?
      .\scripts\windows\task-api.ps1 Logs     follow the API log (Ctrl+C ends)
      .\scripts\windows\task-api.ps1 Stop     stop everything - the data is kept
      .\scripts\windows\task-api.ps1 Reset    stop everything and DELETE the database data

    Options:
      -Port 8080          port for the API on this PC (Start and Dev)
      -DbPort 3307        port for MariaDB on this PC (only Dev)
      -NoInstall          do NOT install missing tools, only report them
      -OpenBrowser        opens http://localhost:<Port>/docs after the start

    Why Docker? The database (MariaDB) always runs in a container - in Start also the API
    itself (exactly the image that later runs in Kubernetes), and the integration tests
    start their own throw-away MariaDB in Docker. So Docker Desktop is needed for every action.

    Missing tools are installed automatically:
      - uv (and through uv: Python 3.13)      no admin rights needed
      - WSL 2 + Docker Desktop                 asks for admin rights (UAC), then a RESTART
                                               of Windows is needed - run the script again afterwards
    Not needed: Python, Git, any Linux knowledge.

    Not covered on Windows: Minikube/Kubernetes deploy, Ansible and the deploy job of the
    pipeline - they need Linux (course VM or WSL).

.NOTES
    Windows PowerShell 5.1 and PowerShell 7. Plain ASCII on purpose.
    If scripts are blocked:  Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet("Start", "Dev", "Test", "Status", "Logs", "Stop", "Reset")]
    [string]$Action = "Start",
    [int]$Port = 8080,
    [int]$DbPort = 3307,
    [switch]$NoInstall,
    [switch]$OpenBrowser
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$DevDbContainer = "task-api-dev-db"
$DevDbVolume    = "task-api-dev-data"
$MariaDbImage   = "mariadb:11.4"

function Step($text) { Write-Host "`n==> $text" -ForegroundColor Cyan }
function Ok($text)   { Write-Host "    OK  $text" -ForegroundColor Green }
function Warn($text) { Write-Host "    !!  $text" -ForegroundColor Yellow }
function Fail($text) { Write-Host "    XX  $text" -ForegroundColor Red; exit 1 }

# Runs a program and stops the script if it fails (native programs do not throw on their own).
function Invoke-Checked {
    param([string]$Exe, [string[]]$Arguments)
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { Fail "'$Exe $($Arguments -join ' ')' failed (exit code $LASTEXITCODE)." }
}

# Runs a program silently and returns its exit code. Important for Windows PowerShell 5.1:
# there, redirecting a program's error output while $ErrorActionPreference = "Stop" turns the
# first error line into a script-ending exception. So we switch to "Continue" just for this call.
function Invoke-Quiet {
    param([string]$Exe, [string[]]$Arguments)
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & $Exe @Arguments 2>&1 | Out-Null
        return $LASTEXITCODE
    } catch {
        return 1
    } finally {
        $ErrorActionPreference = $previous
    }
}

function Test-Command($name) { return [bool](Get-Command $name -ErrorAction SilentlyContinue) }

# ------------------------------------------------------------------ project folder
function Find-ProjectRoot {
    $dir = $PSScriptRoot
    while ($dir) {
        if ((Test-Path (Join-Path $dir "pyproject.toml")) -and (Test-Path (Join-Path $dir "compose.yaml"))) { return $dir }
        $parent = Split-Path $dir -Parent
        if ($parent -eq $dir) { break }
        $dir = $parent
    }
    Fail "Project folder not found (pyproject.toml + compose.yaml). Keep this script inside the project."
}
$Root = Find-ProjectRoot
Set-Location $Root

# ------------------------------------------------------------------ tools
function Test-IsAdmin {
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Runs a command line in an elevated PowerShell (shows the UAC prompt) and waits for it.
function Invoke-Elevated([string]$commandLine) {
    if (Test-IsAdmin) {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $commandLine
        return $LASTEXITCODE
    }
    $proc = Start-Process powershell.exe -Verb RunAs -Wait -PassThru `
        -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", $commandLine)
    return $proc.ExitCode
}

function Ensure-Uv {
    $uvHome = Join-Path $env:USERPROFILE ".local\bin"
    if ((-not (Test-Command "uv")) -and (Test-Path (Join-Path $uvHome "uv.exe"))) { $env:Path = "$uvHome;$env:Path" }
    if (Test-Command "uv") { Ok ("uv " + ((& uv --version) -replace '^uv ', '')); return }
    if ($NoInstall) { Fail "uv is missing. Install: powershell -ExecutionPolicy ByPass -c ""irm https://astral.sh/uv/install.ps1 | iex""" }
    Step "uv is missing - installing it (no admin rights needed)"
    Invoke-RestMethod https://astral.sh/uv/install.ps1 | Invoke-Expression
    $env:Path = "$uvHome;$env:Path"
    if (-not (Test-Command "uv")) { Fail "uv was installed but is not found yet - open a new PowerShell window and run the script again." }
    Ok ("uv " + ((& uv --version) -replace '^uv ', '') + " installed")
}

function Test-WslReady {
    if (-not (Test-Command "wsl")) { return $false }
    return ((Invoke-Quiet "wsl.exe" @("--status")) -eq 0)
}

function Install-DockerDesktop {
    if ($NoInstall) { Fail "Docker Desktop is missing: https://www.docker.com/products/docker-desktop/" }

    Write-Host ""
    Warn "Docker Desktop is missing. It is installed now - this needs admin rights (a UAC prompt"
    Warn "appears) and afterwards a RESTART of Windows. Licence: free for personal use, education"
    Warn "and small companies (< 250 employees and < 10 million USD revenue)."
    $answer = Read-Host "    Install WSL 2 and Docker Desktop now? (Y/n)"
    if ($answer -match '^(n|no|nein)$') { Fail "Cancelled. Install Docker Desktop yourself and run the script again." }

    $needsRestart = $false
    if (-not (Test-WslReady)) {
        Step "Installing WSL 2 (needed by Docker Desktop)"
        $code = Invoke-Elevated "wsl.exe --install --no-distribution"
        if ($code -ne 0) { Warn "wsl --install returned $code - Docker Desktop will try to enable WSL itself." }
        $needsRestart = $true
    } else { Ok "WSL 2 available" }

    Step "Installing Docker Desktop (download ~600 MB, a few minutes)"
    if (Test-Command "winget") {
        & winget install --exact --id Docker.DockerDesktop --source winget --accept-package-agreements --accept-source-agreements
        $code = $LASTEXITCODE
    } else {
        $installer = Join-Path $env:TEMP "DockerDesktopInstaller.exe"
        Start-BitsTransfer -Source "https://desktop.docker.com/win/main/amd64/Docker%20Desktop%20Installer.exe" -Destination $installer
        $code = Invoke-Elevated "& '$installer' install --quiet --accept-license --backend=wsl-2"
    }
    if ($code -ne 0 -and -not (Test-Path (Join-Path $env:ProgramFiles "Docker\Docker\Docker Desktop.exe"))) {
        Fail "Docker Desktop installation failed (exit code $code). Install it by hand: https://www.docker.com/products/docker-desktop/"
    }
    Ok "Docker Desktop installed"
    $needsRestart = $true

    if ($needsRestart) {
        Write-Host ""
        Write-Host "    >>> Please RESTART Windows now. <<<" -ForegroundColor Yellow
        Write-Host "    After the restart: start 'Docker Desktop' once from the Start menu, accept the terms," -ForegroundColor Yellow
        Write-Host "    wait for 'Engine running', then run this script again - it continues from there." -ForegroundColor Yellow
        exit 0
    }
}

function Ensure-Docker {
    $dockerCli = Join-Path $env:ProgramFiles "Docker\Docker\resources\bin"
    if ((-not (Test-Command "docker")) -and (Test-Path (Join-Path $dockerCli "docker.exe"))) { $env:Path = "$dockerCli;$env:Path" }
    $desktop = Join-Path $env:ProgramFiles "Docker\Docker\Docker Desktop.exe"
    if (-not (Test-Command "docker") -and -not (Test-Path $desktop)) { Install-DockerDesktop }

    if ((Invoke-Quiet "docker" @("info")) -ne 0) {
        if (Test-Path $desktop) {
            Warn "Docker is not running - starting Docker Desktop and waiting up to 3 minutes ..."
            Warn "(first start: accept the terms in the Docker Desktop window)"
            Start-Process $desktop
            for ($i = 0; $i -lt 90; $i++) {
                Start-Sleep -Seconds 2
                if ((Invoke-Quiet "docker" @("info")) -eq 0) { break }
            }
        }
        if ((Invoke-Quiet "docker" @("info")) -ne 0) {
            if (-not (Test-WslReady)) { Fail "Docker cannot start because WSL 2 is not ready. Run 'wsl --install --no-distribution' as admin, restart Windows, then try again." }
            Fail "Docker Desktop is installed but not running. Start it, wait for 'Engine running', then try again."
        }
    }
    $previous = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    $os = (& docker info --format "{{.OSType}}" 2>$null) | Select-Object -Last 1
    $ErrorActionPreference = $previous
    if ($os -ne "linux") { Fail "Docker runs Windows containers. In the Docker Desktop tray menu choose 'Switch to Linux containers...'." }
    if ((Invoke-Quiet "docker" @("compose", "version")) -ne 0) { Fail "'docker compose' is missing - update Docker Desktop." }
    Ok ("Docker " + (& docker version --format "{{.Server.Version}}") + " (Linux containers), Docker Compose")
}

# ------------------------------------------------------------------ .env with passwords
function New-Secret {
    $bytes = New-Object byte[] 24
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($bytes)
    $rng.Dispose()
    return -join ($bytes | ForEach-Object { $_.ToString("x2") })
}

function Read-DotEnv {
    $values = @{}
    foreach ($line in [IO.File]::ReadAllLines((Join-Path $Root ".env"))) {
        if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$') { $values[$Matches[1]] = $Matches[2] }
    }
    return $values
}

function Ensure-DotEnv {
    $path = Join-Path $Root ".env"
    $utf8NoBom = New-Object Text.UTF8Encoding($false)
    if (Test-Path $path) {
        $text = [IO.File]::ReadAllText($path)
        if ($text -notmatch "CHANGE_ME") {
            # Never overwrite: the database volume only knows the passwords from its first start.
            $text = $text -replace "`r`n", "`n"
            if ($text -match '(?m)^APP_PORT=') { $text = $text -replace '(?m)^APP_PORT=.*$', "APP_PORT=$Port" } else { $text = $text.TrimEnd("`n") + "`nAPP_PORT=$Port`n" }
            [IO.File]::WriteAllText($path, $text, $utf8NoBom)
            Ok ".env exists - passwords kept (APP_PORT=$Port)"
            return
        }
        Warn ".env still contains CHANGE_ME placeholders - writing random passwords."
    }
    $lines = @(
        "# Created by scripts/windows/task-api.ps1 - local demo only, never commit this file.",
        "DB_NAME=taskdb",
        "DB_USERNAME=taskapp",
        "DB_PASSWORD=$(New-Secret)",
        "DB_ROOT_PASSWORD=$(New-Secret)",
        "APP_PORT=$Port"
    )
    # LF line endings: Docker Compose reads the file like on Linux.
    [IO.File]::WriteAllText($path, (($lines -join "`n") + "`n"), $utf8NoBom)
    Ok ".env created with random passwords"
}

function Wait-Health([int]$apiPort, [int]$seconds = 120) {
    $url = "http://localhost:$apiPort/api/health"
    for ($i = 0; $i -lt ($seconds / 2); $i++) {
        try {
            $health = Invoke-RestMethod -Uri $url -TimeoutSec 3
            if ($health.status -eq "UP") { return $health }
        } catch { }
        Start-Sleep -Seconds 2
    }
    return $null
}

function Show-Urls([int]$apiPort) {
    Write-Host ""
    Write-Host "    API:            http://localhost:$apiPort/api/tasks" -ForegroundColor Green
    Write-Host "    Documentation:  http://localhost:$apiPort/docs" -ForegroundColor Green
    Write-Host "    Health:         http://localhost:$apiPort/api/health" -ForegroundColor Green
    if ($OpenBrowser) { Start-Process "http://localhost:$apiPort/docs" }
}

function Test-PortFree([int]$p) {
    $listener = Get-NetTCPConnection -State Listen -LocalPort $p -ErrorAction SilentlyContinue
    return -not $listener
}

# ------------------------------------------------------------------ actions
switch ($Action) {

    "Start" {
        Step "Checking tools"
        Ensure-Docker
        Step "Preparing .env"
        Ensure-DotEnv
        Step "Building and starting API + MariaDB (first time: a few minutes)"
        Invoke-Checked "docker" @("compose", "up", "--detach", "--build", "--wait")
        $health = Wait-Health $Port
        if (-not $health) { & docker compose logs --tail 40 task-api; Fail "API did not become healthy - see the log above." }
        Ok "API is UP, database $($health.database)"
        Show-Urls $Port
        Write-Host "`n    Stop with:  .\scripts\windows\task-api.ps1 Stop" -ForegroundColor Gray
    }

    "Dev" {
        Step "Checking tools"
        Ensure-Docker
        Ensure-Uv
        Step "Preparing .env"
        Ensure-DotEnv
        $envValues = Read-DotEnv
        if (-not (Test-PortFree $Port)) { Fail "Port $Port is in use (Compose stack running? Then: .\scripts\windows\task-api.ps1 Stop) - or use -Port 8081." }

        Step "Starting MariaDB in Docker (container $DevDbContainer, port $DbPort)"
        $exists = (& docker ps -a --filter "name=^$DevDbContainer$" --format "{{.Names}}")
        if (-not $exists) {
            if (-not (Test-PortFree $DbPort)) { Fail "Port $DbPort is in use (local MariaDB/MySQL?) - use -DbPort 3308." }
            Invoke-Checked "docker" @("run", "--detach", "--name", $DevDbContainer,
                "-e", "MARIADB_DATABASE=$($envValues['DB_NAME'])",
                "-e", "MARIADB_USER=$($envValues['DB_USERNAME'])",
                "-e", "MARIADB_PASSWORD=$($envValues['DB_PASSWORD'])",
                "-e", "MARIADB_ROOT_PASSWORD=$($envValues['DB_ROOT_PASSWORD'])",
                "-v", "${DevDbVolume}:/var/lib/mysql",
                "-p", "127.0.0.1:${DbPort}:3306",
                $MariaDbImage) | Out-Null
        } else {
            & docker start $DevDbContainer | Out-Null
            $DbPort = [int](((& docker port $DevDbContainer 3306) -split ":")[-1])
        }
        $ready = $false
        for ($i = 0; $i -lt 60; $i++) {
            if ((Invoke-Quiet "docker" @("exec", $DevDbContainer, "healthcheck.sh", "--connect", "--innodb_initialized")) -eq 0) { $ready = $true; break }
            Start-Sleep -Seconds 2
        }
        if (-not $ready) { & docker logs --tail 30 $DevDbContainer; Fail "MariaDB did not start - see the log above." }
        Ok "MariaDB ready on 127.0.0.1:$DbPort"

        Step "Installing Python 3.13 and dependencies (uv sync)"
        Invoke-Checked "uv" @("sync")

        Step "Starting the API with uv (Ctrl+C stops it; MariaDB keeps running)"
        $env:DB_HOST     = "127.0.0.1"
        $env:DB_PORT     = "$DbPort"
        $env:DB_NAME     = $envValues["DB_NAME"]
        $env:DB_USERNAME = $envValues["DB_USERNAME"]
        $env:DB_PASSWORD = $envValues["DB_PASSWORD"]
        $env:PORT        = "$Port"
        Show-Urls $Port
        Write-Host ""
        & uv run python -m task_api
    }

    "Test" {
        Step "Checking tools"
        Ensure-Uv
        Ensure-Docker
        Ok "Integration tests will start their own MariaDB in Docker"

        Step "uv sync (exact versions from uv.lock)"
        Invoke-Checked "uv" @("sync", "--frozen")
        Step "Code style (ruff)"
        Invoke-Checked "uv" @("run", "ruff", "check", ".")
        Invoke-Checked "uv" @("run", "ruff", "format", "--check", ".")
        Step "Tests (pytest)"
        Invoke-Checked "uv" @("run", "pytest")
        Ok "All checks green"
    }

    "Status" {
        Ensure-Docker
        Step "Compose stack"
        & docker compose ps
        Step "Dev database"
        & docker ps -a --filter "name=^$DevDbContainer$" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
        Step "API health on port $Port"
        try {
            $health = Invoke-RestMethod -Uri "http://localhost:$Port/api/health" -TimeoutSec 3
            Ok "status $($health.status), database $($health.database)"
        } catch { Warn "no answer on http://localhost:$Port/api/health" }
    }

    "Logs" {
        Ensure-Docker
        & docker compose logs --follow --tail 50 task-api
    }

    "Stop" {
        Ensure-Docker
        Step "Stopping the Compose stack (data is kept)"
        & docker compose down
        Step "Stopping the dev database (data is kept)"
        $null = Invoke-Quiet "docker" @("rm", "-f", $DevDbContainer)
        Ok "Stopped. Start again with: .\scripts\windows\task-api.ps1 Start   (or Dev)"
    }

    "Reset" {
        Ensure-Docker
        Warn "This deletes ALL tasks in the local databases (Compose volume and dev volume)."
        $answer = Read-Host "    Type YES to continue"
        if ($answer -ne "YES") { Ok "Cancelled - nothing deleted."; return }
        & docker compose down --volumes
        $null = Invoke-Quiet "docker" @("rm", "-f", $DevDbContainer)
        $null = Invoke-Quiet "docker" @("volume", "rm", $DevDbVolume)
        Ok "Deleted. The .env file was kept - a new database will use the same passwords."
    }
}
