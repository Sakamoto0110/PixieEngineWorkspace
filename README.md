# Maintaining Pixie

**Windows x64 · 1 January 2027** · [Download the fillable handover](Pixie-Maintainer-Handover.pdf) · [Decisions and open work](COORDINATION.md)

Start with a **new clone of the default branch**. This documentation branch is for reading. Running setup here will fail because the bootstrap files live on `main`. Keep this page open while you follow the [tested workspace instructions](https://github.com/Sakamoto0110/PixieEngineWorkspace/blob/ad37dc08a29bde1d0d48ecc157f36d174b04b4c5/README.md). The exact four member commits and SDK catalog are in [composition.json](https://github.com/Sakamoto0110/PixieEngineWorkspace/blob/ad37dc08a29bde1d0d48ecc157f36d174b04b4c5/composition.json).

## Your first session

1. Install the listed tools. Use a short path on a local Windows disk, outside other repositories and junctions. Check `dotnet --version` inside PixieEditor after acquisition. Expect **10.0.403**. Keep the same PowerShell session for all the setup blocks.
2. Inspect, acquire, install the SDK and verify the solution. Confirm **754 SDK files**, **110 projects**, **70 filtered projects**, and `unchanged` on a second preview. Check the catalog even if the ZIP says 0.6.0.0. The separate Engine release has 763 catalog entries and does not match.
3. Build the four members. Expect 36 Inspector bindings, two managed Lib test passes and a native Lib CTest pass. The shorter Engine build in the setup guide skips its tests. Use the [Engine developer checks](https://github.com/Sakamoto0110/PixieEngine/blob/main/docs/development.md#checks-before-a-commit) for changes to Engine.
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
