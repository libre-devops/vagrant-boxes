#Requires -Version 5.1
#Requires -Modules Hyper-V
<#
.SYNOPSIS
    Installs Windows on a new Hyper-V VM, unattended, ready for Ansible to configure.

.DESCRIPTION
    Generation 2 with Secure Boot, on the Default Switch. It has no virtual TPM, which would add
    Hyper-V's guardian certificates to the host, so the answer file tells Setup not to check for one.
    Waits through PowerShell Direct until the first sign-in has opened WinRM, then prints the VM's
    address as the last line.

    scripts/build-windows.sh runs this; it is not meant to be run by hand.

.EXAMPLE
    .\New-BoxVm.ps1 -Name ldo-build-w11 -IsoPath C:\ISOs\Win11.iso -AnswerFile .\autounattend.xml -WorkFolder C:\box-build
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[A-Za-z0-9-]{1,15}$')]
    [string] $Name,

    [Parameter(Mandatory)]
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Leaf })]
    [string] $IsoPath,

    [Parameter(Mandatory)]
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Leaf })]
    [string] $AnswerFile,

    [Parameter(Mandatory)]
    [string] $WorkFolder,

    [string] $Edition = 'Windows 11 Pro',

    # Microsoft's published generic key for Windows 11 Pro. It chooses the edition and does not activate.
    [string] $ProductKey = 'VK7JG-NPHTM-C97JM-9MPGT-3V66T',

    [string] $SwitchName = 'Default Switch',

    [ValidateRange(2, 64)]
    [int] $Processors = 8,

    [ValidateRange(4, 256)]
    [int] $MemoryGB = 8,

    [ValidateRange(64, 2048)]
    [int] $DiskGB = 100,

    [ValidateRange(10, 240)]
    [int] $WaitMinutes = 90
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Write-Step {
    param([Parameter(Mandatory)][string] $Text)
    Write-Output ('[{0:HH:mm:ss}] {1}' -f (Get-Date), $Text)
}

# Writes a folder to an ISO with Windows' own IMAPI2, so nothing has to be installed.
function Export-FolderToIso {
    param(
        [Parameter(Mandatory)][string] $Folder,
        [Parameter(Mandatory)][string] $Path,
        [Parameter(Mandatory)][string] $Label
    )
    if (-not ('BoxIsoWriter' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Runtime.InteropServices.ComTypes;
public static class BoxIsoWriter {
    public static void Write(object image, string path, int blockSize, int blocks) {
        IStream stream = (IStream)image;
        byte[] buffer = new byte[blockSize];
        using (FileStream file = File.Create(path)) {
            for (int block = 0; block < blocks; block++) {
                stream.Read(buffer, blockSize, IntPtr.Zero);
                file.Write(buffer, 0, blockSize);
            }
        }
    }
}
'@
    }
    $image = New-Object -ComObject IMAPI2FS.MsftFileSystemImage
    $image.FileSystemsToCreate = 3   # ISO 9660 and Joliet
    $image.VolumeName = $Label
    $image.Root.AddTree($Folder, $false)
    $result = $image.CreateResultImage()
    [BoxIsoWriter]::Write($result.ImageStream, $Path, $result.BlockSize, $result.TotalBlocks)
}

# Presses Enter for "Press any key to boot from CD or DVD", for a few seconds only: a key that
# reaches Setup once it shows presses its Cancel button.
function Send-EnterKey {
    param(
        [Parameter(Mandatory)][string] $VMName,
        [Parameter(Mandatory)][int] $Seconds
    )
    $id = (Get-VM -Name $VMName).Id.ToString()
    $keyboard = Get-CimInstance -Namespace root\virtualization\v2 -ClassName Msvm_Keyboard |
        Where-Object { $_.SystemName -eq $id }
    for ($press = 0; $press -lt $Seconds * 2; $press++) {
        if ($keyboard) {
            Invoke-CimMethod -InputObject $keyboard -MethodName TypeKey -Arguments @{ keyCode = [uint32] 13 } | Out-Null
        }
        Start-Sleep -Milliseconds 500
    }
}

if (Get-VM -Name $Name -ErrorAction SilentlyContinue) {
    throw "A VM called $Name is already here. Remove it first."
}
if (-not $PSCmdlet.ShouldProcess($Name, 'Install Windows on a new VM')) {
    return
}

$answerFolder = Join-Path $WorkFolder 'answer'
$answerIso = Join-Path $WorkFolder 'answer.iso'
$disk = Join-Path $WorkFolder "$Name.vhdx"
New-Item -ItemType Directory -Force -Path $answerFolder | Out-Null
$answer = Get-Content -Raw -LiteralPath $AnswerFile
$answer = $answer.Replace('{{ComputerName}}', $Name).Replace('{{Edition}}', $Edition).Replace('{{ProductKey}}', $ProductKey)
Set-Content -Path (Join-Path $answerFolder 'autounattend.xml') -Value $answer -Encoding UTF8
Export-FolderToIso -Folder $answerFolder -Path $answerIso -Label 'ANSWER'

Write-Step "Making the VM: $Processors processors, $MemoryGB GB, a $DiskGB GB disk"
New-VHD -Path $disk -SizeBytes ($DiskGB * 1GB) -Dynamic -BlockSizeBytes 1MB | Out-Null
$vm = @{
    Name               = $Name
    Generation         = 2
    MemoryStartupBytes = $MemoryGB * 1GB
    VHDPath            = $disk
    SwitchName         = $SwitchName
    Path               = $WorkFolder
}
New-VM @vm | Out-Null
Set-VM -Name $Name -ProcessorCount $Processors -StaticMemory -AutomaticCheckpointsEnabled $false -CheckpointType Disabled
Set-VMFirmware -VMName $Name -EnableSecureBoot On -SecureBootTemplate MicrosoftWindows
Add-VMDvdDrive -VMName $Name -Path $IsoPath
Add-VMDvdDrive -VMName $Name -Path $answerIso
Set-VMFirmware -VMName $Name -FirstBootDevice (Get-VMDvdDrive -VMName $Name | Where-Object { $_.Path -eq $IsoPath })

Write-Step 'Starting it, and pressing a key to boot from the DVD'
Start-VM -Name $Name
Send-EnterKey -VMName $Name -Seconds 8

Write-Step "Installing Windows; waiting up to $WaitMinutes minutes for its first sign-in"
$credential = [pscredential]::new('vagrant', (ConvertTo-SecureString 'vagrant' -AsPlainText -Force))
$deadline = (Get-Date).AddMinutes($WaitMinutes)
$ready = $false
while (-not $ready -and (Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 20
    try {
        $ready = Invoke-Command -VMName $Name -Credential $credential -ScriptBlock {
            Test-Path C:\Windows\Temp\box-installed.txt
        }
    }
    catch {
        # Still installing: keep waiting.
        Write-Verbose $_.Exception.Message
    }
}
if (-not $ready) {
    throw "$Name was not ready within $WaitMinutes minutes. Its console (vmconnect) shows where it stopped."
}

Write-Step 'Installed. Taking the DVDs out'
Get-VMDvdDrive -VMName $Name | Remove-VMDvdDrive
Remove-Item -Recurse -Force -Path $answerFolder, $answerIso

$address = (Get-VMNetworkAdapter -VMName $Name).IPAddresses | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' } | Select-Object -First 1
if (-not $address) {
    throw "$Name has no IPv4 address on $SwitchName."
}
Write-Output "ADDRESS=$address"
