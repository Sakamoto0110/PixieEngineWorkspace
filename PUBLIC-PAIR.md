# Build and reload a C++ game module with the public Pixie releases

Use the [Engine SDK 0.7.0.0](https://github.com/Sakamoto0110/PixieEngine/releases/tag/v0.7.0.0)
and [Editor 0.6.0.0](https://github.com/Sakamoto0110/PixieEditor/releases/tag/v0.6.0.0)
to exercise the native C++ path on Windows x64. The test creates a disposable
game, builds a C++ module, loads it through the released Editor assembly, runs
game callbacks and checks that Stop restores the unsaved scene. It uses a hidden
OpenGL window and requires no input.

**Keep this pair separate from the workspace.** Workspace revision `ad37dc0`
pins a different SDK, `0.6.0.0`, and Editor source `827b924`. Leave its
`composition.json`, `SDKs/` and any managed installation unchanged. This
procedure needs only public downloads. It does not install VAW or change
the machine's compiler selection.

## 1. Start in a short, empty working directory

Use one PowerShell 7.5+ session. Start outside other repositories, on a local
drive with a short path. Every block uses variables from the previous blocks.
Stop at the first error. Keep the directory for diagnosis or repeat in a fresh one.

- Install Git, Python 3.11+, .NET SDK **10.0.403**, Visual Studio 2026 with
  the x64 C++ workload, Windows SDK **10.0.26100.0**, CMake and Ninja.
  For side-by-side .NET installations, set `DOTNET_ROOT` and put the intended
  `dotnet.exe` first on `PATH`.
- Use an AVX2/FMA/F16C CPU and an interactive desktop with OpenGL 4.5 core.
  The released Editor also lists the Vulkan loader, .NET 10 x64 runtime and
  Microsoft Visual C++ v14 x64 Redistributable. The runtime must be at least
  as recent as the compiler used for the module.
- Allow HTTPS access to GitHub, NuGet.org and Microsoft's Visual Studio
  downloads. The compiler selector can download a matching toolset into
  the working directory. It verifies those packages before use.

```powershell
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$ProgressPreference = 'SilentlyContinue'
$root = $PWD.Path
if (Get-ChildItem -Force | Select-Object -First 1) { throw 'Start in an empty directory.' }
$sdk = Join-Path $root 'sdk'
$hostDir = Join-Path $root 'host'
$editorSource = Join-Path $root 'editor'
$engineTools = Join-Path $root 'engine'
$work = Join-Path $root 'run'
$catalogHash = 'df68f931528628d06c905118ab6e65ff7528983a71ae01ca44ff33f7b8d0134c'
$editorCommit = 'b16efbe32be9d46cd93f826572ecabdd57aaae45'
$toolsCommit = '131d4ed4227323b6b5ebcdf511f97d00efa9e794'

function Assert-PixieDigest([string]$File, [string]$Expected) {
    if ((Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash -ine $Expected) {
        throw "Unexpected SHA-256 for $File"
    }
}
function Get-PixieSource([string]$Repo, [string]$Commit, [string]$Path) {
    git init -q $Path
    git -C $Path remote add origin "https://github.com/Sakamoto0110/$Repo.git"
    git -C $Path fetch --depth=1 --no-tags origin $Commit
    git -C $Path -c core.autocrlf=false checkout --detach $Commit
    if ((git -C $Path rev-parse HEAD) -cne $Commit) { throw "Wrong commit in $Repo" }
}
Get-PixieSource PixieEditor $editorCommit $editorSource
Get-PixieSource PixieEngine $toolsCommit $engineTools
```

The Editor checkout supplies the test source at the exact release commit.
The Engine checkout supplies the SDK verifier and compiler selector. All
native runtime files come from the SDK ZIP. The Engine release receipt
identifies its producer as `c76ddbe6504727ad3bf8378a675a8d98bee43d2c`.

## 2. Verify the release pair before using it

```powershell
$engineUrl = 'https://github.com/Sakamoto0110/PixieEngine/releases/download/v0.7.0.0'
$editorUrl = 'https://github.com/Sakamoto0110/PixieEditor/releases/download/v0.6.0.0'
$engineZip = Join-Path $root 'sdk.zip'
$editorZip = Join-Path $root 'editor.zip'
Invoke-WebRequest "$engineUrl/release.json" -OutFile ./engine-release.json
Invoke-WebRequest "$editorUrl/release.json" -OutFile ./editor-release.json
Assert-PixieDigest ./engine-release.json 'a8342986800d24afd6d8b10d39e66a38db8cc8bf882dc82b74904ae159c1769c'
Assert-PixieDigest ./editor-release.json 'c75299bde0f60deb3eb0fbec2cfc164620b8f02f0474a71cb5082eb4bdce6536'

Invoke-WebRequest "$engineUrl/PixieEngine-SDK-0.7.0.0-windows-x64.zip" -OutFile $engineZip
Invoke-WebRequest "$editorUrl/PixieEditor-0.6.0.0-windows-x64.zip" -OutFile $editorZip
Assert-PixieDigest $engineZip 'c6b6364dc2d54dd38473e5d04536c11072e057ba3121bac9cf322486df8e642b'
Assert-PixieDigest $editorZip '0c16fde2fcb788135fd875781077cd56a8015ceb106bb2a1792c46a4cfa49981'
[IO.Compression.ZipFile]::ExtractToDirectory($engineZip, $sdk)
[IO.Compression.ZipFile]::ExtractToDirectory($editorZip, $hostDir)
Assert-PixieDigest "$sdk/sdk.json" $catalogHash
Assert-PixieDigest "$hostDir/editor.json" '673f782cc6aeebcaac804260cb7c56754791c7307d45f28ed4dbbded8c8407f6'

$catalog = Get-Content "$sdk/sdk.json" -Raw | ConvertFrom-Json
$editor = Get-Content "$hostDir/editor.json" -Raw | ConvertFrom-Json
$authoring = Get-Content "$sdk/profiles/authoring/Release/profile.json" -Raw | ConvertFrom-Json
if ($editor.editorSourceCommit -ne $editorCommit -or
    $editor.engineSdkCatalogSha256 -ne $catalogHash -or
    $editor.engineSdkId -ne $catalog.sdkId -or
    $editor.engineAuthoringBuildId -ne $authoring.sdkBuildId -or
    $authoring.moduleIdentityContract -ne 2) { throw 'Release pair mismatch.' }
foreach ($file in $editor.files) {
    Assert-PixieDigest (Join-Path $hostDir $file.path) $file.sha256
}
Assert-PixieDigest "$editorSource/src/packages.lock.json" $editor.managedDependencyLockSha256
$report = python -B "$engineTools/scripts/sdk/verify_sdk.py" $sdk | ConvertFrom-Json
$report | Format-List distributionClass, sdkId, profileCount, fileCount
if ($report.distributionClass -ne 'public' -or $report.fileCount -ne 763 -or
    $report.profileCount -ne 3 -or $report.sdkId -ne $editor.engineSdkId) {
    throw 'Unexpected SDK verification result.'
}
```

The SDK ID begins with `a0971b77`. The Editor manifest lists 42 files.
The pinned SDK for this exercise uses C API 29 and module identity contract 2.

## 3. Select the native compiler for this session

Review [select-msvc.ps1](https://github.com/Sakamoto0110/PixieEngine/blob/131d4ed4227323b6b5ebcdf511f97d00efa9e794/scripts/release/select-msvc.ps1)
before running it. It checks the installed compiler, linker and redistributable
and can fetch a compatible Microsoft toolset for this session. The tested
combination used **MSVC 19.52.37029.0**, **CRT 14.52.37029.0**, Windows SDK
**10.0.26100.0** and Ninja Multi-Config. Contract 2 permits compatible newer
compilers if the host runtime also satisfies their requirements. A newer
compiler with an older runtime can fail at module admission.

```powershell
$vswhere = Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Microsoft Visual Studio/Installer/vswhere.exe'
$vs = & $vswhere -latest -products '*' -version '[18.0,19.0)' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 Microsoft.VisualStudio.Component.VC.CMake.Project -property installationPath
if (!$vs) { throw 'Visual Studio 2026 C++ and CMake tools are required.' }
& "$vs/Common7/Tools/Launch-VsDevShell.ps1" -Arch amd64 -HostArch amd64 -SkipAutomaticLocation
Set-Location $root
if ($env:DOTNET_ROOT) { $env:PATH = "$env:DOTNET_ROOT;$env:PATH" }
& "$engineTools/scripts/release/select-msvc.ps1" -Destination "$root/vc"
$env:CMAKE_GENERATOR = 'Ninja Multi-Config'
$env:CMAKE_BUILD_PARALLEL_LEVEL = '2'
Get-Command cmake.exe, ninja.exe, cl.exe | Format-Table Name, Source
(Get-Item -LiteralPath $env:CC).VersionInfo.FileVersion
(Get-Item "$env:SystemRoot/System32/msvcp140.dll").VersionInfo.FileVersion
```

## 4. Build the test host and exercise the released Editor

The [independent scenes test](https://github.com/Sakamoto0110/PixieEditor/blob/b16efbe32be9d46cd93f826572ecabdd57aaae45/tests/independent-scenes/Program.cs)
references the Editor project. Build the test against its matching source,
then copy only its three launch files into the test copy of the release.
The Editor DLL retains its published bytes. Keep the ZIP for a separate
installation if you also want to use the application.

```powershell
Set-Location $editorSource
if ((dotnet --version) -ne '10.0.403') { throw 'Select .NET SDK 10.0.403.' }
$inputs = @{
    Binding = 'bindings/dotnet/PixieCapi.cs'
    Props = 'bindings/dotnet/NativeApiVersion.props'
    Metadata = 'bindings/dotnet/NativeApiVersion.cs'
    Header = 'include/pixie_capi.h'
}
$flags = @("-p:PixieBuildSdkRoot=$sdk", "-p:PixieBuildSdkCatalogSha256=$catalogHash",
           '-p:PixieDevelopmentTools=false')
foreach ($name in $inputs.Keys) {
    $record = $catalog.files | Where-Object path -CEQ $inputs[$name]
    Assert-PixieDigest "$sdk/$($record.path)" $record.sha256
    $flags += "-p:PixieBuildSdk$($name)Sha256=$($record.sha256)"
}
$test = Join-Path $editorSource 'tests/independent-scenes'
dotnet build $test -c Release -m:2 @flags
Set-Location $root
$suite = 'PixieEditor.IndependentSceneTests'
foreach ($ext in 'dll', 'deps.json', 'runtimeconfig.json') {
    Copy-Item -LiteralPath "$test/bin/Release/net10.0/$suite.$ext" -Destination $hostDir
}
Assert-PixieDigest "$hostDir/PixieEditor.dll" '3d993483dfdc47a5718e981932d7ce6e0d932994fa12a76d8a0547d6b37f3f71'
if (Test-Path $work) { throw 'Use a fresh test directory.' }
$log = Join-Path $root 'independent.log'
dotnet "$hostDir/$suite.dll" independent $sdk $catalogHash $work 2>&1 | Tee-Object -FilePath $log
if ($LASTEXITCODE -ne 0 -or @(Select-String -LiteralPath $log -Pattern '^PASS ').Count -ne 30) {
    throw 'Review independent.log and the module build log.'
}
```

**Expected result** is exit code 0 with 30 checks passed. Look for a `Module`
line with the generated DLL and its SHA-256, followed by
`PASS Stop restores dirty A and its view after the complete game route`.
The module hash can vary between builds. The test deliberately requests
an unknown destination and a malformed scene. Their refusal is expected.

## What was verified on 1 January 2027

The official pair passed all 30 checks in a hidden OpenGL 4.5 window. The
loaded runtime SHA-256 was `b30ad544d90a5ff28c67f6a5c23e67962d63b04c7ff4e035973239a7c9670adb`.
The harness created, compiled and loaded a real C++ module. The checks
covered Play, transitions and restoration of unsaved edits. Manual UI
acceptance and shipping export remain separate checks.

A separate run with workspace Editor source `827b924` and the same 0.7 SDK
used an existing registered compiler. Its first attempt failed at
`returning to A reconstructs its saved clock`. A fresh run passed all 30.
The [runtime can defer a transition while preloading](https://github.com/Sakamoto0110/PixieEngine/blob/c76ddbe6504727ad3bf8378a675a8d98bee43d2c/runtime/src/ProjectDestination.cpp#L263).
The cause of that failure remains unconfirmed. Preserve `independent.log`
and `run/module-build.log` if it recurs. Never mix a test binary compiled
against `827b924` with the released Editor DLL. The internal
`ProjectBuild.Prepare` signature changed between those revisions.
