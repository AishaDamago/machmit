<#
.SYNOPSIS
    Developer setup for Windows: code and TEST the Task-API locally.
    Deploying and running "for real" happens only in the Ubuntu VM (pipeline after the push).

.DESCRIPTION
    Installs only what is missing - per user, no admin rights, no Docker:
      - VS Code + extensions (Python, Ruff, YAML, GitHub Actions)   - skipped if already there
      - uv  -> Python 3.13 and all project libraries
      - MariaDB 11.4 (official Windows ZIP) as a normal background program on 127.0.0.1:3307
    Program, database files and logs: %LOCALAPPDATA%\task-api-native
    Passwords: project file .env (created once, never overwritten, ignored by git)

    Actions (default: Start):

      .\scripts\windows\task-api-native.ps1 Setup    install what is missing, create database + user, uv sync,
                                                     write VS Code settings (.vscode, not committed)
      .\scripts\windows\task-api-native.ps1 Db       start MariaDB only and show the connection data
      .\scripts\windows\task-api-native.ps1 Start    Setup if needed, start MariaDB, run the API (Ctrl+C stops the API)
      .\scripts\windows\task-api-native.ps1 Test     ruff + all tests against the local MariaDB (like the pipeline)
      .\scripts\windows\task-api-native.ps1 Status   MariaDB running? API healthy?
      .\scripts\windows\task-api-native.ps1 Stop     stop MariaDB (data is kept)
      .\scripts\windows\task-api-native.ps1 Reset    stop MariaDB and DELETE all local database data

    How the API finds MariaDB:
      The API reads DB_HOST, DB_PORT, DB_NAME, DB_USERNAME, DB_PASSWORD from the environment.
      - "Start" sets them automatically.
      - In VS Code (F5 / Run and Debug "Task-API (lokal, MariaDB)") they come from .vscode\task-api.env,
        which Setup writes. MariaDB must be running first: run "Db" (or "Start") once after each Windows restart.

    Options:
      -Port 8080       port of the API          (http://localhost:8080/docs)
      -DbPort 3307     port of MariaDB          (3307 so it does not clash with an installed MySQL/MariaDB)
      -SkipVSCode      do not check/install VS Code
      -OpenBrowser     open the API documentation in the browser after the start

.NOTES
    Windows PowerShell 5.1 and PowerShell 7. Plain ASCII on purpose.
    If scripts are blocked:  Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet("Setup", "Db", "Start", "Test", "Status", "Stop", "Reset")]
    [string]$Action = "Start",
    [int]$Port = 8080,
    [int]$DbPort = 3307,
    [string]$MariaDbSeries = "11.4",
    [switch]$SkipVSCode,
    [switch]$OpenBrowser
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.IO.Compression.FileSystem

$Base     = Join-Path $env:LOCALAPPDATA "task-api-native"
$DbHome   = Join-Path $Base "mariadb"          # program files of MariaDB
$DataDir  = Join-Path $Base "data"             # database files
$LogDir   = Join-Path $Base "logs"
$PidFile  = Join-Path $Base "mariadbd.pid"
$TestDb   = "taskdb_test"

function Step($text) { Write-Host "`n==> $text" -ForegroundColor Cyan }
function Ok($text)   { Write-Host "    OK  $text" -ForegroundColor Green }
function Warn($text) { Write-Host "    !!  $text" -ForegroundColor Yellow }
function Fail($text) { Write-Host "    XX  $text" -ForegroundColor Red; exit 1 }

# Runs a program and returns its exit code without aborting the script.
# (Windows PowerShell 5.1 would otherwise stop on the first line the program writes to stderr.)
function Invoke-Quiet {
    param([string]$Exe, [string[]]$Arguments)
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try { & $Exe @Arguments 2>&1 | Out-Null; return $LASTEXITCODE }
    catch { return 1 }
    finally { $ErrorActionPreference = $previous }
}

