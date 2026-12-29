# Independent workspace

Clone this repository directly into the desired workspace directory.
The root records the integration. Each member keeps its own repository and
origin. Only workplace.json declares membership. The exact source commits,
package manifests and digests are in composition.json.

## Prepare a fresh clone

Use Windows, PowerShell 7.5+, Git, Visual Studio 2026 with MSBuild and the x64
C++ and CMake components, CMake 4.2+, Python 3 and the required .NET SDK.
Review the root commit and Bootstrap.ps1 before running it. No VAW installation
is required. On an installed workspace use the VAW composition command.

1. Run `./Bootstrap.ps1` for offline inspection. Review Revision, Pins,
   Members, Missing and Packages. Set `$revision` to the approved full
   workspace commit. Check access to every required product commit.
2. To fetch missing members, assign an approved positive byte budget to
   `$budget` and run `./Bootstrap.ps1 -Action acquire -Revision $revision -SourceBytes $budget`.
   Existing checkouts must be clean and match the pins. A retry reuses
   completed members. Provision the listed SDKs separately.
3. Run `$review = ./Bootstrap.ps1 -Action preview -Revision $revision`.
   Inspect `$review`, its tools, dependencies, output files and sizes.
4. After approval run `./Bootstrap.ps1 -Action prepare -Revision $revision -PlanId $review.PlanId`.
   Record the returned OperationId. Run `./Bootstrap.ps1 -Action verify -Revision $revision`
   and open the solution in Integration. To undo that operation, run
   `./Bootstrap.ps1 -Action restore -OperationId $operationId` with the recorded ID.

Keep the installation and all generated outputs private. Never force-add
excluded files. Preparation does not authorize builds or publication.

Build actions require separate authorization, a saved build recipe and
an absolute CompositionBuildRoot under an approved output root.

The Editor consumes the approved public SDK under SDKs/public/0.6.0.0/1db5853b-2024e298.
Use .NET SDK 10.0.403. Inspector and ImGui default to NuGet 0.4.0.
The solution includes independent Inspector sources for inspection. Local
Inspector selection is a separate build decision. The native math target
uses the Engine repository's GLM source. The Editor SDK is a package
requirement independent of the Engine source revision.

For a separately authorized build, use the Editor eng/build.ps1 with
-SdkRoot, -CatalogSha256 and -Locked. On a workstation without local
properties, use the reviewed SDK properties returned by the VAW preview
in the IDE process environment. Open Pixie.Workspace.slnx for the full
target list or Pixie.Workspace.slnf for the daily selection.
