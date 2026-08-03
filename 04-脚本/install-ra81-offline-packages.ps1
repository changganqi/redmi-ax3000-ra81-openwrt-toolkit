param(
    [string]$Router = "192.168.1.1",
    [string]$User = "root",
    [string]$Password = "",
    [string]$BaseDir = ""
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($BaseDir)) {
    $BaseDir = Split-Path -Parent $PSScriptRoot
}
$BaseDir = [System.IO.Path]::GetFullPath($BaseDir)

Write-Host "This script prints and runs scp/opkg commands for RA81 offline packages."
Write-Host "If scp asks for a password, enter the router password manually."
Write-Host ""

$packageDirs = @(
    "$BaseDir\02-离线安装包\ua3f-deps",
    "$BaseDir\02-离线安装包\hzyitc-core-kmods",
    "$BaseDir\02-离线安装包\ua3f",
    "$BaseDir\02-离线安装包\luci-zh-cn",
    "$BaseDir\02-离线安装包\mwan3-load-balance"
)

$ipks = @()
foreach ($dir in $packageDirs) {
    if (Test-Path -LiteralPath $dir) {
        $ipks += Get-ChildItem -LiteralPath $dir -Filter "*.ipk" -File
    }
}

if ($ipks.Count -eq 0) {
    throw "No ipk files found under $BaseDir"
}

Write-Host "Found $($ipks.Count) ipk files."

foreach ($ipk in $ipks) {
    Write-Host "Uploading $($ipk.Name)"
    & scp -O -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL $ipk.FullName "${User}@${Router}:/tmp/"
}

$installCmd = @"
set -e
opkg install /tmp/*.ipk || opkg install --force-overwrite /tmp/*.ipk
rm -f /tmp/*.ipk
sync
opkg list-installed | grep -E 'ua3f|mwan3|luci-app-mwan3|ip-full|kmod-macvlan|luci-theme-material'
"@

Write-Host "Installing packages on router..."
& ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL "${User}@${Router}" $installCmd

Write-Host "Done."
