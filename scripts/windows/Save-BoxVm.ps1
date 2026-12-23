#Requires -Version 5.1
#Requires -Modules Hyper-V
<#
.SYNOPSIS
    Packs a generalised Windows VM as a Vagrant box, then removes the VM.

.DESCRIPTION
    Waits for Sysprep to shut the VM down, compacts its disk and packs it with the box's other files,
    which scripts/boxes.py wrote to -BoxFolder. The disk is moved into the box folder rather than
    exported, so a build never holds two copies of it besides the box itself.

    scripts/build-windows.sh runs this; it is not meant to be run by hand.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[A-Za-z0-9-]{1,15}$')]
    [string] $Name,

    [Parameter(Mandatory)]
    [ValidateScript({ Test-Path -LiteralPath (Join-Path $_ 'metadata.json') })]
    [string] $BoxFolder,

    [Parameter(Mandatory)]
    [string] $DiskName,

    [Parameter(Mandatory)]
    [string] $BoxFile,

    [ValidateRange(1, 120)]
    [int] $WaitMinutes = 30
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$deadline = (Get-Date).AddMinutes($WaitMinutes)
while ((Get-VM -Name $Name).State -ne 'Off') {
    if ((Get-Date) -gt $deadline) {
        throw "$Name did not shut down within $WaitMinutes minutes. Sysprep's log is C:\Windows\System32\Sysprep\Panther\setupact.log in the VM."
    }
    Start-Sleep -Seconds 10
}
if (-not $PSCmdlet.ShouldProcess($Name, 'Pack as a Vagrant box and remove the VM')) {
    return
}

$disk = (Get-VMHardDiskDrive -VMName $Name).Path
Remove-VM -Name $Name -Force
$target = Join-Path $BoxFolder "Virtual Hard Disks\$DiskName"
Move-Item -LiteralPath $disk -Destination $target
Optimize-VHD -Path $target -Mode Full
Write-Output ('The disk is {0:N1} GB' -f ((Get-Item -LiteralPath $target).Length / 1GB))

# Not compressed: the box never leaves this machine, and packing takes a minute rather than ten.
& "$env:SystemRoot\System32\tar.exe" -cf $BoxFile -C $BoxFolder .
if ($LASTEXITCODE -ne 0) {
    throw "tar failed ($LASTEXITCODE)."
}
$hash = (Get-FileHash -LiteralPath $BoxFile -Algorithm SHA256).Hash.ToLowerInvariant()
[System.IO.File]::WriteAllText("$BoxFile.sha256", "$hash  $(Split-Path -Leaf $BoxFile)`n")
Remove-Item -Recurse -Force -LiteralPath $BoxFolder
Write-Output ('Packed {0}, {1:N1} GB' -f $BoxFile, ((Get-Item -LiteralPath $BoxFile).Length / 1GB))
