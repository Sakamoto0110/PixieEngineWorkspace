# Maintaining Pixie

**Windows x64 · 1 January 2027** · [Download the fillable handover](Pixie-Maintainer-Handover.pdf) · [Decisions and open work](COORDINATION.md)

Start with a **new clone of the default branch**. To replay the exact checks, run `git switch --detach 524a55472efd9135e00ed7e4c2a081490b6e4825` immediately after cloning, before setting `$revision`. This documentation branch is for reading. Running setup here will fail because the bootstrap files live on `main`. Keep this page open while you follow the [tested workspace instructions](https://github.com/Sakamoto0110/PixieEngineWorkspace/blob/524a55472efd9135e00ed7e4c2a081490b6e4825/README.md). The exact four member commits and SDK catalog are in [composition.json](https://github.com/Sakamoto0110/PixieEngineWorkspace/blob/524a55472efd9135e00ed7e4c2a081490b6e4825/composition.json).

## Your first session

1. Install the listed tools. Use a short path on a local Windows disk, outside other repositories and junctions. Check `dotnet --version` inside PixieEditor after acquisition. Expect **10.0.403**. Keep the same PowerShell session for all the setup blocks.
2. Inspect, acquire, install the SDK and verify the solution. Confirm **754 SDK files**, **110 projects**, **70 filtered projects**, and `unchanged` on a second preview. Check the catalog even if the ZIP says 0.6.0.0. The separate Engine release has 763 catalog entries and does not match.
3. Build the four members. Expect 108 Inspector bindings across seven groups, two managed Lib test passes and a native Lib CTest pass. The shorter Engine build in the setup guide skips its tests. Use the [Engine developer checks](https://github.com/Sakamoto0110/PixieEngine/blob/main/docs/development.md#checks-before-a-commit) for changes to Engine.
4. Run the [Editor exercise](#first-change). Keep the verified reference checkout intact. Start development in a separate clone of the owning repository.
5. Read the [decision register](COORDINATION.md) and choose a bounded first change with a reproducible test. A product change and the decision to distribute it have different owners.

## Find the code

| Question | Start at the tested revision | What to trace |
|---|---|---|
| Which object owns a scene, a World or a render resource? | [Engine architecture](https://github.com/Sakamoto0110/PixieEngine/blob/131d4ed4227323b6b5ebcdf511f97d00efa9e794/docs/architecture.md) | ProjectSession owns the current World. Reacquire borrowed object references after replacement, including Play and Stop. |
| Why did an edit disappear? | [Editor walkthrough](https://github.com/Sakamoto0110/PixieEditor/blob/827b924e2e713cb830aed9a4f64549fe356eaa1d/docs/handbook.md) | Check the selected document, edit history, save origin and reopened data. Separate authored values from Play state. |
| Why does changing a widget have no effect in Editor? | [Inspector development](https://github.com/Sakamoto0110/PixieInspector/blob/73a8224887460c8e87b1c0570e95949f87c20410/docs/development.md) | Editor restores Inspector and ImGui 0.4.0 by default. Confirm its actual selected source or package before testing a UI fix. |
| Which math implementation ships? | [Lib development](https://github.com/Sakamoto0110/PixieLib/blob/738be5f1132ea8b63ceb669d373b1571ac039a51/docs/development.md) | Check native and managed tests separately. Editor locks the managed package. Engine carries its own native snapshot. |
| What changed between builds? | [Release and SDK procedure](https://github.com/Sakamoto0110/PixieEngine/blob/main/docs/development.md#installed-sdk-and-local-rehearsal) | Compare commit, profile, configuration, catalog hash, build ID and consumer lock. |

## First change

Use a disposable local project. Launch `PixieEditor/src/bin/Release/net10.0/PixieEditor.exe` from your workspace and choose the verified SDK directory containing `sdk.json`. Create a project, add an entity to the active document, name it `HandoverProbe` and change its X position. Record the old and new value. Undo and redo. Save, enter Play, stop, close and reopen the project. Confirm the entity and saved value survive. Keep the project path, log and revisions in the review. Avoid migration prompts on real game files during setup.

The first useful issue report contains the smallest input, expected and observed behavior, reproduction steps, selected identities, and the first failing check. File it in the owning repository. For a cross-project problem, link both issues and identify the consumer that must prove the fix.

## Repeat the Editor checks

Complete the public workspace setup first. Download [Test-Handover.ps1](Test-Handover.ps1) with the **Raw** download button into the directory above the workspace. Read the file and run the following command from the workspace root in PowerShell 7.5 or later.

```powershell
pwsh -NoProfile -File ../Test-Handover.ps1 -Workspace $PWD.Path
```

The script fails on an unexpected SDK, workspace drift, a build failure or a failing harness. It runs the product's asset, history, save-origin, prefab, atlas, spritesheet export and legacy scene checks. Expect a final `PASS` line with the revision and catalog hash. It writes normal build outputs and a new sibling folder named `pixie-check-<guid>`. Save that directory for the native exercise. It contains disposable projects. Preserve logs outside the public repository.

| Goal | Use this path |
|---|---|
| Reproduce the selected sources, edit and export a no-code game | [Workspace build](https://github.com/Sakamoto0110/PixieEngineWorkspace#build-from-source) and the checks above |
| Build a C++ module against the fixed workspace SDK and test reload | [External SDK build, load and export](NATIVE.md) |
| Exercise the Editor's own C++ build with a released host | [Editor 0.6.0.0 and Engine SDK 0.7.0.0](PUBLIC-PAIR.md) in an independent folder |
| Look up a missing planning link in an older checkout | [Source file and line map](ROUTES.md) covering all four pinned projects |
| Decide which results apply to a machine or release | [Test results and limitations](VALIDATION.md) |

## Diagnose the first failure

| Symptom | First check | Recovery |
|---|---|---|
| Bootstrap rejects the root | Check `git rev-parse HEAD`, `git status --short --branch`, member pins and exact HTTPS origins. | Use the default branch in a short independent path. Do not copy a managed `.governance` directory into the reference checkout. |
| Acquisition stops or cannot prompt | Check Git connectivity, URL rewriting, public visibility of the full commit and the byte budget. | Restore direct HTTPS access in a clean session. Rerun acquisition. Preserve any dirty or mismatched checkout. |
| Catalog mismatch | Hash the archive and `sdk.json` separately. Inspect the manifest path and file count. | Use the archive linked by the workspace installation guide. Keep any mismatched directory for diagnosis. Renaming a package cannot fix its identity. |
| Plan or tool drift | Compare tools, output locations and members from a new preview. | Review the new plan before preparing. Use the operation ID from a write to restore generated files. |
| MSBuild cannot find the SDK | Check `dotnet --version` under Editor and the process environment. | Run the explicit locked build. For the IDE, pass verified SDK properties to a fresh process as shown below. |
| A reference to a field or test seems wrong | Verify the selected assembly, native module or package. List tests with `ctest --preset vs2026-release -N` after configuring. | Current sample names end in `-module` or `-project`. The old shared solution script is absent from the public root. Use Bootstrap.ps1. |
| Game compilation fails | Compare the authoring profile to the actual compiler, Windows SDK and CRT. | Follow the matching route above. Record the first failing component. Preserve any verified SDK and the game's current requirements. |
| Graphics or capture tests fail | Record GL version, vendor, renderer and Python interpreter selected by CMake. | Use desktop OpenGL 4.5 or the pinned software renderer in Engine CI. Install the pinned snapshot requirements in the selected Python environment. Keep new images separate from accepted references. |

To launch a **new** Visual Studio process for inspection after verification, run this in the same PowerShell session. Retain the SDK selection returned by verification. Use the standalone member commands for builds. Generated native wrappers also require an existing absolute `CompositionBuildRoot` under the selected output location.

```powershell
foreach ($entry in $verified.SdkProperties.GetEnumerator()) {
    Set-Item -LiteralPath ('Env:' + $entry.Key) -Value $entry.Value
}
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$ide = & $vswhere -latest -products '*' -find 'Common7/IDE/devenv.exe' | Select-Object -First 1
if (!$ide) { throw 'Visual Studio IDE not found.' }
& $ide $verified.Filter
```

## Recover unpublished work

Public setup does not require any private source. The separately delivered **private recovery ZIP** holds an offline snapshot of Engine, Editor and the compiler worktree. Use only a trusted copy. Compare the ZIP digest with the separate delivery receipt. Review the script before running it in a new, short local directory. The script verifies both Git bundles and each file, creates three new clones, restores stashes in order and removes its temporary bundle remotes.

```powershell
Get-FileHash ./Pixie-Private-Recovery-2027-01-01.zip -Algorithm SHA256
Expand-Archive ./Pixie-Private-Recovery-2027-01-01.zip -DestinationPath ./private-transfer
./private-transfer/Restore.ps1
```

Run these commands in each recovered clone. Expect 51 changes and three stashes in Engine, 27 changes and one stash in Editor, five changes and no separate stash in EditorCompiler. Compare paths and base IDs against the private manifest. The Editor worktrees originally shared one stash stack. Duplicate that stack only if the team needs another working copy.

```powershell
git rev-parse HEAD
git status --short --branch --untracked-files=all
git stash list --format="%gd %H"
git remote -v
```

The recovered originals stay private. Review the Engine rendering, character, camera and SDK changes alongside tests and license notices. Review the Editor viewport and document changes separately. Compare the compiler worktree at `cc421c1` with `827b924` before bringing over its later edits. Avoid applying stashes over live changes. For a new snapshot, inventory every working tree using `git worktree list --porcelain`. Account separately for ignored data and newer work. Never use this delivery to copy accounts, private installation databases or machine configuration.

## Review and release

1. **Choose the owner.** Use the source map, read the product's own development guide and inspect the latest default branch. Record the accepted scope, a reproduction, the base commit and the reviewer in a product issue or PR. Link any shared decision by ID. The private transfer form holds personal details.
2. **Work in a separate clone.** Create a topic branch from the approved base. Confirm that the check catches the old problem. Make the smallest change and update the owning documentation in English. Respect product version rules. Engine uses a revision increment for documentation-only updates. Keep implementation and documentation in separate commits.
3. **Review the exact commit.** Run `git diff --check`, review the staged file list, run the relevant checks and inspect the diff for local paths or private data. Push only the topic branch. Open a PR against the intended base. Capture the commit and check URLs. Recheck the latest head and required reviews after changes.
4. **Integrate.** Use the repository's merge policy after all required checks pass. Verify the resulting main branch run. If a regression appears, reproduce it at the merged commit, preserve evidence and prepare a corrective or revert PR. Keep prior packages available. Record which downstream consumer still selects the earlier build.
5. **Release only within delegated permissions.** Confirm a release administrator, the approved version and the exact source. Run the [Engine candidate workflow](https://github.com/Sakamoto0110/PixieEngine/blob/main/.github/workflows/publish.yml) in candidate mode. Check the release receipt, archive and catalog digests, profile and build IDs, license inventory and a clean consumer. A release draft needs the existing matching tag and the workflow's draft option. Review before publishing. Avoid moving an existing tag or replacing released bytes. A correction gets a new version and a new consumer check.

| Repository | What to verify in CI |
|---|---|
| [Engine](https://github.com/Sakamoto0110/PixieEngine/actions/workflows/ci.yml) | Documentation and Engine Debug and Release checks. Review the separate advisory Lumen result. |
| [Editor](https://github.com/Sakamoto0110/PixieEditor/blob/827b924e2e713cb830aed9a4f64549fe356eaa1d/.github/workflows/ci.yml) | The workflow is manually dispatched on the topic revision with an approved SDK artifact, archive and catalog hashes and Inspector selection. Expect the editor job. A release ZIP alone cannot supply an Actions run ID. |
| [Inspector](https://github.com/Sakamoto0110/PixieInspector/actions/workflows/ci.yml) | Managed jobs on Linux and Windows. |
| [Lib](https://github.com/Sakamoto0110/PixieLib/actions/workflows/ci.yml) | Managed Linux and Windows jobs, MSVC, Clang and GCC with sanitizers. |

Check effective repository access using the recipient's own account. If branch or release rights are missing, continue in a fork or local clone and route the PR to the repository administrators. A public link never grants write access.

## Maintain this guide

The [PDF source](render_handover.py), commands, evidence and routing map live together on `docs/maintainer-handover`. To reproduce the PDF, use a separate checkout of this branch, Python 3.12 and `reportlab==4.4.9` in a virtual environment. Run `python render_handover.py` from that checkout. Review every page, test the 27 fields on a private copy, and open the published links without a login. Keep only the blank form in Git. Update the tested revision, hashes, results and PDF together when changing the reference environment.

## License

Pixie source, documentation, the PDF and maintenance scripts are available under the [MIT License](LICENSE). Preserve the original notices and licenses for third-party code, tools, fonts and assets. Keep completed transfer forms and private recovery data confidential.
