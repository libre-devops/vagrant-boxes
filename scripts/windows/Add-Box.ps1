#Requires -Version 5.1
<#
.SYNOPSIS
    Adds a box built from this repository to Vagrant on this machine, with its name and version.

.DESCRIPTION
    `vagrant box add file.box` gives every box version 0. This writes a catalogue for the box file,
    so Vagrant records the real version and can hold more than one at a time. It never removes
    another version, which a linked clone may still depend on.

.PARAMETER BoxFile
    The .box file, with its .sha256 beside it. A path into WSL (\\wsl.localhost\...) works too.

.PARAMETER CatalogueFile
    Where to write the catalogue.

.EXAMPLE
    .\Add-Box.ps1 -BoxFile C:\boxes\almalinux-9-1.0.0-hyperv-amd64.box -Name libre-devops/almalinux-9 -Version 1.0.0 -CatalogueFile C:\boxes\almalinux-9.json
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Leaf })]
    [string] $BoxFile,

    [Parameter(Mandatory)]
    [ValidatePattern('^[a-z0-9-]+/[a-z0-9.-]+$')]
    [string] $Name,

    [Parameter(Mandatory)]
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string] $Version,

    [Parameter(Mandatory)]
    [string] $CatalogueFile,

    # Replace the same version if it is already there. Vagrant refuses while a linked clone uses it.
    [switch] $Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$file = (Resolve-Path -LiteralPath $BoxFile).ProviderPath
# file:///C:/folder/file, or file:////server/share/file for a network path, which WSL's is.
$url = 'file://' + $(if ($file.StartsWith('\\')) { '' } else { '/' }) + $file.Replace('\', '/')
$checksum = ((Get-Content -Raw -LiteralPath "$file.sha256") -split '\s+')[0]
$catalogue = [ordered]@{
    name     = $Name
    versions = @(
        [ordered]@{
            version   = $Version
            providers = @(
                [ordered]@{
                    name                 = 'hyperv'
                    url                  = $url
                    checksum_type        = 'sha256'
                    checksum             = $checksum
                    architecture         = 'amd64'
                    default_architecture = $true
                }
            )
        }
    )
}
if (-not $PSCmdlet.ShouldProcess("$Name $Version", 'Add to Vagrant')) {
    return
}
[System.IO.File]::WriteAllText($CatalogueFile, ($catalogue | ConvertTo-Json -Depth 6))

$arguments = @('box', 'add', '--provider', 'hyperv', '--box-version', $Version)
if ($Force) {
    $arguments += '--force'
}
& vagrant @arguments $CatalogueFile
if ($LASTEXITCODE -ne 0) {
    throw "vagrant box add failed ($LASTEXITCODE)."
}
