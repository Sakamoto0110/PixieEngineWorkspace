"""Rebuild the public handover with Python 3.11+ and reportlab 4.4.9."""
from pathlib import Path
from textwrap import dedent
from reportlab.lib.colors import HexColor
from reportlab.lib.pagesizes import A4
from reportlab.lib.utils import simpleSplit
from reportlab.pdfgen.canvas import Canvas

ROOT = Path(__file__).resolve().parent
BASE = "https://github.com/Sakamoto0110/"
WS = BASE + "PixieEngineWorkspace/"
DOC = WS + "blob/docs/maintainer-handover/"
PIN = "ad37dc08a29bde1d0d48ecc157f36d174b04b4c5"
SETUP = WS + "blob/" + PIN + "/README.md"
GUIDE = DOC + "README.md"
DECISIONS = DOC + "COORDINATION.md"
PROOF = DOC + "VALIDATION.md"
CODE = DOC + "NATIVE.md"
CATALOG = "2024e2987c628fe870bc970704cccbd5043e2ee17e1a94c8c2ebcf90edd2b472"
ARCHIVE = "210c245ff4ca5986ada48abcc7b9cabe56a5a7a3dbb12fdda8e4e496f1438e30"
C = Canvas(str(ROOT / "Pixie-Maintainer-Handover.pdf"), pagesize=A4, invariant=1)
C.setTitle("Taking over Pixie | Maintainer handover")
C.setAuthor("Pixie Engine Workspace")
C.setSubject("Public Windows build, independent verification and private transfer record")
W, H = A4
M, R = 43, W - 43
INK, BODY, TEAL, FAINT, LINE, DIM, GOLD = (
    "#142F43", "#244055", "#006C67", "#EAF6F3", "#CEE0E2", "#536B77", "#E7B756")
FONT, BOLD, MONO = "Helvetica", "Helvetica-Bold", "Courier"
TOTAL = 13
page = 0
y = 0


def box(x, top, width, height, color):
    C.setFillColor(HexColor(color))
    C.rect(x, H-top-height, width, height, fill=1, stroke=0)


def text(x, top, value, size=11, style=FONT, color=BODY, right=R):
    assert x + C.stringWidth(value, style, size) <= right + .8, (page, value)
    C.setFillColor(HexColor(color))
    C.setFont(style, size)
    C.drawString(x, H-top-size, value)


def jump(x, top, title, dest, size=10, color=TEAL):
    text(x, top, title, size, BOLD, color)
    width = C.stringWidth(title, BOLD, size)
    box(x, top+size+2.5, width, .55, color)
    rect = (x-1, H-top-size-5, x+width+2, H-top+2)
    if isinstance(dest, int):
        C.linkRect("", f"p{dest}", rect, relative=0, thickness=0)
    else:
        C.linkURL(dest, rect, thickness=0)


def start(section, title, lead):
    global page, y
    if page:
        print("Page", page, "body ends", round(y))
        assert y <= 780, (page, y)
        C.showPage()
    page += 1
    C.bookmarkPage(f"p{page}")
    C.addOutlineEntry(title, f"p{page}", level=0)
    box(M, 788, R-M, .8, LINE)
    text(M, 799, "PIXIE ENGINE WORKSPACE     /     MIT     /     1 JAN 2027", 8.6, BOLD, DIM)
    text(R-43, 798, f"{page:02}  /  {TOTAL}", 9, BOLD, TEAL)
    if page == 1:
        return
    box(M, 32, 12, 12, TEAL)
    text(M+20, 33, "PIXIE   /   MAINTAINER HANDOVER", 9, BOLD, INK)
    jump(R-44, 32, "Contents", 1, 9.5)
    box(M, 57, R-M, 1, LINE)
    text(M, 77, section.upper(), 9.5, BOLD, TEAL)
    text(M, 97, title, 25, BOLD, INK)
    y = 139
    para(lead, size=11.6, gap=13)


def para(value, size=11, gap=12):
    global y
    for line in simpleSplit(value, FONT, size, R-M-1):
        text(M, y, line, size)
        y += size * 1.37
    y += gap


