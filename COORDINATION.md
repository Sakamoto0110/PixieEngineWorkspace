# Shared decisions and open work

**1 January 2027** · [Maintainer guide](README.md) · [Engine planning](https://github.com/Sakamoto0110/PixieEngine/blob/main/TODO.md)

This is a public snapshot of the shared planning records for the four pinned projects. Use it to reproduce work, identify the next check and route decisions. It grants no repository privileges. The installed workspace keeps its own policy and active records under `.governance/workplaces/void-workplace/`. A standalone developer can perform all public setup and diagnostic work without that folder.

## Shared decisions

- **Ownership follows the affected contract.** Engine owns the ABI, native runtime, SDK inventory and exporter. Editor owns project documents, authoring, history and SDK selection. Inspector owns widget and binding behavior. Lib owns shared primitives. The consuming project must demonstrate adoption separately.
- **Preserve identifiers.** ROADMAP records the outcome and acceptance criteria. TODO carries the accepted work and gates. TASKLIST decomposes large items. A passing subtask does not close a parent. Keep proposals, measured results and approval separate.
- **Resolve missing context in writing.** Use a [workspace issue](https://github.com/Sakamoto0110/PixieEngineWorkspace/issues) for a shared decision. Cite the ID, affected repositories, evidence, proposed disposition, reviewer and remaining limits. Record the decision in the owning documentation through review. Until then preserve the last published contract, freezes and unaccepted scope. A repository maintainer can triage and nominate a reviewer without consulting a private chat.
- **Keep the D09 distribution policy in force.** See [the Engine decision](https://github.com/Sakamoto0110/PixieEngine/blob/main/ROADMAP.md#d09-glfw-distribution). Use the approved binary layout. Escalate a proposed change to the release authority.
- **Keep private records private.** Use individual accounts. Assign repository administration and release approval to named people in the organization's private records. Check access by opening a branch and reviewing its checks. Use the release workflow's candidate mode for a separately approved rehearsal. Do not publish the completed form, credentials, unpublished assets or raw workstation state.

## PIXIE-053

**Inspector fields and interactions · scope needs expansion.** Inventory labels, units, ranges, defaults, disabled states and conditional fields. For each field identify the metadata, Editor and widget owner. Record a decision per field before changing the contract. Prove changes with single and multiple selections, cancel, history, persistence and native readback.

## PIXIE-054

**Chaining and manual locks · integrated locally, visual review outstanding.** Exercise Shape and Collider dimensions on the same objects, edit a chained value, lock the field, change selection and undo. Record the visible affordance, values and reviewer decision. A binding dump alone cannot establish this outcome.

## PIXIE-055

**Entity controls and C++ components · local implementation checked, independent review outstanding.** Reproduce create, attach, rebuild and Play with a clean consumer. Verify source preservation and input events, then compare the behavior after reopening. Use the SDK's native compiler contract.

## PIXIE-056

**Editor consolidation · keep the sequence.** Use the [design context](https://github.com/Sakamoto0110/PixieEngine/blob/main/docs/proposals/editor-authoring-consolidation.md) alongside these gates.

| Block | Next evidence or disposition |
|---|---|
| A1–A3 · tasks 225 and 227 open | Exercise creation, source navigation, callback generation without controller prerequisites, Get/TryGet, code preservation and attachment in Debug and Release. Record the first working example and independent review. |
| B · Editor 228 | Reproduce the middle-button camera jump before changing gestures. Record a stable drag with no jump. Preserve the UX review gate. |
| C | Reconcile the World and independent Scene transition with Editor's document owner. Prove destination, save and reload separately. |
| D · task 230 open | Complete the 053 inventory and review target rules before applying changes. |
| E · Editor 231 | Reconcile presets, Session controls and viewport decisions after the earlier gates. |
| F · task 232 open | Narrow the later diagnostics and asset work to an accepted slice, or record deferral. |
| G · task 233 open | Repeat the integrated exercise on regular outputs and link per-slice evidence and review decisions. |

## PIXIE-060

**SDK, runtime and Editor separation · in progress.** The public workspace builds Editor against an installed SDK. Engine source, the game SDK chosen at launch, the exported runtime and the managed workstation selection can all differ. Record each identity separately.

| Phase | Evidence to reconcile |
|---|---|
| B0 · task 242 | Match the extraction decisions, remaining contract gates and provenance to the current source before changing interfaces. |
| K01 | Verify native ABI, profile metadata and consumer configuration outside an Engine checkout. |
| K02 · Editor 247 | Check package selection, authoring and exported runtime closure with the same SDK identity. |
| B6–B8 · task 248 and Inspector 249 | Repeat external consumer and adapter checks with explicit artifacts. Test the selected Inspector pair independently. |
| K03 · tasks 251 and 256 | Task 251 retains external fixture and regression work. Task 256 recorded G6 for specific historical candidates. That approval does not transfer to a new package. |

## PIXIE-061

**Native parenting · in progress.** Check parent relationships, transforms and stable identity through save, load and Play/Stop. Record invalid-parent handling and confirm the Editor and runtime agree before closing shared work.

## Other work to reconcile

- **PXW-001** covers documentation coordination. Public availability does not demonstrate activation of a private installation.
- **PXW-002 through 004** cover atlas persistence, asset previews and spritesheet authoring. Local implementation is recorded. Recheck in the target consumer before relying on any newer package.
- **PXW-005** concerns private development tooling. Keep it outside the public build. Launch evidence does not establish interactive HUD acceptance.
- **Engine 062–065** remain listed as planned in the reviewed baseline. Compare input binding, 3D lines, standalone controls and static model import with existing code and tests before implementing anything. In particular inspect `LineRenderer3D` and `LoadModelGlb`. Record the missing behavior and one failing test first.
