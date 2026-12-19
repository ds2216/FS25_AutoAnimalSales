# Packs the mod folder into FS25_AutoAnimalSales.zip and copies it into the FS25 mods folder.
# Usage: .\deploy.ps1 [-ModsDir <path>] [-OutDir <path>]
param(
    [string]$ModsDir = "$env:USERPROFILE\OneDrive\Documents\My Games\FarmingSimulator2025\mods",
    [string]$OutDir = "$PSScriptRoot\dist"
)

$ErrorActionPreference = 'Stop'
$modName = 'FS25_AutoAnimalSales'
$src = Join-Path $PSScriptRoot $modName

New-Item -ItemType Directory -Force $OutDir | Out-Null
$zip = Join-Path $OutDir "$modName.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }

# zip the *contents* of the mod folder (modDesc.xml must be at the zip root), forward slashes
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [System.IO.Compression.ZipFile]::Open($zip, 'Create')
try {
    Get-ChildItem -LiteralPath $src -Recurse -File | ForEach-Object {
        $rel = $_.FullName.Substring($src.Length + 1).Replace('\', '/')
        [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $_.FullName, $rel, 'Optimal') | Out-Null
    }
} finally {
    $archive.Dispose()
}

Copy-Item $zip (Join-Path $ModsDir "$modName.zip") -Force
Write-Host "Deployed $zip -> $ModsDir"