def head(title):
    global y
    y += 6
    text(M, y, title, 14, BOLD, INK)
    y += 23


def code(value, size=9.25):
    global y
    lines = dedent(value).strip().splitlines()
    height = 20 + len(lines) * (size + 4)
    box(M, y, R-M, height, "#F0F4F6")
    box(M, y, 2, height, TEAL)
    for i, line in enumerate(lines):
        text(M+11, y+9+i*(size+4), line, size, MONO, INK, R-7)
    y += height + 12


def row(label, body, width=133):
    global y
    lines = simpleSplit(body, FONT, 10.7, R-M-width-1)
    box(M, y, R-M, .6, LINE)
    text(M, y+10, label, 10.6, BOLD, TEAL, M+width-4)
    for i, line in enumerate(lines):
        text(M+width, y+10+14*i, line, 10.7)
    y += 20 + 14*len(lines)


def note(label, body):
    global y
    lines = simpleSplit(body, FONT, 10.6, R-M-30)
    height = 43 + len(lines)*14
    y += 7
    box(M, y, R-M, height, FAINT)
    text(M+14, y+10, label, 10.5, BOLD, TEAL)
    for i, line in enumerate(lines):
        text(M+14, y+29+i*14, line, 10.6)
    y += height+9


def links(a, target, b=None, other=None):
    global y
    y += 6
    jump(M, y, a, target)
    if b:
        jump(M+263, y, b, other)
    y += 24


start("", "Taking over Pixie", "")
box(0, 0, W, 278, INK)
box(M, 39, 16, 16, GOLD)
text(M+25, 41, "PIXIE  /  ENGINE WORKSPACE", 10, BOLD, "#FFFFFF")
text(M, 103, "Taking over Pixie", 38, BOLD, "#FFFFFF")
text(M, 165, "A maintainer's guide to the Windows build", 17, FONT, "#CBEBE7")
text(M, 190, "and the first change you can verify yourself.", 17, FONT, "#CBEBE7")
text(M, 243, "1 JANUARY 2027     /     WINDOWS x64     /     FOUR REPOSITORIES", 9.2, BOLD, "#FFFFFF")
y = 308
head("Start with a clean checkout")
para("You can fetch the source, install the exact SDK, build and test a disposable game using public inputs. Start on page 3. Keep the existing development machine and any unfinished work separate.", 12)
links("Open the tested setup on GitHub", SETUP, "Open the live maintenance guide", GUIDE)
head("Choose a route")
items = ["How the system fits together", "Prepare a clean checkout", "Prove the SDK identity",
         "Build the four projects", "Verify an edit and export", "Compile a native game",
         "Choose the next change", "Diagnose a failure", "Recover private work",
         "Review and publish", "License and notices", "Record the transfer"]
