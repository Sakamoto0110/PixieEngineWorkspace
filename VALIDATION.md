# Independent maintenance verification

**1 January 2027 · Windows x64** · [Maintainer guide](README.md) · [Reference composition](https://github.com/Sakamoto0110/PixieEngineWorkspace/blob/524a55472efd9135e00ed7e4c2a081490b6e4825/composition.json)

A fresh Git checkout, SDK download, isolated package restore and automated exercises ran on an existing Windows development machine. The desktop, Visual Studio installation, drivers and .NET executable were already available. This is a new workspace rehearsal on a provisioned host. It does not establish a bare Windows installation or a human UI approval.

## Public inputs

| Input | Observed identity |
|---|---|
| Initial workspace | `ad37dc08a29bde1d0d48ecc157f36d174b04b4c5` |
| Licensed workspace | `524a55472efd9135e00ed7e4c2a081490b6e4825` |
| Engine | `131d4ed4227323b6b5ebcdf511f97d00efa9e794` |
| Editor | `827b924e2e713cb830aed9a4f64549fe356eaa1d` |
| Inspector | `73a8224887460c8e87b1c0570e95949f87c20410` |
| Lib | `738be5f1132ea8b63ceb669d373b1571ac039a51` |
| [CI input archive](https://github.com/Sakamoto0110/CatgirlsCalibrator/releases/tag/catgirls-ci-inputs-20261219-210c245ff4ca) | SHA-256 `210c245ff4ca5986ada48abcc7b9cabe56a5a7a3dbb12fdda8e4e496f1438e30` |
| Workspace SDK catalog | SHA-256 `2024e2987c628fe870bc970704cccbd5043e2ee17e1a94c8c2ebcf90edd2b472` |
| Separate Engine 0.6.0.0 release catalog | SHA-256 `1f3fa59153064190ef782d0b27c1a7914278ccc2c5439d32688656d49cbb463f`. The ZIP passed its own 763 inventory checks. The catalog differs from the workspace pin. |

## Recheck after publication

The licensed root added a separate MIT file and updated the portable bootstrap. A second anonymous clone at `524a554` fetched all four pins and the archive again. The verifier checked 754 SDK files. Both preparations and verification completed with the same 110 and 70 projects. The second preparation was unchanged. The script from a fresh documentation checkout repeated the 144 product checks and completed successfully on this root. The source pins, recipe and SDK selection stayed identical.

## Results by layer

| Check | Actual result |
|---|---|
| Public retrieval | Anonymous Git acquired the four expected commits. No credential prompt. The selected public SDK matched all 754 files, three profiles and C API 29. |
| Bootstrap | Initial inspect reported missing sources. Preview planned 97 files totaling 162,804 bytes. Prepare wrote them. Verify reported unchanged with empty drift. Both solution lists opened, with 110 and 70 projects. Repeated preview and prepare made no changes. The README revision `4fdd056` also passed inspect, preview and verify without changing the integration. |
| Toolchain | PowerShell 7.6.9, Git 2.56.0, Python 3.15.3 for setup, .NET 10.0.403, Visual Studio 2026, CMake 4.3.1, Windows SDK 10.0.26100.0. NuGet.org and an isolated package cache were checked across 17 project assets manifests. |
| Managed builds | Locked Editor, Inspector and managed Lib Release builds passed with zero warnings and errors. Inspector TerminalHost printed 20, 8, 2, 19, 5, 18 and 36 valid bindings (108/108). Lib passed net10.0 and net481 checks. Native Lib Release CTest passed 1/1. |
| Engine Debug and Release | Fresh anonymous Engine source at the pinned commit. Ninja Multi-Config, MSVC 19.52.37029, Python 3.15.1, Pillow 13.0.0 and Mesa 26.2.4 llvmpipe. All 49 discovered cases passed in each configuration, for 98 executions with no skips or failures. Each configuration included 47 regular cases, the separate project-code rebuild and the advisory Lumen route. [Results and durations from six CTest reports](engine-ctest.json) |
| [Editor exercise](Test-Handover.ps1) | The script completed on the prepared clone with 144 product PASS lines and a final script PASS. Hidden-window checks used hardware OpenGL 4.5. The exercise covered edit history, undo, redo, Play, Stop, save and reopen, origin conflicts, assets, prefabs, animation, spritesheets, no-code export and legacy scene admission. |
| [Workspace C++ route](NATIVE.md) | MSVC 19.51.36260.0 built the generated player and module. The Editor reload exercise passed 47 assertions, including rejection of a missing candidate, two valid reloads and rendered Inspector pixels. Shipping checks matched 14 files for code and 16 for no-code. Both excluded development channels. |
| [Released Editor pair](PUBLIC-PAIR.md) | Public Editor 0.6.0.0 plus Engine SDK 0.7.0.0 passed 30/30 independent scene checks in a separate directory. The test used the published Editor DLL, compiled and loaded a C++ game and restored unsaved edits after Stop. |
| Public planning links | [Reading map](ROUTES.md) covers 102 cross-repository link occurrences across the original pinned Markdown files. The Engine [documentation PR](https://github.com/Sakamoto0110/PixieEngine/pull/17) replaces machine-only links in the active guide. The standalone checker processed 225 documents with zero structural errors. Optional installed scopes were absent. |
| Private recovery | An independent offline restore re-created 83 paths across three copies. File hashes, base commits and all four stash commit IDs matched. The private archive is excluded from the public repository. |
| Transfer form | All 13 PDF pages rendered. All 27 blank fields survived a populated test-copy save and reopen. The public copy stays blank. |

## Engine main and the Lumen advisory

The [maintenance PR](https://github.com/Sakamoto0110/PixieEngine/pull/17)
merged at [6ec2e77](https://github.com/Sakamoto0110/PixieEngine/commit/6ec2e77c87041bdc217ddc004af2db79d3a55e79).
The [required PR checks](https://github.com/Sakamoto0110/PixieEngine/actions/runs/53122490348)
passed for documentation and the native Debug and Release jobs. The
[post-merge workflow](https://github.com/Sakamoto0110/PixieEngine/actions/runs/53125938826)
checks the integrated tree separately.

Read the Lumen job log even when its badge is green. The workflow reports
that sample separately and tolerates failure. In both the
[preceding main run](https://github.com/Sakamoto0110/PixieEngine/actions/runs/53117536080/job/164485122601)
and the [PR run](https://github.com/Sakamoto0110/PixieEngine/actions/runs/53122490348/job/164500718408),
the Debug and Release checks reached the lift after mounting Power Cell B.
The test expected Robotics but the player still reported Reception.
The same scenario passed locally in both configurations at the workspace
pin `131d4ed`. These observations cover distinct Engine revisions and hosts.

To investigate, use a clean Engine development clone. Compare the
[lift action](https://github.com/Sakamoto0110/PixieEngine/blob/6ec2e77c87041bdc217ddc004af2db79d3a55e79/samples/lumen-facility/tests/qualify.py#L233)
and recorded destination after the simulated click. From a prepared CI
build with the workflow's renderer, run both commands independently.

```powershell
ctest --preset ci-debug --no-tests=error --output-on-failure -R '^lumen-facility-route$'
ctest --preset ci-release --no-tests=error --output-on-failure -R '^lumen-facility-route$'
```

Keep the command, source, renderer, input sequence and first unexpected
room together. The cause is unresolved. Require the actual room transition
in both configurations before claiming this route passes on main.

## Read the boundaries before approving a release

- **Pinned 0.6 SDK and Editor-driven Release compilation.** The stock independent scene test encountered the contract 1 host CRT check. The SDK's bundled CRT was older than the exact compiler build required by that SDK. Use [the SDK build](NATIVE.md) for that baseline or the [released pair](PUBLIC-PAIR.md) for the integrated command.
- **Mixed versions.** Testing workspace Editor source `827b924` against the separate 0.7 SDK produced one failed return-to-scene assertion and a later 30/30 pass. Preserve failures and report the exact host and compiler. A retry alone does not establish the cause.
- **Version-specific coverage.** The pinned setup does not exercise every optional typed 3D path. A new game, GPU, SDK or deployment needs its own checks. Editor tests used real rendering in hidden windows. The [manual exercise](README.md#first-change), team sign-off, access grants and shipping approvals belong to the designated people.
- **CI and distribution.** A green PR proves the checked revision and selected jobs. The setup process does not promote a release, activate private tooling or adopt a new SDK in an existing game.
