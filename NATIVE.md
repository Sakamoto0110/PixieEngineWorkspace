# Compile, load and export a C++ game

[Maintainer guide](README.md) · [Verification record](VALIDATION.md)

The pinned Editor can edit and export no-code projects with the workspace SDK. C++ requires an extra toolchain. The following path builds a **copy** of the test project through SDK CMake and verifies the resulting module with the actual Editor harness. Run it in a new PowerShell 7.5 session. Keep your existing game and compiler settings untouched.

## Select the toolchain

Use the workspace from [setup](https://github.com/Sakamoto0110/PixieEngineWorkspace#prepare-a-fresh-clone) after [the Editor checks](README.md#repeat-the-editor-checks). From the workspace root set `$fixtures` to the disposable directory printed by the checks. The project should contain `history-order/v1-play`. The checked profile needs **MSVC 19.51.36260.0**, the Windows SDK **10.0.26100.0** and Ninja Multi-Config. Verify you have the appropriate Visual Studio entitlement for the tools. The [compiler helper](https://github.com/Sakamoto0110/CatgirlsCalibrator/blob/3be368f97659af42683aa10cbb4e1f9260e12d48/tools/Use-CiCompiler.ps1) selects a process-local toolchain from six hash-checked Microsoft packages.

```powershell
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$fixtures = (Resolve-Path -LiteralPath (Read-Host 'Disposable test directory')).Path
$work = Join-Path (Split-Path -Parent $PWD.Path) ("px-code-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $work | Out-Null
$sdk = (Resolve-Path './SDKs/public/0.6.0.0/1db5853b-2024e298').Path
$hash = '2024e2987c628fe870bc970704cccbd5043e2ee17e1a94c8c2ebcf90edd2b472'
if ((Get-FileHash "$sdk/sdk.json").Hash -ine $hash) { throw 'Wrong SDK.' }
$base = 'https://raw.githubusercontent.com/Sakamoto0110/CatgirlsCalibrator/3be368f97659af42683aa10cbb4e1f9260e12d48/tools'
$files = @{
    'Use-CiCompiler.ps1' = '088AE1DB2CC1738EB91C6C9997BD2FD603234FB80B42B6737DF9AA139173A5E4'
    'msvc-14.51.json' = '7B3C155FA244A839E2DCA8E24ACFD5C4AD44A0061CC4EEB25A0F7E468153C643'
}
foreach ($file in $files.Keys) {
    Invoke-WebRequest "$base/$file" -OutFile "$work/$file"
    if ((Get-FileHash "$work/$file").Hash -ine $files[$file]) { throw "Unexpected $file" }
}
```

Read both downloaded files before using them. Close this terminal to discard the environment selection.

```powershell
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$cmake = & $vswhere -latest -products '*' -find 'Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin/cmake.exe' | Select-Object -First 1
$env:PATH = "$(Split-Path -Parent $cmake);$env:PATH"
$env:PIXIE_EXPORT_CMAKE = $cmake
$env:CMAKE_GENERATOR = 'Ninja Multi-Config'
& "$work/Use-CiCompiler.ps1" -Destination "$work/vc"
```

## Generate a module and run it

This operation adopts the SDK only in the new disposable copy. The exercise needs the name and layout of the `v1-play` fixture. For another project, review the project's required SDK identity and target names first.

```powershell
$game = "$work/code"
Copy-Item -LiteralPath "$fixtures/history-order/v1-play" -Destination $game -Recurse
& $cmake "-DPIXIE_PROJECT_DIR=$game" "-DPIXIE_SDK_ROOT=$sdk" `
    -DPIXIE_SDK_PROFILE=authoring -DPIXIE_PROJECT_ADOPT_SDK=ON `
    -P "$sdk/cmake/PixieAddCode.cmake"
& $cmake -S $game -B "$work/module" "-DPIXIE_SDK_ROOT=$sdk" `
    -DPIXIE_SDK_PROFILE=authoring -DPIXIE_PROJECT_BUILD_ROLE=authoring `
    -DCMAKE_CONFIGURATION_TYPES=Release "-DPIXIE_OUTPUT_ROOT=$work/module-bin"
& $cmake --build "$work/module" --config Release --parallel 2
& "$sdk/tools/export/Release/pixie-export.exe" --sdk $sdk --work "$work/export" $game "$work/shipping"
$runner = './PixieEditor/tests/project-assets/bin/Release/net10.0/PixieEditor.AssetTests.dll'
dotnet $runner --inspector-icons-reload $sdk $hash $game "$work/module-bin/Release/V1Play-module.dll"
```

Expect `V1Play.exe` and `V1Play-module.dll` under `module-bin/Release`. The exporter checks the shipping folder. The reload test rejects a missing candidate, loads two valid candidates and checks rendered Inspector pixels. Keep the manifest and log with the review. The export stays local.

## Diagnose the Editor build command

The workspace SDK uses identity contract 1. A newer Visual Studio default can still fail the exact compiler check. At the tested pin, the Editor-managed Release preflight also rejected the SDK's local CRT 14.51.36247 against 19.51.36260.0 even with the matching compiler selected. The direct SDK route above succeeded. Preserve the refusal in issue reports. Do not replace a DLL inside a verified SDK, lower a version check or edit the catalog. Use the [Editor's toolchain guide](https://github.com/Sakamoto0110/PixieEditor/blob/827b924e2e713cb830aed9a4f64549fe356eaa1d/docs/native-toolchains.md) for a separate compatible installation.