for i, label in enumerate(items):
    x = M + (i//6)*264
    top = y + (i%6)*34
    text(x, top, f"{i+2:02}", 10.5, BOLD, TEAL)
    jump(x+26, top, label, i+2, 10.5, INK)
y += 205
note("Two levels of access", "Reading, building and testing use public inputs. Pushing, approving releases and recovering private work require the appropriate team access. Keep a completed copy of page 13 private.")

start("01   /   Ownership", "How the system fits together",
      "A game contains a project, authored scenes, assets and optional C++ code. Editor changes those files. Engine runs the game both inside Editor and in the standalone player.")
row("Workspace", "Commit ad37dc0 records the integration. workplace.json lists members, composition.json fixes source and SDK identities, and recipes/solution.json defines the solution.")
row("Engine   131d4ed", "World, rendering, physics, C API, SDK, player and exporter. Start with PixieEngine/docs/architecture.md. Read public headers for callable API details.")
row("Editor   827b924", "Project selection, viewport, authoring, undo and redo, save and session recovery. Start with PixieEditor/docs/handbook.md.")
row("Inspector   73a8224", "Shared property views, field discovery, validation and bindings. Read PixieInspector/docs/modules/core/REFERENCE.md.")
row("Lib   738be5f", "C++ and C# primitives, layout, math and events. Read PixieLib/docs/layout.md. Test both languages after a layout change.")
head("Follow a position edit")
para("Inspector presents the field. Editor applies the value and records history. The selected Engine SDK updates the World and draws a frame. Compare the field, viewport and saved value to narrow a fault. Play and Stop may replace the World. Reacquire borrowed handles after replacement.")
note("Confirm what the consumer loaded", "Editor uses Inspector and ImGui packages 0.4.0 and managed PixieLib 0.2.0. Engine has a native Lib snapshot. A sibling source change reaches a consumer only when that consumer selects it. Record the actual lock and SDK identity.")
links("View the four full commit IDs", WS+"blob/"+PIN+"/composition.json", "Trace ownership in the guide", GUIDE+"#find-the-code")

start("02   /   Source", "Prepare a clean checkout",
      "Use a short path on a local Windows x64 volume. Start outside other Git repositories and avoid junctions. Open PowerShell 7.5 or later and keep this session for pages 3 through 5.")
head("Install the prerequisites")
para("Use Git, Python 3.11+, Visual Studio 2026 with MSBuild, x64 C++ tools, Windows SDK 10.0.26100.0 and bundled CMake 4.2+. Install .NET SDK 10.0.403 exactly and .NET Framework 4.8.1 for the second managed Lib test. The CPU needs AVX2, FMA and F16C. Graphics tests use desktop OpenGL 4.5.")
para("For a side-by-side .NET installation, set DOTNET_ROOT to the folder with the expected dotnet.exe and put it first on PATH. Verify dotnet --version from PixieEditor after acquisition. Editor disables roll-forward.")
head("Inspect the tested snapshot")
code("""
    $ErrorActionPreference = 'Stop'
    $PSNativeCommandUseErrorActionPreference = $true
    git clone https://github.com/Sakamoto0110/PixieEngineWorkspace.git
    Set-Location ./PixieEngineWorkspace
    $revision = 'ad37dc08a29bde1d0d48ecc157f36d174b04b4c5'
    git switch --detach $revision
    git status --short --branch
    $inspection = ./Bootstrap.ps1 -Action inspect -Revision $revision
    $inspection | Format-List Revision, State, Pins, Missing, Packages
""")
head("Acquire the four members")
para("Review Bootstrap.ps1 and the four source pins. A fresh root reports missing_sources. This example permits up to 1.8 billion bytes for source acquisition. Allow separate space for tools, packages, fixtures and native compilation.")
code("""
    $budget = 1800000000L
    ./Bootstrap.ps1 -Action acquire -Revision $revision -SourceBytes $budget
""")
note("Preserve the reference", "Acquisition creates shallow detached checkouts. A retry can reuse completed members. If one contains changes, preserve it and use another clean path. Keep development on a distinct branch or clone.")
links("Copy the setup commands", SETUP+"#prepare-a-fresh-clone", "Troubleshoot prerequisites", 9)

start("03   /   Integration", "Prove the SDK identity",
      "The public Engine 0.6.0.0 release ZIP has a different catalog. Use the exact SDK inside the linked public CI archive. Check both hashes before using any files.")
links("Download the verified archive", BASE+"CatgirlsCalibrator/releases/download/catgirls-ci-inputs-20261219-210c245ff4ca/catgirls-calibrator-ci-inputs.zip", "Copy the installation commands", SETUP+"#install-the-pinned-sdk")
code("Archive SHA-256\n"+ARCHIVE+"\nSDK catalog SHA-256\n"+CATALOG,9.9)
para("Extract to an empty temporary directory. Copy only SDKs/PixieEngine/0.6.0.0 to SDKs/public/0.6.0.0/1db5853b-2024e298 under the workspace. Keep sdk.json directly inside that directory. Preserve any existing installation.")
code("""
    $pin = $inspection.Packages | Where-Object id -EQ 'engine-sdk'
    $manifest = (Resolve-Path -LiteralPath $pin.manifest).Path
    if ((Get-FileHash $manifest).Hash -ine $pin.sha256) { throw 'Wrong SDK' }
    $sdk = Split-Path -Parent $manifest
    python -B ./PixieEngine/scripts/sdk/verify_sdk.py $sdk
    $review = ./Bootstrap.ps1 -Action preview -Revision $revision
    $review | Format-List PlanId, Members, Drift, Packages, Tools, Changed, Files, Bytes
""")
head("Review the output before preparing")
para("Expect 754 files verified. Check the tools, SDK identity, empty drift and planned outputs. If any input changes, preview again. Use the resulting plan ID once the paths are correct.")
code("""
    $prepared = ./Bootstrap.ps1 -Action prepare -Revision $revision -PlanId $review.PlanId
    $verified = ./Bootstrap.ps1 -Action verify -Revision $revision
    $verified | Format-List State, Drift, Changed, Projects, Filtered
    dotnet sln $verified.Solution list
    dotnet sln $verified.Filter list
""")
note("Expected result", "Verify reports unchanged, zero drift, 110 solution projects and 70 filtered projects. Save the first OperationId. The restore action on page 9 affects generated integration output only.")
start("04   /   Build", "Build the four projects",
      "Use the verified SDK and locked dependencies for Editor. Build Inspector and Lib separately so that failures identify a specific producer. Run the blocks below at the workspace root.")
head("Managed projects")
code("""
    & ./PixieEditor/eng/build.ps1 -SdkRoot $sdk -CatalogSha256 $pin.sha256 -Locked
    dotnet build ./PixieInspector/PixieInspector.slnx -c Release -m:2
    dotnet build ./PixieLib/dotnet/PixieLib.slnx -c Release -m:2
    dotnet run --project ./PixieInspector/hosts/TerminalHost/TerminalHost.csproj `
        -c Release --no-build -- --dump
    dotnet run --project ./PixieLib/dotnet/PixieLib.Tests -c Release -f net10.0 --no-build
    & ./PixieLib/dotnet/PixieLib.Tests/bin/Release/net481/PixieLib.Tests.exe
""",9.15)
row("Inspector", "All seven groups should report ok. The last line shows 36/36. The combined result is 108/108.")
row("Lib", "Expect all checks passed for both .NET targets. Follow the native build section for the separate pixie_tests CTest case.")
row("Editor", "Expect a Release executable under PixieEditor/src/bin/Release/net10.0. The project SDK selected at launch is an independent choice.")
head("Engine and native Lib")
para("Use the native commands linked below for the DLL, player, exporter and native Lib checks. For Engine test coverage, open a VS 2026 developer shell in PixieEngine. Use a fresh build directory and activate a Python environment before configuring.")
code("""
    python -m pip install -r scripts/requirements-snapshots.txt
    cmake --preset vs2026
    cmake --build --preset vs2026-release
    ctest --preset vs2026-release --no-tests=error --output-on-failure
""")
para("Repeat the build and test commands with vs2026-debug for an Engine change. Expected sample tests include boids-module and boids-project. CI uses Ninja and software OpenGL. Hardware performance needs a separate measurement.")
links("Native build commands", SETUP+"#build-from-source", "Full Engine checks", BASE+"PixieEngine/blob/main/docs/development.md#checks-before-a-commit")

start("05   /   Editor", "Verify an edit and export",
      "Keep a new disposable project outside the SDK. The automated path checks stored state and rendered results. The interactive path checks what a developer sees and controls.")
head("Automated check")
para("Download Test-Handover.ps1 beside the workspace. Review it, then run this command at the workspace root. It verifies the prepared state, builds two test runners and writes test projects into a unique sibling folder.")
code("""
    pwsh -NoProfile -File ../Test-Handover.ps1 -Workspace $PWD.Path
""")
para("Expect a final PASS with the revision and SDK catalog hash. Keep the disposable directory printed at the start for the native example on page 7. No project belonging to a developer is used as a fixture.")
links("Open the test script", DOC+"Test-Handover.ps1", "Read the verification record", PROOF)
head("Interactive exercise")
row("01   Open", "Run PixieEditor.exe from the Release directory on page 5. Choose SDK and select the directory containing the verified sdk.json.")
row("02   Create", "Choose New project and use an empty directory. Check the starter circle named shape and the Editing state.")
row("03   Edit", "Select shape. In Inspector, note Transform2D position x. Enter 100 and press Enter. Look for movement and a dirty marker in the title.")
row("04   Reverse", "Press Ctrl+Z and verify the old position. Press Ctrl+Y and verify 100. Save with Ctrl+S.")
row("05   Reopen", "Enter Play, stop, close and reopen the project. Confirm the saved position. Record the actual value, log and revisions in the private form.")
note("Scope of the evidence", "The automated runs include undo, redo, Play/Stop, save and reopen, spritesheets and no-code export. A human operator still owns the visual and interaction assessment.")

start("06   /   Native modules", "Compile a native game",
      "The reference SDK is usable for C++ through its CMake entry point. The built-in Release command can reject the bundled runtime. Use the tested external build route for this SDK.")
head("Keep these identities together")
row("SDK", "Workspace 0.6.0.0, catalog 2024e298, identity contract 1. Use authoring / Release for the module and shipping / Release for the export.")
row("Compiler", "MSVC 19.51.36260.0, Windows SDK 10.0.26100.0, Ninja Multi-Config. The default Visual Studio compiler may have a different build number.")
row("Input", "Copy history-order/v1-play from the disposable test folder. The guide uses the copy so project adoption cannot change a real game.")
head("Build, load and distribute")
para("1. Follow the native guide to verify the toolchain helper and its manifest. The helper downloads hash-checked Microsoft tools into a new local folder and selects them in the current process.")
para("2. Run the SDK's PixieAddCode.cmake on the copy. Configure the authoring target, then build V1Play.exe and V1Play-module.dll in Release.")
para("3. Run pixie-export against the same SDK. Check the shipping manifest and absence of development-only files. Use the Editor reload test to reject a missing module, load valid candidates and check rendered Inspector pixels.")
note("Recognize the runtime refusal", "The Editor's contract 1 Release check observed CRT 14.51.36247, below the required compiler build 36260. Keep the check intact. The separate SDK route passed compilation, module reload and export. Preserve the refusal in a product issue.")
note("Using the integrated build command", "For an end-to-end build inside Editor, use the separate tested public pair, Editor 0.6.0.0 with Engine SDK 0.7.0.0. Follow the public pair guide on page 11 in an isolated folder. Keep the workspace SDK unchanged.")
links("Copy the tested native commands", CODE, "See the limits of the tests", PROOF)

start("07   /   Planning", "Choose the next change",
      "Read the public decision register before choosing a cross-project task. It includes the transferred planning IDs, their current evidence and the review still needed.")
row("053 and 054", "Inventory Inspector field rules. Demonstrate chained dimensions, manual locks and history with multiple selections. Retain the visual review requirement.")
row("055 and 056", "Check a C++ component from creation to independent review. Preserve the ordered gates for gestures, document changes, fields and diagnostics.")
row("060 and 061", "Reconcile SDK, runtime and Editor release evidence. Separately verify parent identity, transforms, save, reload and Play/Stop.")
row("062 to 065", "Compare planned window input, dynamic lines, standalone controls and model import with existing Engine code. Capture the missing behavior before starting another implementation.")
row("Workspace", "Atlas, preview and sprite work have local evidence. Keep private development tooling outside the standalone build. Confirm adoption in the consumer that matters.")
head("A concrete first assignment")
para("Start in a disposable project. Repeat page 6. If it passes, record the selected SDK, history and reopen outcomes in the review. For the next investigation, isolate the first failing independent-scene or module-build assertion in the published verification record.")
para("File the smallest reproduction with the project that owns the failing behavior. State expected and actual values, the first divergent step, source and package identities, and how to tell when the issue is fixed. For a shared decision link both repositories and name a reviewer.")
note("Decision trail", "ROADMAP defines outcomes. TODO records scope and gates. TASKLIST decomposes the work. A passing child does not close its parent. Keep D09 and any outstanding UX gates in force.")
links("Shared decision register", DECISIONS, "Engine planning", BASE+"PixieEngine/blob/main/TODO.md")

start("08   /   Troubleshooting", "Diagnose a failure",
      "Stop at the first failing command. Keep the exact error, commit and tool versions. Compare against the reference before changing source, dependencies or user settings.")
row("Sources missing", "Expected before acquisition. If it persists, inspect the four exact HTTPS origins, source budget and commit availability. Remove URL rewrites from the test shell. Preserve dirty checkouts elsewhere.")
row("Wrong SDK", "Check the two hashes on page 4. A 763-file catalog belongs to another build. Preserve the mismatch and install the 754-file catalog into a fresh workspace.")
row("Plan changed", "Run preview again. Compare members, tool paths, drift, outputs and sizes. Supply the new PlanId only after review.")
row("Restore failure", "Check dotnet --version inside Editor, the package lock and NuGet.org access. Confirm the exact SDK properties are visible to the process that launches the IDE.")
row("Graphics failure", "Record GL_VERSION and GL_RENDERER. Use an OpenGL 4.5 desktop. For CI parity, use the pinned Mesa version in the Engine workflow. Identify software rendering in the report.")
row("No matching test", "Run ctest -N with the same preset. Use boids-module, flocks-module and particles-module. Editor harnesses are executables with explicit modes.")
row("C++ rejected", "Compare compiler, CRT, architecture and Windows SDK against the selected authoring profile. Use page 7. Preserve project and package identities.")
head("Undo a generated workspace")
para("Use the OperationId saved from the preparation that wrote files. This restores integration outputs only. Source edits, user projects and SDK installations need their own recovery.")
code("./Bootstrap.ps1 -Action restore -OperationId $prepared.OperationId")
links("Review the setup procedure", SETUP, "Check independent validation", PROOF)

start("09   /   Continuity", "Recover private work",
      "The public baseline is sufficient for development. Use the separate private recovery archive only when taking over the unpublished changes listed below. It contains source and Git history.")
row("Engine", "Base 131d4ed. 22 modified and 29 untracked files plus three stashes. Character rigs, camera, rendering, collisions, SDK packaging and tests belong to this review. Retain third-party notices.")
row("Editor", "Base 827b924. 24 modified and three untracked files plus one stash. Review viewport behavior, document selection, undo and session recovery.")
row("Editor compiler", "Base cc421c1. Four modified files and one new file. Compare BuildToolchain.cs with the later Editor source before porting changes. The shared stash is recovered once.")
head("Restore into new directories")
para("Receive Pixie-Private-Recovery-2027-01-01.zip through an approved private channel. Compare its SHA-256 with the digest delivered separately. Extract to a short local path, review manifest.json and Restore.ps1, and run the script in PowerShell 7.5 with Git available.")
code("""
    Get-FileHash ./Pixie-Private-Recovery-2027-01-01.zip
    # From the extracted directory
    ./Restore.ps1
    # Repeat inside each new recovered repository
    git status --short --untracked-files=all
    git stash list
    git remote -v
""")
para("Expect 51, 27 and 5 changed paths, respectively. The three restored copies have no remotes. Reconcile each change on a private branch before bringing any individual patch to review. Keep stashes separate from the working edits.")
note("Recovery rehearsal", "A fresh offline restore reproduced all 83 entries byte for byte and the four original stash commit IDs. Ignored files, credentials, private governance databases, other branches and later edits are outside this snapshot.")
links("Recovery and inventory instructions", GUIDE+"#recover-unpublished-work", "Shared planning summary", DECISIONS)

start("10   /   Delivery", "Review and publish",
      "Start a separate clone of the owning repository. Check its default branch, version file and required reviews. The tested workspace pins stay intact until an integration update is approved.")
head("From a change to a reviewed commit")
para("Record the base and one acceptance test. Create a topic branch. Reproduce the issue, change the smallest responsible component and repeat the test. Keep code and documentation commits separate. Write both in English.")
code("""
    git status --short --branch
    git fetch origin main
    git switch -c docs/first-maintenance-change origin/main
    # Edit the selected guide and follow the repository version rules
    git diff --check
    pwsh -File ./checkdocs.ps1
""")
para("The example assumes a clean Engine development clone. Review the staged diff and use the approved contributor identity. Open a pull request. Check the head SHA after every change and wait for all required checks and reviews. Verify main again after merging.")
row("Engine", "Documentation plus Engine Debug and Release. The separate Lumen route is advisory. Use the maintenance guide for required checks in the other repositories.")
row("Editor", "Use the approved SDK and Inspector inputs for the Editor workflow. Record the selected catalog. Verify generated artifacts before using them.")
row("Inspector and Lib", "Both run managed checks on Linux and Windows. Lib also runs native MSVC, Clang and GCC checks.")
head("When an approved release is due")
para("Start with the candidate workflow. Compare the archive and catalog hashes, version, source, profile and consumer lock. Confirm the target tag before drafting. If validation fails, keep the prior release available and correct the issue through review.")
links("Delivery and rollback details", GUIDE+"#review-and-release", "Tested public Editor and SDK pair", DOC+"PUBLIC-PAIR.md")

start("11   /   Distribution", "License and notices",
      "Pixie source code, documentation, the blank handover form and the companion scripts are available under the MIT License. Keep the following license text with redistributed copies.")
license_parts = (ROOT / "LICENSE").read_text(encoding="utf-8").strip().split("\n\n")
head(license_parts[0])
for part in license_parts[1:]:
    para(part.replace("\n", " "), size=11, gap=15)
note("Third-party material", "Retain the applicable notices for libraries, tools, fonts, assets and other dependencies. Check each product's dependency inventory and the notices in the actual package you distribute. The private transfer form can contain personal information. Keep completed copies private.")
links("Read the license on GitHub", DOC+"LICENSE", "Go to the transfer form", 13)

start("12   /   Private copy", "Record the transfer",
      "Use a private copy for names, access checks and review decisions. Record the actual results. Approval to distribute a release stays with the designated authority until reassigned.")
y = 192


def fields(section, rows):
    global y
    text(M, y, section, 10.8, BOLD, TEAL)
    y += 15
    for cols in rows:
        gap = 9
        width = (R-M-(len(cols)-1)*gap)/len(cols)
        for n, (key,label) in enumerate(cols):
            x = M + (width+gap)*n
            text(x, y, label, 8.5, BOLD, DIM, x+width)
            C.acroForm.textfield(name=key, tooltip=label, x=x, y=H-y-30,
                width=width, height=17, fontSize=8.1, fontName=FONT,
                borderWidth=.55, borderColor=HexColor("#85AAA9"),
                fillColor=HexColor("#F4FAF9"), textColor=HexColor(INK),
                maxlen=220, forceBorder=True)
        y += 32
    y += 0


fields("People", [[("outgoing","Outgoing contact or delegate"), ("incoming","Incoming maintainer"),
    ("effective","Effective date")],[("reviewer","Reviewer and escalation contact")]])
fields("Scope and access", [[("ownership","Repositories and responsibilities"),("retained","Retained decisions")],
    [("commits","Source access"),("ci","CI and artifacts"),("pending","Pending permissions")]])
fields("Continuity", [[("engine","Engine recovery and owner"),("editor","Both Editor copies and owner")],
    [("records","Private records and recovery references")]])
fields("Environment", [[("revision","Workspace commit"),("editorId","Editor version and source")],
    [("manifest","SDK catalog SHA-256")],[("verified","Verification result and native compiler")]])
fields("Demonstration", [[("reopened","Reopened value and result"),("evidence","Evidence reference")],
    [("checks","Remaining checks and review owner")]])
fields("Next action", [[("task","Task ID"),("owner","Responsible person"),("review","Review date")],
    [("acceptance","Acceptance check"),("blocker","Unresolved blocker")]])
fields("Decision", [[("scope","Accepted scope and conditions")],
    [("depart","Outgoing or delegated acknowledgement"),("arrive","Incoming acknowledgement")]])
print("Page", page, "body ends", round(y))
assert page == TOTAL and y <= 780, y
C.save()