# Runs a program, shows its output and stops the script if it fails.
function Invoke-Checked {
    param([string]$Exe, [string[]]$Arguments)
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try { & $Exe @Arguments; $code = $LASTEXITCODE }
    finally { $ErrorActionPreference = $previous }
    if ($code -ne 0) { Fail "'$(Split-Path $Exe -Leaf) $($Arguments -join ' ')' failed (exit code $code)." }
}

function Test-Command($name) { return [bool](Get-Command $name -ErrorAction SilentlyContinue) }

# ------------------------------------------------------------------ project folder
function Find-ProjectRoot {
    $dir = $PSScriptRoot
    while ($dir) {
        if (Test-Path (Join-Path $dir "pyproject.toml")) { return $dir }
        $parent = Split-Path $dir -Parent
        if ($parent -eq $dir) { break }
        $dir = $parent
    }
    Fail "Project folder not found (pyproject.toml). Keep this script inside the project, e.g. scripts\windows\."
}
$Root = Find-ProjectRoot
Set-Location $Root

# ------------------------------------------------------------------ .env with passwords
function New-Secret {
    $bytes = New-Object byte[] 24
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($bytes); $rng.Dispose()
    return -join ($bytes | ForEach-Object { $_.ToString("x2") })
}

function Get-Settings {
    $path = Join-Path $Root ".env"
    $utf8NoBom = New-Object Text.UTF8Encoding($false)
    $values = @{}
    if (Test-Path $path) {
        foreach ($line in [IO.File]::ReadAllLines($path)) {
            if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$') { $values[$Matches[1]] = $Matches[2] }
        }
    }
    $changed = $false
    if (-not $values["DB_NAME"])     { $values["DB_NAME"] = "taskdb"; $changed = $true }
    if (-not $values["DB_USERNAME"]) { $values["DB_USERNAME"] = "taskapp"; $changed = $true }
    foreach ($key in "DB_PASSWORD", "DB_ROOT_PASSWORD") {
        if (-not $values[$key] -or $values[$key] -match "CHANGE_ME") {
            if (Test-Path (Join-Path $DataDir "my.ini")) {
                Fail ".env has no $key, but a database already exists. Run '.\scripts\windows\task-api-native.ps1 Reset' (deletes the local data) or restore the old .env."
            }
            $values[$key] = New-Secret; $changed = $true
        }
    }
    if ($changed) {
        $lines = @(
            "# Local passwords - created by scripts/windows. Never commit this file.",
            "DB_NAME=$($values['DB_NAME'])",
            "DB_USERNAME=$($values['DB_USERNAME'])",
            "DB_PASSWORD=$($values['DB_PASSWORD'])",
            "DB_ROOT_PASSWORD=$($values['DB_ROOT_PASSWORD'])",
            "APP_PORT=$Port"
        )
        [IO.File]::WriteAllText($path, (($lines -join "`n") + "`n"), $utf8NoBom)
        Ok ".env written with random passwords"
    }
    return $values
}

# ------------------------------------------------------------------ uv
function Ensure-Uv {
    $uvHome = Join-Path $env:USERPROFILE ".local\bin"
    if ((-not (Test-Command "uv")) -and (Test-Path (Join-Path $uvHome "uv.exe"))) { $env:Path = "$uvHome;$env:Path" }
    if (Test-Command "uv") { Ok ("uv " + ((& uv --version) -replace '^uv ', '')); return }
    Step "Installing uv (no admin rights needed)"
    Invoke-RestMethod https://astral.sh/uv/install.ps1 | Invoke-Expression
    $env:Path = "$uvHome;$env:Path"
    if (-not (Test-Command "uv")) { Fail "uv was installed but is not found - open a new PowerShell window and run the script again." }
    Ok ("uv " + ((& uv --version) -replace '^uv ', '') + " installed")
}

# ------------------------------------------------------------------ MariaDB (portable ZIP)
function Get-DbExe($name) { return (Join-Path $DbHome "bin\$name.exe") }

