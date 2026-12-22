#Requires -Version 5.1
#Requires -Modules Hyper-V
<#
.SYNOPSIS
    Removes a build VM and its work folder.

.DESCRIPTION
    Removes the VM only if its files are in the work folder, so a VM of the same name that something
    else made is left alone.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[A-Za-z0-9-]{1,15}$')]
    [string] $Name,

    # The build's own folder, always called "work", so a mistaken path is refused.
    [Parameter(Mandatory)]
    [ValidateScript({ (Split-Path -Leaf $_) -eq 'work' -and (Split-Path -Parent $_) })]
    [string] $WorkFolder
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$vm = Get-VM -Name $Name -ErrorAction SilentlyContinue
if ($vm -and -not $vm.Path.StartsWith($WorkFolder, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "$Name is in $($vm.Path), not $WorkFolder`: leaving it alone."
}
if ($vm -and $PSCmdlet.ShouldProcess($Name, 'Turn off and remove the VM')) {
    if ($vm.State -ne 'Off') {
        Stop-VM -VM $vm -TurnOff -Force
    }
    Remove-VM -VM $vm -Force
}
if ((Test-Path -LiteralPath $WorkFolder) -and $PSCmdlet.ShouldProcess($WorkFolder, 'Delete the work folder')) {
    Remove-Item -Recurse -Force -LiteralPath $WorkFolder
}
