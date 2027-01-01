# Pixie Engine workspace

[Maintainer handover (PDF, 13 pages)](https://github.com/Sakamoto0110/PixieEngineWorkspace/blob/docs/maintainer-handover/Pixie-Maintainer-Handover.pdf) · [Install the SDK](#install-the-pinned-sdk) · [Build from source](#build-from-source)

This repository brings four independent projects together. PixieEngine runs
games. PixieEditor edits scenes and exports games. PixieInspector supplies
the property views. PixieLib provides shared C++ and C# types. Each project
keeps its own Git history and remote. [workplace.json](workplace.json)
defines membership, [composition.json](composition.json) selects commits
and SDK files, and [the recipe](recipes/solution.json) defines the solution.

The public build uses GitHub for source and the SDK, and NuGet.org for
managed dependencies. You can compile all four projects without the
previous maintainer's accounts, local files or a VAW installation.
For an installed VAW workspace, use the VAW composition command and keep
its SDK selection separate.

## Taking over maintenance

Use the [maintainer guide](https://github.com/Sakamoto0110/PixieEngineWorkspace/blob/docs/maintainer-handover/README.md) for the first edit, troubleshooting, review and rollback. The [public decision register](https://github.com/Sakamoto0110/PixieEngineWorkspace/blob/docs/maintainer-handover/COORDINATION.md) covers shared work. The [link map](https://github.com/Sakamoto0110/PixieEngineWorkspace/blob/docs/maintainer-handover/ROUTES.md) supplies public routes for references to local governance and sibling projects in all four pinned repositories.

| Goal | Verified inputs and route |
|---|---|
| Rebuild the four repositories | Follow the setup below using the pinned SDK 0.6.0.0 with 754 files. |
| Check editing, history, save, reopen and export | Run the [Editor checks](https://github.com/Sakamoto0110/PixieEngineWorkspace/blob/docs/maintainer-handover/README.md#repeat-the-editor-checks) in the prepared clone. |
| Compile and export C++ with that SDK | Use the [SDK and CMake procedure](https://github.com/Sakamoto0110/PixieEngineWorkspace/blob/docs/maintainer-handover/NATIVE.md). The integrated Release command can reject this SDK's bundled CRT. |
| Compile a game through the released Editor | Use [Editor 0.6.0.0 and SDK 0.7.0.0](https://github.com/Sakamoto0110/PixieEngineWorkspace/blob/docs/maintainer-handover/PUBLIC-PAIR.md) in a separate directory. |

See the [test results and known limits](https://github.com/Sakamoto0110/PixieEngineWorkspace/blob/docs/maintainer-handover/VALIDATION.md) before selecting a release. Keep private work, completed transfer forms and credentials outside Git.

## Prepare a fresh clone

Use Windows x64, PowerShell 7.5+, Git, Python 3.11+, Visual Studio 2026 with
MSBuild, x64 C++ tools, Windows SDK 10.0.26100.0 and the bundled CMake 4.2+
component. Install **.NET SDK 10.0.403** exactly. Editor disables roll-forward.
For a side-by-side install, set `$env:DOTNET_ROOT` to the directory containing
that `dotnet.exe` and prepend it to `$env:PATH`. The native runtime expects
AVX2, FMA, F16C and an OpenGL 4.5 core driver. Install the .NET Framework
4.8.1 runtime for the second managed Lib test. Use the x64 Visual C++ runtime
and Vulkan loader for Editor. Keep GitHub and NuGet.org reachable.

Use a new, short path. Run the blocks in one PowerShell session and stop on
the first error. Review the root commit and `Bootstrap.ps1` before running
it. The script checks committed files and clean checkouts.

```powershell
$ErrorActionPreference = 'Stop'
git clone https://github.com/Sakamoto0110/PixieEngineWorkspace.git
Set-Location ./PixieEngineWorkspace
$revision = git rev-parse HEAD
git status --short --branch
dotnet --list-sdks
$inspection = ./Bootstrap.ps1 -Action inspect -Revision $revision
$inspection | Format-List Revision, State, Pins, Missing, Packages
```

Review the four pins. A first inspection normally reports `missing_sources`.
The example allows up to 1.8 billion bytes for source acquisition. Adjust
the budget before running it. A retry reuses completed members.

```powershell
$budget = 1800000000L
./Bootstrap.ps1 -Action acquire -Revision $revision -SourceBytes $budget
```

## Install the pinned SDK

The [CatgirlsCalibrator CI archive](https://github.com/Sakamoto0110/CatgirlsCalibrator/releases/tag/catgirls-ci-inputs-20261219-210c245ff4ca)
contains the exact public Pixie SDK that Editor needs. The standalone Engine
release with the same version number has a different manifest. The commands
verify the archive and copy only the SDK subtree. If the destination already
exists, check its manifest against `$pin.sha256` and run the verifier on
that directory. Preserve mismatched installations in place and start fresh.

```powershell
$PSNativeCommandUseErrorActionPreference = $true
$pin = $inspection.Packages | Where-Object id -EQ 'engine-sdk'
$sdk = Split-Path -Parent ([IO.Path]::GetFullPath($pin.manifest, $PWD.Path))
$download = Join-Path $env:TEMP ("pixie-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $download | Out-Null
$archive = Join-Path $download 'inputs.zip'
$url = 'https://github.com/Sakamoto0110/CatgirlsCalibrator/releases/download/catgirls-ci-inputs-20261219-210c245ff4ca/catgirls-calibrator-ci-inputs.zip'
Invoke-WebRequest -Uri $url -OutFile $archive
if ((Get-FileHash $archive).Hash -ine '210c245ff4ca5986ada48abcc7b9cabe56a5a7a3dbb12fdda8e4e496f1438e30') {
    throw 'Unexpected build archive.'
}
if (Test-Path -LiteralPath $sdk) { throw 'The SDK directory already exists.' }
[IO.Compression.ZipFile]::ExtractToDirectory($archive, "$download/inputs")
$source = "$download/inputs/SDKs/PixieEngine/0.6.0.0"
if ((Get-FileHash "$source/sdk.json").Hash -ine $pin.sha256) { throw 'SDK mismatch.' }
New-Item -ItemType Directory -Path (Split-Path -Parent $sdk) -Force | Out-Null
Copy-Item -LiteralPath $source -Destination $sdk -Recurse
python -B ./PixieEngine/scripts/sdk/verify_sdk.py $sdk
```

Expect `public`, an SDK ID beginning with `1db5853b`, and 754 verified
files. The package belongs in `SDKs/public/0.6.0.0/1db5853b-2024e298`.
After successful verification the temporary download directory in
`$download` is expendable.

## Generate and check the solution

```powershell
$review = ./Bootstrap.ps1 -Action preview -Revision $revision
$review | Format-List PlanId, Members, Drift, Packages, Tools, SdkProperties, Changed, Files, Bytes
```

Check the tool paths, SDK, empty drift list, planned files and sizes.
Approve that plan by supplying its ID. Record the operation ID if files
change. Repeat preview if any inputs change.

```powershell
$prepared = ./Bootstrap.ps1 -Action prepare -Revision $revision -PlanId $review.PlanId
$prepared | Format-List State, OperationId
$verified = ./Bootstrap.ps1 -Action verify -Revision $revision
$verified | Format-List State, Drift, Changed, Solution, Filter, Projects, Filtered
dotnet sln $verified.Solution list
dotnet sln $verified.Filter list
```

Expect `unchanged`, no drift and no pending writes. Under `Integration/`,
`Pixie.Workspace.slnx` has 110 projects and `Pixie.Workspace.slnf` has
70. To undo a recorded preparation, use
`./Bootstrap.ps1 -Action restore -OperationId $prepared.OperationId`.
This restores generated integration files only.

## Build from source

These are standalone member builds in the fresh clone. Keep outputs local
and excluded from Git. Preparation alone does not run or authorize a build
or publication. Managed VAW builds require separate authorization, a saved
recipe and an absolute `CompositionBuildRoot` under an approved output root.

### Editor, Inspector and managed PixieLib

Editor uses the installed SDK and the locked Inspector and ImGui packages
at 0.4.0. Building the Inspector solution also checks the independent
source tree. To try changes from a sibling project in Editor, select those
sources explicitly in a separate development build.

```powershell
& ./PixieEditor/eng/build.ps1 -SdkRoot $sdk -CatalogSha256 $pin.sha256 -Locked
if ($LASTEXITCODE -ne 0) { throw 'Editor build failed.' }
dotnet build ./PixieInspector/PixieInspector.slnx -c Release -m:2
dotnet build ./PixieLib/dotnet/PixieLib.slnx -c Release -m:2
dotnet run --project ./PixieInspector/hosts/TerminalHost/TerminalHost.csproj -c Release --no-build -- --dump
dotnet run --project ./PixieLib/dotnet/PixieLib.Tests -c Release -f net10.0 --no-build
& ./PixieLib/dotnet/PixieLib.Tests/bin/Release/net481/PixieLib.Tests.exe
```

Expect all seven binding groups to pass (108 total, last group `36/36 ok`)
and two `all checks passed` results. The
second test executable uses the .NET Framework 4.8.1 runtime.
Launch `PixieEditor/src/bin/Release/net10.0/PixieEditor.exe`. Use **Choose SDK**
to select the folder in `$sdk` for a new project. The runtime SDK selection
is separate from the build inputs. See the [Editor walkthrough](https://github.com/Sakamoto0110/PixieEditor/blob/827b924e2e713cb830aed9a4f64549fe356eaa1d/docs/handbook.md)
for the first edit. Compiling game modules against this SDK requires its
matching MSVC 19.51.36260.0 and Windows SDK 10.0.26100.0. See
[Native toolchains](https://github.com/Sakamoto0110/PixieEditor/blob/827b924e2e713cb830aed9a4f64549fe356eaa1d/docs/native-toolchains.md)
and the exact selection in `profiles/authoring/Release/profile.json`.
The source builds below use Visual Studio's own compiler.

### Engine, player, exporter and native PixieLib

The native build uses the Engine source and its vendored dependencies.
The separate PixieLib build uses the same GLM headers. Use a new build
directory outside the repositories. The commands skip Engine samples and
Engine tests and run the native PixieLib tests.

```powershell
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$cmake = & $vswhere -latest -products '*' -find 'Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin/cmake.exe' | Select-Object -First 1
$ctest = Join-Path (Split-Path -Parent $cmake) 'ctest.exe'
$build = Join-Path (Split-Path -Parent $PWD.Path) ("pixie-build-" + [guid]::NewGuid())
& $cmake -S ./PixieEngine -B "$build/engine" -G 'Visual Studio 18 2026' -A x64 `
    "-DPIXIE_OUTPUT_ROOT=$build/bin" -DPIXIE_BUILD_SAMPLES=OFF -DPIXIE_ENGINE_BUILD_TESTS=OFF -DPIXIE_BUILD_TOOLS=ON
& $cmake --build "$build/engine" --config Release --parallel 2 --target pixie_shared pixie-player pixie-export
& $cmake -S ./PixieLib/cpp -B "$build/math" -G 'Visual Studio 18 2026' -A x64 `
    "-DFETCHCONTENT_SOURCE_DIR_PIXIE_GLM=$PWD/PixieEngine/external/glm" -DPIXIE_BUILD_TESTS=ON
& $cmake --build "$build/math" --config Release --parallel 2
& $ctest --test-dir "$build/math" -C Release --output-on-failure
```

Look under `$build/bin/Release` for `pixie.dll`, `pixie-player.exe`
and `pixie-export.exe`. Keep the source build separate from the selected
SDK. The default local development profile is for workstation use.

## Lumen

[Lumen](https://github.com/Sakamoto0110/Lumen) uses PixieEngine to run a playable ship.
Follow the [Lumen maintainer guide (PDF)](https://github.com/Sakamoto0110/Lumen/blob/main/docs/Lumen-Maintainer-Guide.pdf)
for the game's public SDK, Windows build and standalone export. The guide
also traces Violeta's uniform from [Catgirls](https://github.com/Sakamoto0110/CatgirlsWorkspace)
to the character in the game.

## License

The workspace, Pixie projects and handover materials are available under the [MIT License](LICENSE). Third-party libraries, tools, assets and fonts retain their respective licenses and notices.

```text
MIT License

Copyright (c) 2026-2027 Rafael Sakamoto

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