function Ensure-MariaDbInstalled {
    if (Test-Path (Get-DbExe "mariadbd")) {
        $version = (& (Get-DbExe "mariadbd") --version) -replace '^.*Ver\s+', '' -replace '\s.*$', ''
        Ok "MariaDB $version (in $DbHome)"
        return
    }
    Step "Downloading MariaDB $MariaDbSeries for Windows (ZIP, ~100 MB, no installation, no admin)"
    $info = Invoke-RestMethod -Uri "https://downloads.mariadb.org/rest-api/mariadb/$MariaDbSeries/latest/"
    $release = $info.releases.PSObject.Properties | Select-Object -First 1
    $file = $release.Value.files | Where-Object { $_.file_name -like "*-winx64.zip" } | Select-Object -First 1
    if (-not $file) { Fail "No Windows ZIP found for MariaDB $MariaDbSeries." }
    $url = $file.file_download_url -replace '^http://', 'https://'
    New-Item -ItemType Directory -Force -Path $Base | Out-Null
    $zip = Join-Path $Base $file.file_name
    Write-Host "    $url"
    Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
    $hash = (Get-FileHash -Path $zip -Algorithm SHA256).Hash
    if ($file.checksum.sha256sum -and ($hash -ne $file.checksum.sha256sum.ToUpper())) {
        Remove-Item -Force $zip
        Fail "Checksum of the MariaDB download does not match - please run the script again."
    }
    Ok "Download checked (SHA256)"
    $unpack = Join-Path $Base "unpack"
    if (Test-Path $unpack) { Remove-Item -Recurse -Force $unpack }
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $unpack)
    $inner = Get-ChildItem -Path $unpack -Directory | Select-Object -First 1
    if (Test-Path $DbHome) { Remove-Item -Recurse -Force $DbHome }
    Move-Item -Path $inner.FullName -Destination $DbHome
    Remove-Item -Recurse -Force $unpack, $zip
    Ok "MariaDB $($release.Name) unpacked to $DbHome"
}

function Test-DbRunning($settings) {
    if (-not (Test-Path (Get-DbExe "mariadb-admin"))) { return $false }
    $code = Invoke-Quiet (Get-DbExe "mariadb-admin") @("--user=root", "--password=$($settings['DB_ROOT_PASSWORD'])",
        "--host=127.0.0.1", "--port=$DbPort", "--connect-timeout=2", "ping")
    return ($code -eq 0)
}

function Ensure-DataDir($settings) {
    if (Test-Path (Join-Path $DataDir "my.ini")) { return }
    Step "Creating the database files in $DataDir"
    New-Item -ItemType Directory -Force -Path $Base, $LogDir | Out-Null
    Invoke-Checked (Get-DbExe "mariadb-install-db") @("--datadir=$DataDir", "--port=$DbPort", "--password=$($settings['DB_ROOT_PASSWORD'])")
    Ok "Database files created"
}

