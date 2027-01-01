#Requires -Version 7.5
<#
.SYNOPSIS
Verifies the prepared Pixie reference workspace and exercises a disposable Editor project.
.DESCRIPTION
Run only against a reviewed checkout after the public setup steps. Requires an
OpenGL 4.5 desktop and .NET 10.0.403. Uses the existing Editor test harness, writes
normal build outputs, and retains fixtures in a fresh sibling directory.
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Workspace)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Set-StrictMode -Version Latest
$root = (Resolve-Path -LiteralPath $Workspace).Path
Push-Location -LiteralPath $root
try {
    $revision = git rev-parse HEAD
    $expected = '2024e2987c628fe870bc970704cccbd5043e2ee17e1a94c8c2ebcf90edd2b472'
    $pin = (Get-Content ./composition.json -Raw | ConvertFrom-Json).packages |
        Where-Object id -CEQ 'engine-sdk'
    if ($pin.sha256 -cne $expected) { throw 'This guide targets another SDK catalog.' }
    $file = (Resolve-Path -LiteralPath $pin.manifest).Path
    if ((Get-FileHash -LiteralPath $file).Hash -ine $expected) { throw 'Wrong installed SDK.' }
    $sdk = Split-Path -Parent $file
    $report = ./Bootstrap.ps1 -Action verify -Revision $revision
    if ($report.State -ne 'unchanged' -or $report.Drift -or $report.Changed -or
        $report.Projects -ne 110 -or $report.Filtered -ne 70) {
        throw 'Workspace differs from the reference. Check the revision and preview.'
    }
    $catalog = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
    if ($catalog.files.Count -ne 754) { throw 'Unexpected SDK file count.' }
    $flags = @("-p:PixieBuildSdkRoot=$sdk", "-p:PixieBuildSdkCatalogSha256=$expected",
               '-p:PixieUseLocalConfiguration=false', '-p:PixieDevelopmentTools=false')
    $inputs = @{
        Binding = 'bindings/dotnet/PixieCapi.cs'
        Props = 'bindings/dotnet/NativeApiVersion.props'
        Metadata = 'bindings/dotnet/NativeApiVersion.cs'
        Header = 'include/pixie_capi.h'
    }
    foreach ($key in $inputs.Keys) {
        $record = @($catalog.files | Where-Object path -CEQ $inputs[$key])
        if ($record.Count -ne 1) { throw "Missing or ambiguous input $key." }
        $flags += "-p:PixieBuildSdk$($key)Sha256=$($record[0].sha256)"
    }
    $scratch = Join-Path (Split-Path -Parent $root) ("pixie-check-" + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $scratch | Out-Null
    Write-Host "Disposable test data at $scratch"
    Set-Location -LiteralPath "$root/PixieEditor"
    if ((dotnet --version) -ne '10.0.403') { throw 'Select .NET SDK 10.0.403.' }
    $suite = "$root/PixieEditor/tests/project-assets"
    dotnet build "$suite/PixieEditor.AssetTests.csproj" -c Release -m:2 @flags
    $runner = "$suite/bin/Release/net10.0/PixieEditor.AssetTests.dll"
    dotnet $runner
    foreach ($mode in 'history-order','save-origin','prefab-authoring','atlas-authoring',
                       'atlas-animation-playback','spritesheet-builder') {
        dotnet $runner "--$mode" $sdk $expected "$scratch/$mode"
    }
    dotnet $runner --atlas-animation "$scratch/atlas-animation"
    $scenes = "$root/PixieEditor/tests/independent-scenes"
    dotnet build "$scenes/PixieEditor.IndependentSceneTests.csproj" -c Release -m:2 @flags
    $legacy = "$scenes/bin/Release/net10.0/PixieEditor.IndependentSceneTests.dll"
    dotnet $legacy legacy $sdk $expected "$scratch/legacy"
    Write-Output "PASS $revision | SDK $expected | Editor asset, history, export and legacy scene checks"
} finally {
    Pop-Location
}
