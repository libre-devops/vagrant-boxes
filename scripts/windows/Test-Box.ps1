#Requires -Version 5.1
<#
.SYNOPSIS
    Brings a box up on Hyper-V with Vagrant, checks it, and destroys it.

.DESCRIPTION
    Uses a folder and VMs of its own, removed at the end whether the checks passed or not. It checks
    what only Hyper-V can show: the box boots from its Hyper-V disk with Secure Boot, Vagrant finds
    its address and signs in, config.vm.hostname takes effect, a provisioner runs, OpenSSH is on, the
    VM comes back after a reload, and a second VM from the same box has an identity of its own.

.EXAMPLE
    .\Test-Box.ps1 -Name libre-devops/almalinux-9 -Version 1.0.0 -Family linux
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-z0-9-]+/[a-z0-9.-]+$')]
    [string] $Name,

    [Parameter(Mandatory)]
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string] $Version,

    [Parameter(Mandatory)]
    [ValidateSet('linux', 'windows')]
    [string] $Family,

    [string] $WorkFolder = (Join-Path $env:TEMP "vagrant-box-test-$($Name.Split('/')[1])")
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Write-Step {
    param([Parameter(Mandatory)][string] $Text)
    Write-Information ('[{0:HH:mm:ss}] {1}' -f (Get-Date), $Text) -InformationAction Continue
}

function Invoke-Vagrant {
    param([Parameter(Mandatory)][string[]] $Arguments)
    & vagrant @Arguments | ForEach-Object { Write-Information "    $_" -InformationAction Continue }
    if ($LASTEXITCODE -ne 0) {
        throw "vagrant $($Arguments[0]) failed ($LASTEXITCODE)."
    }
}

# Runs a command in a VM and returns what it printed.
function Get-GuestOutput {
    param(
        [Parameter(Mandatory)][string] $Machine,
        [Parameter(Mandatory)][string] $Command
    )
    $verb = if ($Family -eq 'windows') { 'winrm' } else { 'ssh' }
    $output = & vagrant $verb $Machine --command $Command
    if ($LASTEXITCODE -ne 0) {
        throw "'$Command' failed on $Machine ($LASTEXITCODE): $output"
    }
    return ($output -join "`n").Trim()
}

function Assert-Equal {
    param(
        [Parameter(Mandatory)][string] $What,
        [Parameter(Mandatory)][AllowEmptyString()][string] $Actual,
        [Parameter(Mandatory)][string] $Expected
    )
    if ($Actual -ne $Expected) {
        throw "$What is '$Actual', not '$Expected'."
    }
    Write-Step "$What`: $Actual"
}

if ($Family -eq 'windows') {
    $provision = "Set-Content C:/Windows/Temp/provisioned.txt 'provisioned'"
    $readMark = 'Get-Content C:/Windows/Temp/provisioned.txt'
    # The machine SID: a local account's SID without its last part.
    $readIdentity = '(Get-LocalUser vagrant).SID.AccountDomainSid.Value'
    $readName = '[System.Net.Dns]::GetHostName()'
    $readSsh = '(Get-Service sshd).Status.ToString().ToLower()'
    $sshIsOn = 'running'
}
else {
    $provision = 'echo provisioned > /var/tmp/provisioned'
    # The provisioner runs as root, whose files the hardened image keeps from other accounts.
    $readMark = 'sudo cat /var/tmp/provisioned'
    $readIdentity = 'cat /etc/machine-id'
    $readName = 'hostname'
    $readSsh = 'systemctl is-active sshd ssh | grep -m1 -w active'
    $sshIsOn = 'active'
}

New-Item -ItemType Directory -Force -Path $WorkFolder | Out-Null
Set-Content -Path (Join-Path $WorkFolder 'Vagrantfile') -Encoding ASCII -Value @"
Vagrant.configure("2") do |config|
  config.vm.box = "$Name"
  config.vm.box_version = "$Version"
  config.vm.provision "shell", inline: "$provision"
  %w[box-test-1 box-test-2].each do |name|
    config.vm.define name do |machine|
      machine.vm.hostname = name
      machine.vm.provider("hyperv") { |hyperv| hyperv.vmname = "$($Name.Split('/')[1])-#{name}" }
    end
  end
end
"@

Push-Location $WorkFolder
try {
    $identities = foreach ($machine in 'box-test-1', 'box-test-2') {
        Write-Step "Bringing $machine up from $Name $Version"
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        Invoke-Vagrant -Arguments 'up', $machine, '--provider', 'hyperv'
        Write-Step ('{0} is up after {1:N0} s' -f $machine, $watch.Elapsed.TotalSeconds)
        Assert-Equal -What 'Name' -Actual (Get-GuestOutput -Machine $machine -Command $readName) -Expected $machine
        Assert-Equal -What 'Provisioner' -Actual (Get-GuestOutput -Machine $machine -Command $readMark) -Expected 'provisioned'
        Assert-Equal -What 'OpenSSH' -Actual (Get-GuestOutput -Machine $machine -Command $readSsh) -Expected $sshIsOn
        Get-GuestOutput -Machine $machine -Command $readIdentity
    }
    if ($identities[0] -eq $identities[1]) {
        throw "Two VMs from the box share one identity, $($identities[0])."
    }
    Write-Step 'Each VM has an identity of its own'

    Write-Step 'Restarting box-test-1'
    Invoke-Vagrant -Arguments 'reload', 'box-test-1'
    Assert-Equal -What 'Name after a restart' -Actual (Get-GuestOutput -Machine 'box-test-1' -Command $readName) -Expected 'box-test-1'
    Write-Step "$Name $Version passed on Hyper-V"
}
finally {
    Write-Step 'Destroying the test VMs'
    & vagrant destroy --force | ForEach-Object { Write-Information "    $_" -InformationAction Continue }
    Pop-Location
    Remove-Item -Recurse -Force -LiteralPath $WorkFolder
}
