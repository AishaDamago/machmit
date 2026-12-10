<#
.SYNOPSIS
    Creates an Ubuntu 22.04 VM for the DevOps course in Hyper-V - like "Quick Create",
    but with a 127 GB disk, 4 vCPUs and 8 GB RAM.

.DESCRIPTION
    Two ways to use it:

    A) Fully automatic (recommended):
         .\New-KursVM.ps1 -VMName devops-vm-07
       1. reads the image list used by Hyper-V Quick Create,
       2. downloads the Ubuntu 22.04 image (VHDX) and unpacks it,
       3. expands the disk to 127 GB,
       4. creates the VM (Generation 2, Secure Boot for Linux, 4 vCPU, 8 GB, enhanced session),
       5. starts it and opens the console window.

    B) VM already created with the Quick Create dialog? Then only adjust it:
         .\New-KursVM.ps1 -VMName "Ubuntu 22.04 LTS" -AdjustOnly
       Expands the existing disk to 127 GB and sets CPU, RAM and checkpoints.

    Afterwards, inside the VM: finish the first-run setup (language, user), then run
    kurs-tools-installieren.sh. It also grows the partition to the full 127 GB.

.NOTES
    Run in PowerShell **as Administrator**. If scripts are blocked:
        Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
    Written for Windows PowerShell 5.1 (the PowerShell built into Windows 10/11).
    Also runs in PowerShell 7. The file is plain ASCII on purpose, so 5.1 reads it correctly.
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [string]$VMName = "devops-vm",
    [string]$DiskGB = "127",          # size in GB: 127, "127GB" and "127 GB" all work
    [int]$CPU = 4,
    [string]$RamGB = "8",             # RAM in GB: 8, "8GB" and "8 GB" all work
    [string]$Switch = "Default Switch",
    [string]$StoragePath = "",          # folder for the VM files; empty = Hyper-V default folder
    [string]$UbuntuVersion = "22.04",
    [string]$ImageSource = "",          # optional: your own .vhdx or .zip instead of downloading
    [switch]$AdjustOnly
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"   # makes Invoke-WebRequest much faster

# Windows PowerShell 5.1 may still default to TLS 1.0 - Microsoft and GitHub require TLS 1.2.
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

# Unpacking with .NET is faster than Expand-Archive in 5.1 and handles multi-GB files reliably.
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Step($text) { Write-Host "`n==> $text" -ForegroundColor Cyan }
function Ok($text)   { Write-Host "    OK  $text" -ForegroundColor Green }
function Warn($text) { Write-Host "    !!  $text" -ForegroundColor Yellow }

# ------------------------------------------------------------------ checks
Step "Checking prerequisites"
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw "Please start PowerShell as Administrator."
}
if (-not (Get-Command Get-VM -ErrorAction SilentlyContinue)) {
    throw "Hyper-V PowerShell module missing. Enable the Windows feature 'Hyper-V' including 'Hyper-V Module for Windows PowerShell'."
}
Ok "Running as Administrator, Hyper-V module available"

if (-not (Get-VMSwitch -Name $Switch -ErrorAction SilentlyContinue)) {
    $available = (Get-VMSwitch).Name -join ", "
    throw "Virtual switch '$Switch' not found. Available: $available. Use -Switch '<name>'."
}
Ok "Switch '$Switch'"

# Sizes: accept 127 / "127GB" / "127 GB" / byte values, and turn them into whole gigabytes.
function ConvertTo-WholeGB([string]$value, [string]$name) {
    $clean = ($value -replace '(?i)\s*gb\s*$', '').Trim() -replace ',', '.'
    $number = 0.0
    if (-not [double]::TryParse($clean, [Globalization.NumberStyles]::Float,
                                [Globalization.CultureInfo]::InvariantCulture, [ref]$number) -or $number -le 0) {
        throw "-$name '$value' is not a valid size. Example: -$name 127"
    }
    if ($number -ge 1GB) { $number = $number / 1GB }   # someone passed bytes (e.g. 127GB without quotes)
    return [int][math]::Ceiling($number)
}
$DiskGB = ConvertTo-WholeGB $DiskGB "DiskGB"
$RamGB  = ConvertTo-WholeGB $RamGB  "RamGB"
$diskBytes = [UInt64]$DiskGB * [UInt64]1GB
$ramBytes  = [UInt64]$RamGB  * [UInt64]1GB
if ($RamGB % 2) { $RamGB += 1; $ramBytes = [UInt64]$RamGB * [UInt64]1GB }   # Hyper-V wants RAM in multiples of 2 MB; whole even GB is safest