function Start-Db($settings) {
    if (Test-DbRunning $settings) { Ok "MariaDB is running on 127.0.0.1:$DbPort"; return }
    $busy = Get-NetTCPConnection -State Listen -LocalPort $DbPort -ErrorAction SilentlyContinue
    if ($busy) { Fail "Port $DbPort is used by another program. Use -DbPort 3308 (and always the same port afterwards)." }
    Step "Starting MariaDB (background process, only on 127.0.0.1:$DbPort)"
    New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
    $proc = Start-Process -FilePath (Get-DbExe "mariadbd") -WindowStyle Hidden -PassThru `
        -ArgumentList @("--defaults-file=`"$(Join-Path $DataDir 'my.ini')`"", "--port=$DbPort", "--bind-address=127.0.0.1",
                        "--log-error=`"$(Join-Path $LogDir 'mariadb.err')`"")
    Set-Content -Path $PidFile -Value $proc.Id -Encoding ASCII
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Seconds 1
        if (Test-DbRunning $settings) { Ok "MariaDB is running (PID $($proc.Id))"; return }
        if ($proc.HasExited) { break }
    }
    $log = Join-Path $LogDir "mariadb.err"
    if (Test-Path $log) { Get-Content $log -Tail 20 }
    Fail "MariaDB did not start - see the log above ($log)."
}

function Stop-Db($settings) {
    if (-not (Test-Path (Get-DbExe "mariadb-admin"))) { Ok "MariaDB is not installed"; return }
    if (Test-DbRunning $settings) {
        $null = Invoke-Quiet (Get-DbExe "mariadb-admin") @("--user=root", "--password=$($settings['DB_ROOT_PASSWORD'])",
            "--host=127.0.0.1", "--port=$DbPort", "shutdown")
        Start-Sleep -Seconds 2
    }
    Stop-DbProcesses
    if (Test-Path $PidFile) { Remove-Item -Force $PidFile }
    Ok "MariaDB stopped (data is kept)"
}

# All mariadbd processes started from OUR MariaDB folder - also ones without a PID file
# (other port, lost PID file, shutdown still in progress).
function Get-DbProcesses {
    $exe = Get-DbExe "mariadbd"
    return @(Get-Process -Name "mariadbd" -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -and ($_.Path -ieq $exe) })
}

# Waits up to 30 s for a clean shutdown, then ends the processes the hard way.
function Stop-DbProcesses {
    for ($i = 0; $i -lt 30 -and (Get-DbProcesses).Count -gt 0; $i++) { Start-Sleep -Seconds 1 }
    foreach ($p in Get-DbProcesses) {
        Warn "MariaDB (PID $($p.Id)) did not stop by itself - ending it"
        Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
        $null = $p.WaitForExit(10000)
    }
}

function Ensure-DbUser($settings) {
    $user = $settings["DB_USERNAME"]; $pw = $settings["DB_PASSWORD"]; $db = $settings["DB_NAME"]
    $sql = @(
        "CREATE DATABASE IF NOT EXISTS ``$db`` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;",
        "CREATE DATABASE IF NOT EXISTS ``$TestDb`` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
    )
    foreach ($h in "localhost", "127.0.0.1") {
        $sql += "CREATE USER IF NOT EXISTS '$user'@'$h' IDENTIFIED BY '$pw';"
        $sql += "ALTER USER '$user'@'$h' IDENTIFIED BY '$pw';"
        $sql += "GRANT ALL PRIVILEGES ON ``$db``.* TO '$user'@'$h';"
        $sql += "GRANT ALL PRIVILEGES ON ``$TestDb``.* TO '$user'@'$h';"
    }
    $sql += "FLUSH PRIVILEGES;"
    Invoke-Checked (Get-DbExe "mariadb") @("--user=root", "--password=$($settings['DB_ROOT_PASSWORD'])",
        "--host=127.0.0.1", "--port=$DbPort", "--execute=$($sql -join ' ')")
    Ok "Databases '$db' and '$TestDb', user '$user' ready"
}

function Set-AppEnvironment($settings) {
    foreach ($key in "DB_NAME", "DB_USERNAME", "DB_PASSWORD") {
        if (-not ($settings -is [hashtable]) -or -not $settings[$key]) { Fail "Internal error: $key is empty - please report this." }
    }
    $env:DB_HOST     = "127.0.0.1"
    $env:DB_PORT     = "$DbPort"
    $env:DB_NAME     = $settings["DB_NAME"]
    $env:DB_USERNAME = $settings["DB_USERNAME"]
    $env:DB_PASSWORD = $settings["DB_PASSWORD"]
    $env:PORT        = "$Port"
}

# ------------------------------------------------------------------ VS Code (only if missing)
$VsCodeExtensions = @("ms-python.python", "ms-python.debugpy", "charliermarsh.ruff",
                      "redhat.vscode-yaml", "github.vscode-github-actions")

function Find-VsCodeCli {
    $cmd = Get-Command "code" -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($candidate in @(
        (Join-Path $env:LOCALAPPDATA "Programs\Microsoft VS Code\bin\code.cmd"),
        (Join-Path $env:ProgramFiles "Microsoft VS Code\bin\code.cmd"))) {
        if (Test-Path $candidate) { return $candidate }
    }
    return $null
}

function Ensure-VsCode {
    if ($SkipVSCode) { Ok "VS Code check skipped (-SkipVSCode)"; return }
    $code = Find-VsCodeCli
    if ($code) {
        Ok "VS Code already installed"
    } else {
        Step "Installing VS Code (user installation, no admin rights)"
        $done = $false
        if (Test-Command "winget") {
            $null = Invoke-Quiet "winget" @("install", "--exact", "--id", "Microsoft.VisualStudioCode", "--scope", "user",
                                            "--silent", "--accept-package-agreements", "--accept-source-agreements")
            $done = [bool](Find-VsCodeCli)
        }
        if (-not $done) {
            $setup = Join-Path $env:TEMP "VSCodeUserSetup.exe"
            Invoke-WebRequest -Uri "https://update.code.visualstudio.com/latest/win32-x64-user/stable" -OutFile $setup -UseBasicParsing
            $p = Start-Process -FilePath $setup -ArgumentList "/VERYSILENT", "/NORESTART", "/MERGETASKS=!runcode,addtopath" -Wait -PassThru
            Remove-Item -Force $setup -ErrorAction SilentlyContinue
            if ($p.ExitCode -ne 0) { Warn "VS Code installer returned $($p.ExitCode)." }
        }
        $code = Find-VsCodeCli
        if (-not $code) { Warn "VS Code could not be installed automatically - please install it from https://code.visualstudio.com and run Setup again."; return }
        Ok "VS Code installed"
    }
    $installed = @()
    $previous = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    try { $installed = @(& $code --list-extensions 2>$null) } finally { $ErrorActionPreference = $previous }
    $missing = $VsCodeExtensions | Where-Object { $installed -notcontains $_ }
    if (-not $missing) { Ok "VS Code extensions already installed"; return }
    foreach ($ext in $missing) {
        if ((Invoke-Quiet $code @("--install-extension", $ext)) -eq 0) { Ok "VS Code extension $ext" }
        else { Warn "Extension $ext could not be installed - install it later in VS Code (Extensions view)" }
    }
}

# Writes .vscode\task-api.env, launch.json and settings.json so that F5 / the test view in VS Code
# find the local MariaDB. .vscode\ is in .gitignore - nothing of this is committed.
function Write-VsCodeConfig($settings) {
    $dir = Join-Path $Root ".vscode"
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $utf8NoBom = New-Object Text.UTF8Encoding($false)
    $envLines = @(
        "# Written by scripts\windows\task-api-native.ps1 - local only, not committed.",
        "DB_HOST=127.0.0.1",
        "DB_PORT=$DbPort",
        "DB_NAME=$($settings['DB_NAME'])",
        "DB_USERNAME=$($settings['DB_USERNAME'])",
        "DB_PASSWORD=$($settings['DB_PASSWORD'])",
        "PORT=$Port",
        "TEST_DB_HOST=127.0.0.1",
        "TEST_DB_PORT=$DbPort",
        "TEST_DB_NAME=$TestDb",
        "TEST_DB_USERNAME=$($settings['DB_USERNAME'])",
        "TEST_DB_PASSWORD=$($settings['DB_PASSWORD'])"
    )
    [IO.File]::WriteAllText((Join-Path $dir "task-api.env"), (($envLines -join "`n") + "`n"), $utf8NoBom)

    $launch = Join-Path $dir "launch.json"
    if (-not (Test-Path $launch)) {
        $json = @'
{
  "version": "0.2.0",
  "configurations": [
    {
      "name": "Task-API (lokal, MariaDB)",
      "type": "debugpy",
      "request": "launch",
      "module": "task_api",
      "envFile": "${workspaceFolder}/.vscode/task-api.env",
      "justMyCode": true
    }
  ]
}
'@
        [IO.File]::WriteAllText($launch, $json, $utf8NoBom)
    }
    $vsSettings = Join-Path $dir "settings.json"
    if (-not (Test-Path $vsSettings)) {
        $json = @'
{
  "python.defaultInterpreterPath": "${workspaceFolder}\\.venv\\Scripts\\python.exe",
  "python.envFile": "${workspaceFolder}/.vscode/task-api.env",
  "python.testing.pytestEnabled": true,
  "python.testing.unittestEnabled": false,
  "[python]": { "editor.defaultFormatter": "charliermarsh.ruff", "editor.formatOnSave": true }
}
'@
        [IO.File]::WriteAllText($vsSettings, $json, $utf8NoBom)
    }
    Ok "VS Code configured: F5 'Task-API (lokal, MariaDB)', tests in the Testing view (.vscode\, not committed)"
}

function Show-DbInfo($settings) {
    Write-Host ""
    Write-Host "    MariaDB is running - connection data (also in .vscode\task-api.env):" -ForegroundColor Green
    Write-Host "      DB_HOST=127.0.0.1  DB_PORT=$DbPort  DB_NAME=$($settings['DB_NAME'])  DB_USERNAME=$($settings['DB_USERNAME'])" -ForegroundColor Green
    Write-Host "      DB_PASSWORD = see .env" -ForegroundColor Green
    Write-Host "    MariaDB keeps running in the background until you run 'Stop' or restart Windows." -ForegroundColor Gray
    Write-Host "    After a Windows restart:  .\scripts\windows\task-api-native.ps1 Db" -ForegroundColor Gray
}

function Invoke-Setup {
    Step "Checking tools - only missing ones are installed"
    Ensure-VsCode
    Ensure-Uv
    Ensure-MariaDbInstalled
    $settings = Get-Settings
    Ensure-DataDir $settings
    Start-Db $settings
    Ensure-DbUser $settings
    Step "Python 3.13 and project libraries (uv sync)"
    # --inexact keeps pip: uv venvs have no pip, but the VS Code Python extension runs
    # "python -m pip list" to show packages ("Error refreshing packages" otherwise).
    Invoke-Checked "uv" @("sync", "--inexact")
    $venvPython = Join-Path $Root ".venv\Scripts\python.exe"
    if ((Invoke-Quiet $venvPython @("-m", "pip", "--version")) -ne 0) {
        Invoke-Checked "uv" @("pip", "install", "--quiet", "--python", $venvPython, "pip")
        Ok "pip added to .venv (for the VS Code package view)"
    }
    Write-VsCodeConfig $settings
    Ok "Setup complete"
    # Deliberately returns nothing: programs called above (mariadb-install-db, winget, ...) may
    # print to stdout, and PowerShell would mix that text into a return value. Callers read the
    # settings afterwards with Get-Settings.
}

# ------------------------------------------------------------------ actions
switch ($Action) {

    "Setup" {
        Invoke-Setup | Out-Host
        Show-DbInfo (Get-Settings)
        Write-Host "`n    Next:  .\scripts\windows\task-api-native.ps1 Start -OpenBrowser   or in VS Code: F5" -ForegroundColor Gray
    }

    "Db" {
        Ensure-MariaDbInstalled
        $settings = Get-Settings
        Ensure-DataDir $settings
        Start-Db $settings
        Ensure-DbUser $settings
        Write-VsCodeConfig $settings
        Show-DbInfo $settings
    }

    "Start" {
        Invoke-Setup | Out-Host
        $settings = Get-Settings
        $busy = Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue
        if ($busy) { Fail "Port $Port is already in use (API already running? Docker stack?). Use -Port 8081." }
        Set-AppEnvironment $settings
        Step "Starting the API (Ctrl+C stops it - MariaDB keeps running)"
        Write-Host "    API:            http://localhost:$Port/api/tasks" -ForegroundColor Green
        Write-Host "    Documentation:  http://localhost:$Port/docs" -ForegroundColor Green
        Write-Host "    Health:         http://localhost:$Port/api/health" -ForegroundColor Green
        Write-Host "    (If Windows asks about the firewall for python: 'Cancel' is fine - localhost works anyway.)" -ForegroundColor Gray
        if ($OpenBrowser) {
            Start-Job -ScriptBlock { param($u) Start-Sleep -Seconds 6; Start-Process $u } -ArgumentList "http://localhost:$Port/docs" | Out-Null
        }
        Write-Host ""
        & uv run python -m task_api
    }

    "Test" {
        Invoke-Setup | Out-Host
        $settings = Get-Settings
        $env:TEST_DB_HOST     = "127.0.0.1"
        $env:TEST_DB_PORT     = "$DbPort"
        $env:TEST_DB_NAME     = $TestDb
        $env:TEST_DB_USERNAME = $settings["DB_USERNAME"]
        $env:TEST_DB_PASSWORD = $settings["DB_PASSWORD"]
        Step "Code style (ruff)"
        Invoke-Checked "uv" @("run", "ruff", "check", ".")
        Invoke-Checked "uv" @("run", "ruff", "format", "--check", ".")
        Step "Tests (pytest) - integration tests use the local MariaDB, database '$TestDb'"
        Invoke-Checked "uv" @("run", "pytest")
        Ok "All checks green"
    }

    "Status" {
        $settings = Get-Settings
        if (Test-Path (Get-DbExe "mariadbd")) { Ok "MariaDB installed in $DbHome" } else { Warn "MariaDB not installed yet (run Setup)" }
        if (Test-DbRunning $settings) {
            Ok "MariaDB running on 127.0.0.1:$DbPort"
            $login = Invoke-Quiet (Get-DbExe "mariadb") @("--user=$($settings['DB_USERNAME'])",
                "--password=$($settings['DB_PASSWORD'])", "--host=127.0.0.1", "--port=$DbPort",
                "--execute=SELECT 1", $settings["DB_NAME"])
            if ($login -eq 0) { Ok "Login '$($settings['DB_USERNAME'])' with the password from .env works" }
            else { Warn "Login '$($settings['DB_USERNAME'])' with the password from .env FAILS - run: .\scripts\windows\task-api-native.ps1 Db" }
        } else { Warn "MariaDB not running (or DB_ROOT_PASSWORD in .env does not match)" }
        $other = Get-NetTCPConnection -State Listen -LocalPort 3306 -ErrorAction SilentlyContinue
        if ($other) {
            $name = (Get-Process -Id $other[0].OwningProcess -ErrorAction SilentlyContinue).ProcessName
            Warn "Another database listens on port 3306 ($name). Programs started WITHOUT the script's settings connect there."
        }
        try {
            $health = Invoke-RestMethod -Uri "http://localhost:$Port/api/health" -TimeoutSec 3
            Ok "API: status $($health.status), database $($health.database)"
        } catch { Warn "API not reachable on http://localhost:$Port" }
    }

    "Stop" {
        $settings = Get-Settings
        Stop-Db $settings
    }

    "Reset" {
        Warn "This deletes ALL local Task-API data ($DataDir)."
        $answer = Read-Host "    Type YES to continue"
        if ($answer -ne "YES") { Ok "Cancelled - nothing deleted."; return }
        if (Test-Path (Join-Path $Root ".env")) { $settings = Get-Settings; Stop-Db $settings }
        Stop-DbProcesses
        if ((Get-Location).Path -like "$Base*") { Set-Location $Root }
        for ($try = 1; (Test-Path $DataDir) -and $try -le 5; $try++) {
            try { Remove-Item -Recurse -Force $DataDir -ErrorAction Stop }
            catch { Start-Sleep -Seconds 2 }
        }
        if (Test-Path $DataDir) {
            Fail ("Could not delete $DataDir - another program still uses it. Close File Explorer windows, " +
                "terminals and editors (VS Code, HeidiSQL, DBeaver) that point into this folder or are " +
                "connected to the database, then run Reset again. If it persists: restart Windows, then Reset.")
        }
        Ok "Database files deleted. The next Setup/Start creates a fresh database with the passwords from .env."
    }
}