# ------------------------------------------------------------------ mode B: adjust an existing VM
if ($AdjustOnly) {
    Step "Adjusting existing VM '$VMName'"
    $vm = Get-VM -Name $VMName
    if ($vm.State -ne "Off") {
        Warn "VM is running - shutting it down."
        Stop-VM -Name $VMName -Force
    }
    if (Get-VMSnapshot -VMName $VMName) {
        throw "The VM has checkpoints. Delete them in Hyper-V Manager first and wait until merging has finished."
    }
    $hdd = Get-VMHardDiskDrive -VMName $VMName | Select-Object -First 1
    $vhd = Get-VHD -Path $hdd.Path
    if ($vhd.Size -lt $diskBytes) {
        Resize-VHD -Path $hdd.Path -SizeBytes $diskBytes
        Ok "Disk expanded to $DiskGB GB: $($hdd.Path)"
    } else {
        Ok ("Disk already has {0} GB" -f [math]::Round($vhd.Size / 1GB))
    }
    Set-VMProcessor -VMName $VMName -Count $CPU
    Set-VMMemory -VMName $VMName -DynamicMemoryEnabled $false -StartupBytes $ramBytes
    Set-VM -Name $VMName -AutomaticCheckpointsEnabled $false -CheckpointType Standard
    Ok "$CPU vCPU, $RamGB GB RAM (static), automatic checkpoints off"
    Start-VM -Name $VMName
    Start-Process vmconnect.exe -ArgumentList "localhost", "`"$VMName`""
    Step "Done. Inside Ubuntu, now run kurs-tools-installieren.sh (it also grows the partition)."
    return
}

# ------------------------------------------------------------------ mode A: create a new VM
if (Get-VM -Name $VMName -ErrorAction SilentlyContinue) {
    throw "A VM named '$VMName' already exists. Choose another name (-VMName) or use -AdjustOnly."
}
if (-not $StoragePath) { $StoragePath = (Get-VMHost).VirtualHardDiskPath }
$vmFolder = Join-Path $StoragePath $VMName
New-Item -ItemType Directory -Force -Path $vmFolder | Out-Null
$targetVhdx = Join-Path $vmFolder "$VMName.vhdx"
if (Test-Path $targetVhdx) { throw "File already exists: $targetVhdx" }

$driveLetter = $vmFolder.Substring(0, 1)
$freeBytes = (Get-PSDrive -Name $driveLetter).Free
if ($freeBytes -lt 40GB) {
    Warn ("Only {0} GB free on drive {1}: - the VHDX can grow up to {2} GB." -f [math]::Round($freeBytes / 1GB), $driveLetter, $DiskGB)
}

if ($ImageSource) {
    Step "Using your own image: $ImageSource"
    $source = $ImageSource
} else {
    Step "Looking for Ubuntu $UbuntuVersion in the Quick Create gallery"
    # The same image lists that the Quick Create dialog uses.
    $galleries = @(
        "https://go.microsoft.com/fwlink/?linkid=851584",
        "https://go.microsoft.com/fwlink/?linkid=2084707"
    )
    $image = $null
    foreach ($gallery in $galleries) {
        try {
            $json = Invoke-RestMethod -Uri $gallery -UseBasicParsing
            $image = $json.images |
                Where-Object { $_.name -match "Ubuntu" -and $_.name -match [regex]::Escape($UbuntuVersion) } |
                Select-Object -First 1
            if ($image) { break }
        } catch {
            Warn "Could not read gallery $gallery : $($_.Exception.Message)"
        }
    }
    if (-not $image) {
        $msg  = "No Ubuntu $UbuntuVersion image found in the Quick Create gallery. "
        $msg += "Alternative: create the VM with the Quick Create dialog, then run "
        $msg += ".\New-KursVM.ps1 -VMName '<name>' -AdjustOnly - or pass -ImageSource <file>."
        throw $msg
    }
    Ok "Found: $($image.name) ($($image.version))"

    $uri = $image.disk.uri
    $fileName = [IO.Path]::GetFileName(([Uri]$uri).AbsolutePath)
    $downloadFile = Join-Path $vmFolder $fileName
    Step "Downloading (several GB, may take 10-30 minutes)"
    Write-Host "    $uri"
    try {
        Start-BitsTransfer -Source $uri -Destination $downloadFile -DisplayName "Ubuntu $UbuntuVersion"
    } catch {
        Warn "BITS download failed ($($_.Exception.Message)) - trying Invoke-WebRequest instead."
        Invoke-WebRequest -Uri $uri -OutFile $downloadFile -UseBasicParsing
    }
    Ok "Saved: $downloadFile"

    if ($image.disk.hash) {
        $expected = (($image.disk.hash -split ":")[-1]).ToUpper()
        $actual = (Get-FileHash -Path $downloadFile -Algorithm SHA256).Hash
        if ($actual -ne $expected) {
            throw "Checksum does not match - the download is damaged. Delete $downloadFile and run the script again."
        }
        Ok "SHA256 checksum matches"
    }
    $source = $downloadFile
}

if ($source -like "*.zip") {
    Step "Unpacking"
    $unpackFolder = Join-Path $vmFolder "unpacked"
    if (Test-Path $unpackFolder) { Remove-Item -Recurse -Force $unpackFolder }
    [IO.Compression.ZipFile]::ExtractToDirectory($source, $unpackFolder)
    $vhdxFile = Get-ChildItem -Path $unpackFolder -Recurse -Include *.vhdx | Select-Object -First 1
    if (-not $vhdxFile) { throw "The archive contains no .vhdx file." }
    Move-Item -Path $vhdxFile.FullName -Destination $targetVhdx
    Remove-Item -Recurse -Force $unpackFolder
    if (-not $ImageSource) { Remove-Item -Force $source }
} else {
    Copy-Item -Path $source -Destination $targetVhdx
}
Ok "Disk: $targetVhdx"

Step "Expanding disk to $DiskGB GB"
Resize-VHD -Path $targetVhdx -SizeBytes $diskBytes
Ok "$DiskGB GB (dynamic - on Windows it only uses the space that is really filled)"

Step "Creating the VM"
New-VM -Name $VMName -Generation 2 -MemoryStartupBytes $ramBytes -VHDPath $targetVhdx -SwitchName $Switch -Path $StoragePath | Out-Null
Set-VMProcessor -VMName $VMName -Count $CPU
Set-VMMemory -VMName $VMName -DynamicMemoryEnabled $false
Set-VMFirmware -VMName $VMName -EnableSecureBoot On -SecureBootTemplate "MicrosoftUEFICertificateAuthority"
Set-VM -Name $VMName -AutomaticCheckpointsEnabled $false -CheckpointType Standard -AutomaticStopAction ShutDown
try {
    # Enhanced session (copy/paste, resolution) - needs Windows 10 1803 or newer.
    Set-VM -Name $VMName -EnhancedSessionTransportType HvSocket
} catch {
    Warn "Enhanced session could not be enabled on this Windows version - the VM works anyway."
}
Get-VMIntegrationService -VMName $VMName |
    Where-Object { $_.Name -match "Guest Service|Gastdienst" } |
    Enable-VMIntegrationService
Ok "Generation 2, Secure Boot (Linux template), $CPU vCPU, $RamGB GB RAM, enhanced session, no automatic checkpoints"

Step "Starting"
Start-VM -Name $VMName
Start-Process vmconnect.exe -ArgumentList "localhost", "`"$VMName`""

Write-Host ""
Write-Host "Done. Next steps:" -ForegroundColor Green
Write-Host "  1. In the VM window, finish the first-run setup (language, keyboard, user 'devops', password)." -ForegroundColor Green
Write-Host "     This is normal with Quick Create - Ubuntu is preinstalled and only gets configured." -ForegroundColor Green
Write-Host "  2. After logging in, open a terminal (Ctrl+Alt+T) and run:" -ForegroundColor Green
Write-Host "       bash kurs-tools-installieren.sh --sudo-ohne-passwort" -ForegroundColor Green
Write-Host "  3. Log out and back in so the 'docker' group takes effect." -ForegroundColor Green
