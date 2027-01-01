#Requires -Version 7.5
# Derived from the VAW composition reader with support for a root LICENSE.
# Inspect before running.
# The default action only reports the pins, existing checkouts and missing members.
[CmdletBinding()]
param(
    [ValidateSet('inspect','acquire','preview','prepare','verify','restore')][string]$Action='inspect',
    [string]$Revision,
    [string]$PlanId,
    [string]$OperationId,
    [ValidateRange(0,[long]::MaxValue)][long]$MaxBytes=16MB,
    [ValidateRange(0,[long]::MaxValue)][long]$SourceBytes=0
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$standalone = $true
$Root = $DefinitionRoot = $PSScriptRoot
$runtimePath = 'standalone'
$Mode = 'qualified'
function Get-CompositionBootstrapBytes { return ,([IO.File]::ReadAllBytes($PSCommandPath)) }

# These observations belong to the local preview. Never serialize the returned
# object as a portable definition. In particular, sourceCommit identifies VAW.
function Get-CompositionGitState {
    param([string]$Root)
    $head = & git --no-optional-locks --no-lazy-fetch -C $Root rev-parse --verify 'HEAD^{commit}' 2>$null
    if ($LASTEXITCODE -or $head -cnotmatch '^(?:[0-9a-f]{40}|[0-9a-f]{64})$') { throw 'Missing repository commit.' }
    $changes = @(& git --no-optional-locks --no-lazy-fetch -c core.fsmonitor=false -C $Root status --porcelain=v1 --untracked-files=all 2>$null)
    if ($LASTEXITCODE) { throw 'Cannot inspect repository changes.' }
    [pscustomobject]@{
        Commit = $head
        Dirty = [bool]$changes.Count
        TrackedChanges = @($changes -cnotmatch '^\?\? ').Count
        Untracked = @($changes -cmatch '^\?\? ').Count
    }
}



# A directory lease prevents renames while a pathname is in use. Open the
# final component without following it, including dangling junctions. Use the
# volume and 128-bit file ID so an identical replacement is still a conflict.
if ($IsWindows -and -not ('VoidAgent.CompositionLease' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using Microsoft.Win32.SafeHandles;
namespace VoidAgent {
    public sealed class CompositionLease : IDisposable {
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern SafeFileHandle CreateFileW(string path, uint access, uint share, IntPtr security,
            int disposition, uint flags, IntPtr template);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern bool CreateDirectoryW(string path, IntPtr security);
        [DllImport("kernel32.dll", SetLastError=true)]
        static extern bool GetFileInformationByHandleEx(SafeFileHandle file, int kind, byte[] data, int size);
        [DllImport("kernel32.dll", SetLastError=true)]
        static extern bool SetFileInformationByHandle(SafeFileHandle file, int kind, byte[] data, int size);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern uint GetFinalPathNameByHandleW(SafeFileHandle file, StringBuilder path, int length, int flags);
        static byte[] ReadInfo(SafeFileHandle handle, int kind, int size) {
            var bytes = new byte[size];
            if (!GetFileInformationByHandleEx(handle, kind, bytes, size))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            return bytes;
        }
        public static void CreateDirectory(string path) {
            if (!CreateDirectoryW(@"\\?\" + path, IntPtr.Zero))
                throw new IOException("Cannot reserve directory " + path, new Win32Exception(Marshal.GetLastWin32Error()));
        }
        SafeFileHandle handle;
        FileStream reader;
        public string Id { get; private set; }
        public long Length { get; private set; }
        public string Stamp { get; private set; }
        public byte[] ReadBytes() {
            reader.Position = 0;
            byte[] data = new byte[Length];
            reader.ReadExactly(data);
            return data;
        }
        public static void DeleteEmptyDirectory(string path, string expectedId) {
            // Reopen for DELETE and compare on that exact handle. Disposition
            // fails if another owner added children or still holds the folder.
            using (var dir = Open(path, true, 0, true)) {
                if (dir == null || dir.Id != expectedId) throw new IOException("Changed directory " + path);
                if (!SetFileInformationByHandle(dir.handle, 4, new byte[]{1}, 1)) // FileDispositionInfo
                    throw new IOException("Cannot remove directory " + path, new Win32Exception(Marshal.GetLastWin32Error()));
            }
        }
        public static CompositionLease Open(string path, bool directory, long limit) {
            return Open(path, directory, limit, false);
        }
        static CompositionLease Open(string path, bool directory, long limit, bool delete) {
            // FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_BACKUP_SEMANTICS.
            // File reads deny writers but allow atomic rename/replacement.
            string full = @"\\?\" + path;
            uint access = directory ? 0x80u : 0x80000000u;
            var file = CreateFileW(full, delete ? access | 0x10000u : access, directory ? 3u : 5u,
                IntPtr.Zero, 3, 0x02200000, IntPtr.Zero);
            if (file.IsInvalid) {
                int code = Marshal.GetLastWin32Error();
                file.Dispose();
                if (code == 2 || code == 3) return null;
                throw new IOException("Cannot inspect " + path, new Win32Exception(code));
            }
            var lease = new CompositionLease { handle = file };
            try {
                var name = new StringBuilder(full.Length + 1);
                uint length = GetFinalPathNameByHandleW(file, name, name.Capacity, 0);
                uint attributes = BitConverter.ToUInt32(ReadInfo(file, 9, 8), 0); // FileAttributeTagInfo
                if (length != full.Length || !full.Equals(name.ToString(), StringComparison.OrdinalIgnoreCase) ||
                    (attributes & 0x410) != (directory ? 0x10u : 0u))
                    throw new IOException("Unsafe alias, redirect or wrong object type at " + path);
                lease.Id = Convert.ToHexString(ReadInfo(file, 18, 24)); // FileIdInfo
                if (!directory) {
                    if (BitConverter.ToUInt32(ReadInfo(file, 1, 24), 16) != 1) // FileStandardInfo
                        throw new IOException("Hard-linked file at " + path);
                    lease.reader = new FileStream(file, FileAccess.Read);
                    lease.Length = lease.reader.Length;
                    if (lease.Length > limit) throw new IOException("Composition byte budget exceeded at " + path);
                    lease.Stamp = lease.Id + ":" + Convert.ToHexString(SHA256.HashData(lease.reader));
                }
                return lease;
            } catch { lease.Dispose(); throw; }
        }
        public void Dispose() {
            if (reader != null) reader.Dispose();
            handle.Dispose();
        }
    }
}
'@
}

function Assert-CompositionOutputPath([string]$Path) {
    if ($Path.Length -gt 1024 -or $Path -cnotmatch '\A(?:Integration|\.governance/state/composition/(?:current|probes/[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}))/.+\z') {
        throw "Outside composition output roots: '$Path'."
    }
    foreach ($part in $Path.Split('/')) {
        if (!$part -or $part.Length -gt 255 -or $part -match '[\\:*?"<>|~\x00-\x1f]|[ .]\z|^\.git$|^(?:CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³]) *(?:\.|$)') {
            throw "Unsafe composition path: '$Path'."
        }
    }
}

function Get-CompositionStamp([string]$Path) {
    $lease = [VoidAgent.CompositionLease]::Open($Path, $false, [long]::MaxValue)
    if (!$lease) { return 'absent' }
    try { return $lease.Stamp } finally { $lease.Dispose() }
}

function Assert-CompositionStamp([string]$Path, [string]$Expected) {
    if ((Get-CompositionStamp $Path) -cne $Expected) {
        throw "Composition file identity or content changed at '$Path'."
    }
}

function Get-CompositionDirectory($Session, [string]$Path, [switch]$Required) {
    if (!$Session.Pins.ContainsKey($Path)) {
        $pin = [VoidAgent.CompositionLease]::Open($Path, $true, 0)
        if (!$pin) {
            if ($Required) { throw "Missing composition directory '$Path'." }
            return 'absent'
        }
        $Session.Pins.Add($Path, $pin)
    }
    return $Session.Pins[$Path].Id
}

function Close-CompositionSession($Session) {
    foreach ($pin in $Session.Pins.Values) { $pin.Dispose() }
    if ($Session.Mutex) { $Session.Mutex.ReleaseMutex(); $Session.Mutex.Dispose() }
}

function Open-CompositionSession([string]$Root, [string]$OperationId) {
    if (!$IsWindows -or $Root -notmatch '^[A-Za-z]:[\\/].' -or $Root -match '[\x00-\x1f]|(?:^|[\\/])\.\.?(?:[\\/]|$)') {
        throw 'Composition transactions require a fully qualified local Windows workspace path.'
    }
    if ($OperationId -notmatch '\A[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}\z' -or [guid]$OperationId -eq [guid]::Empty) {
        throw 'Invalid composition operation ID.'
    }
    $Root = [IO.Path]::GetFullPath($Root).TrimEnd('\')
    $session = @{
        Root = $Root
        OperationId = $OperationId.ToLowerInvariant()
        Store = [IO.Path]::Combine($Root, '.governance\state\composition\transactions')
        Pins = @{}
        Mutex = $null
    }
    try {
        $ancestor = [IO.Path]::GetPathRoot($Root)
        foreach ($part in $Root.Substring($ancestor.Length).Split('\')) {
            $ancestor = [IO.Path]::Combine($ancestor, $part)
            $session.RootId = Get-CompositionDirectory $session $ancestor -Required
        }
        $created = $false
        $mutex = [Threading.Mutex]::new($true, "Global\VAW-Composition-$($session.RootId)", [ref]$created)
        if (!$created) { $mutex.Dispose(); throw 'Another composition transaction is active.' }
        $session.Mutex = $mutex
        if (Test-Path -LiteralPath "$Root\.governance\state\root-migration\pending.json" -ErrorAction Stop) {
            throw 'Resolve the pending workspace root migration before using composition operations.'
        }
        if (Test-Path -LiteralPath "$Root\.git" -ErrorAction Stop) {
            if (!(Get-Command Read-CompositionDefinition -CommandType Function -ErrorAction SilentlyContinue)) {
                . (Join-Path $PSScriptRoot 'Definition.ps1')
            }
            foreach ($part in $session.Pins.Keys) {
                if ($part -ine $Root -and (Test-Path -LiteralPath (Join-Path $part '.git'))) {
                    throw 'Workspace is inside another Git checkout.'
                }
            }
            $null = Get-CompositionDirectory $session "$Root\.git" -Required
            Assert-CompositionGitEnvironment
            $head = & git --no-optional-locks --no-lazy-fetch -C $Root rev-parse --verify HEAD
            if ($LASTEXITCODE -or (Read-CompositionDefinition $Root $head).Definition.schemaVersion -ne 2) {
                throw 'A Git checkout requires a verified workspace root definition.'
            }
        }
        $session.Journal = [IO.Path]::Combine($session.Store, $session.OperationId)
        $session.Staging = [IO.Path]::Combine($session.Store, "staging-$($session.OperationId)")
        return $session
    }
    catch { Close-CompositionSession $session; throw }
}

function Open-CompositionStore($Session, [switch]$Create) {
    $path = $Session.Root
    foreach ($part in '.governance', 'state', 'composition', 'transactions') {
        $path = [IO.Path]::Combine($path, $part)
        if ((Get-CompositionDirectory $Session $path) -eq 'absent') {
            if (!$Create) { return $false }
            [VoidAgent.CompositionLease]::CreateDirectory($path)
            $null = Get-CompositionDirectory $Session $path -Required
        }
        # A workspace may keep private Git history at .governance itself.
        if ($part -ne '.governance' -and (Test-Path -LiteralPath "$path\.git" -ErrorAction Stop)) {
            throw "Unexpected Git checkout within the composition store: '$path'."
        }
    }
    return $true
}

function Write-CompositionBytes([string]$Path, [byte[]]$Bytes) {
    $stream = [IO.File]::Open($Path, 'CreateNew', 'Write', 'None')
    try { $stream.Write($Bytes, 0, $Bytes.Length); $stream.Flush($true) }
    finally { $stream.Dispose() }
}

function Get-CompositionTransactionState([string]$Journal) {
    foreach ($name in 'rolled_back', 'reverting', 'committed') {
        $marker = [VoidAgent.CompositionLease]::Open("$Journal\$name", $false, 0)
        if ($marker) { $marker.Dispose(); return $name }
    }
    return 'prepared'
}

function Assert-CompositionStoreReady($Session) {
    if (!(Open-CompositionStore $Session)) { return }
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($Session.Store)) {
        $name = [IO.Path]::GetFileName($entry)
        if ($name -notmatch '\A(?:staging-)?[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}\z') {
            throw "Unknown entry in the composition journal store: '$name'."
        }
        if ($entry -eq $Session.Journal -or $entry -eq $Session.Staging) { throw "Composition operation ID already used: '$name'." }
        # A stage is never applied until the complete journal is visible.
        $null = Get-CompositionDirectory $Session $entry -Required
        if ($name.StartsWith('staging-')) { continue }
        if ((Get-CompositionTransactionState $entry) -notin 'committed', 'rolled_back') {
            throw "Unresolved composition transaction '$name'. Recover it before preparing again."
        }
    }
}

function Get-CompositionParents($Files) {
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $parents = [ordered]@{}
    foreach ($file in $Files) {
        if ($file.Path -isnot [string]) { throw 'Expected a string composition path.' }
        Assert-CompositionOutputPath $file.Path
        if (!$seen.Add($file.Path)) { throw "Duplicate composition path '$($file.Path)'." }
        $parts = $file.Path.Split('/')
        for ($i = 0; $i -lt $parts.Length - 1; $i++) {
            $path = $parts[0..$i] -join '/'
            # These ancestors belong to the journal store, never an output.
            if ($path -in '.governance', '.governance/state', '.governance/state/composition') { continue }
            if (!$parents.Contains($path)) { $parents.Add($path, $path) }
            elseif ($parents[$path] -cne $path) { throw "Ambiguous composition parent '$path'." }
        }
    }
    foreach ($parent in $parents.Keys) {
        if ($seen.Contains($parent)) { throw "Composition file is also a directory: '$parent'." }
        $parent
    }
}

function Get-CompositionParentId($Session, [string]$Relative) {
    $path = [IO.Path]::GetFullPath($Relative, $Session.Root)
    $id = Get-CompositionDirectory $Session $path
    if ($id -ne 'absent' -and (Test-Path -LiteralPath "$path\.git" -ErrorAction Stop)) {
        throw "Composition output is within a Git checkout: '$Relative'."
    }
    return $id
}

function New-CompositionWritePlan($Session, $Files, [long]$MaxBytes) {
    if ($MaxBytes -lt 0 -or $Files.Count -gt 4096) { throw 'Invalid composition byte budget or file count.' }
    $directories = @(foreach ($parent in Get-CompositionParents $Files) {
        $id = Get-CompositionParentId $Session $parent
        @{ Path = $parent; Before = $id; After = $id }
    })
    $used = 0L
    $items = @(foreach ($file in $Files) {
        if ($file.Bytes -isnot [byte[]] -or $file.Before -isnot [string] -or $file.Before -notmatch '\A(?:absent|[0-9a-f]{64})\z') {
            throw "Expected bytes and prior SHA256 or absent for '$($file.Path)'."
        }
        $path = [IO.Path]::GetFullPath($file.Path, $Session.Root)
        $lease = [VoidAgent.CompositionLease]::Open($path, $false, [long]::MaxValue)
        $stamp = 'absent'
        $length = 0L
        if ($lease) {
            try { $stamp = $lease.Stamp; $length = $lease.Length }
            finally { $lease.Dispose() }
        }
        if ($stamp.Split(':')[-1] -ne $file.Before) { throw "Composition preimage changed at '$path'." }
        $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($file.Bytes))
        $after = $stamp
        if ($hash -ne $file.Before) {
            $used += $length + $file.Bytes.LongLength
            if ($used -gt $MaxBytes) { throw "Composition byte budget exceeded at '$path'." }
            $after = $hash
        }
        @{ Path = $file.Path; Before = $stamp; After = $after }
    })
    # Reserve cluster rounding, the sealed manifest and space for recovery.
    $required = $used + 16MB + 16KB * ($items.Count + $directories.Count)
    if ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($Session.Root)).AvailableFreeSpace -lt $required) {
        throw "Insufficient disk space for composition and recovery ($required bytes required)."
    }
    return [ordered]@{
        Version = 1; OperationId = $Session.OperationId; RootId = $Session.RootId; Root = $Session.Root
        JournalId = $null; Directories = $directories; Files = $items
    }
}

function Publish-CompositionJournal($Session, $Plan, $Files) {
    $null = Open-CompositionStore $Session -Create
    $stage = $Session.Staging
    [VoidAgent.CompositionLease]::CreateDirectory($stage)
    $Plan.JournalId = Get-CompositionDirectory $Session $stage -Required
    for ($i = 0; $i -lt $Plan.Directories.Count; $i++) {
        $dir = $Plan.Directories[$i]
        if ($dir.Before -ne 'absent') { continue }
        $path = "$stage\dir-$i"
        [VoidAgent.CompositionLease]::CreateDirectory($path)
        $lease = [VoidAgent.CompositionLease]::Open($path, $true, 0)
        try { $dir.After = $lease.Id } finally { $lease.Dispose() }
    }
    for ($i = 0; $i -lt $Plan.Files.Count; $i++) {
        $file = $Plan.Files[$i]
        if ($file.Before -eq $file.After) { continue }
        $path = "$stage\new-$i"
        $payload = $Files[$i].Bytes
        if ($payload -isnot [byte[]] -or [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($payload)) -cne $file.After) {
            throw "Composition input changed for '$($file.Path)'."
        }
        Write-CompositionBytes $path $payload
        $stamp = Get-CompositionStamp $path
        if ($stamp.Split(':')[-1] -cne $file.After) { throw "Composition input changed for '$($file.Path)'." }
        $file.After = $stamp
    }
    $bytes = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Plan -Depth 6 -Compress))
    if ($bytes.Length -gt 16MB) { throw 'Composition recovery manifest too large.' }
    $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
    $Session.PlanDigest = $digest
    Write-CompositionBytes "$stage\$digest.json" $bytes
    $Session.Pins[$stage].Dispose()
    $Session.Pins.Remove($stage)
    # This single rename is the first point after which output writes are possible.
    [IO.Directory]::Move($stage, $Session.Journal)
    if ((Get-CompositionDirectory $Session $Session.Journal -Required) -cne $Plan.JournalId) {
        throw 'Composition journal identity changed.'
    }
}

function Read-CompositionJournal($Session) {
    if (!(Open-CompositionStore $Session)) { throw 'Missing composition journal store.' }
    $id = Get-CompositionDirectory $Session $Session.Journal -Required
    $paths = @([IO.Directory]::EnumerateFiles($Session.Journal, '*.json'))
    if ($paths.Count -ne 1 -or [IO.Path]::GetFileName($paths[0]) -cnotmatch '\A[A-F0-9]{64}\.json\z') {
        throw 'Missing or ambiguous composition recovery manifest.'
    }
    $lease = [VoidAgent.CompositionLease]::Open($paths[0], $false, 16MB)
    try {
        $digest = $lease.Stamp.Split(':')[-1]
        if ($digest -cne [IO.Path]::GetFileNameWithoutExtension($paths[0]) -or
            ($Session.ContainsKey('PlanDigest') -and $Session.PlanDigest -cne $digest)) {
            throw 'Composition recovery manifest digest mismatch.'
        }
        $json = [Text.UTF8Encoding]::new($false, $true).GetString($lease.ReadBytes())
        $plan = ConvertFrom-Json -InputObject $json -AsHashtable -Depth 6
    }
    finally { $lease.Dispose() }
    if ($plan.Version -ne 1 -or $plan.OperationId -cne $Session.OperationId -or $plan.JournalId -cne $id -or
        $plan.RootId -cne $Session.RootId -or $plan.Root -ne $Session.Root -or $plan.Files -isnot [array] -or
        $plan.Files.Count -lt 1 -or $plan.Files.Count -gt 4096 -or $plan.Directories -isnot [array]) {
        throw 'Composition journal does not match this workspace and operation.'
    }
    $parents = @(Get-CompositionParents $plan.Files)
    if ($parents.Count -ne $plan.Directories.Count) { throw 'Invalid composition parent count.' }
    for ($i = 0; $i -lt $parents.Count; $i++) {
        $dir = $plan.Directories[$i]
        if ($dir.Path -cne $parents[$i] -or $dir.After -cnotmatch '\A[A-F0-9]{48}\z' -or
            $dir.Before -cnotin 'absent', $dir.After) { throw 'Invalid composition parent record.' }
    }
    foreach ($file in $plan.Files) {
        $stamp = '\A[A-F0-9]{48}:[A-F0-9]{64}\z'
        if ($file.After -cnotmatch $stamp -or ($file.Before -cne 'absent' -and $file.Before -cnotmatch $stamp)) {
            throw 'Invalid composition preimage or output record.'
        }
    }
    return $plan
}

function Set-CompositionDirectory($Session, $Dir, [int]$Index) {
    $path = [IO.Path]::GetFullPath($Dir.Path, $Session.Root)
    if ($Dir.Before -eq 'absent') {
        $stage = "$($Session.Journal)\dir-$Index"
        $lease = [VoidAgent.CompositionLease]::Open($stage, $true, 0)
        try {
            if (!$lease -or $lease.Id -cne $Dir.After -or [IO.Directory]::GetFileSystemEntries($stage).Length) {
                throw "Changed staged directory for '$path'."
            }
        }
        finally { if ($lease) { $lease.Dispose() } }
        [IO.Directory]::Move($stage, $path)
    }
    if ((Get-CompositionParentId $Session $Dir.Path) -cne $Dir.After) {
        throw "Changed composition directory '$path'."
    }
}

function Set-CompositionFile($Session, $File, [int]$Index, [switch]$Revert) {
    $path = [IO.Path]::GetFullPath($File.Path, $Session.Root)
    $source = "$($Session.Journal)\new-$Index"
    $backup = "$($Session.Journal)\prior-$Index"
    $before = $File.Before
    $after = $File.After
    if ($Revert) {
        $source = $backup
        $backup = "$($Session.Journal)\withdrawn-$Index"
        $before, $after = $after, $before
    }
    # Preserve the actual prior file, including its ID, rather than recreating
    # it from text. A failed rename must never fall back to a copy or delete.
    $current = [VoidAgent.CompositionLease]::Open($path, $false, [long]::MaxValue)
    try {
        $actual = if ($current) { $current.Stamp } else { 'absent' }
        if ($Revert -and $actual -ceq $after) { return $false }
        # ReplaceFile can fail between its two renames. Recover the prior
        # object only with evidence of the unfinished replacement. A later
        # deletion of a published file has neither staging nor withdrawal.
        if ($Revert -and $actual -eq 'absent' -and $after -ne 'absent' -and
            ((Get-CompositionStamp "$($Session.Journal)\new-$Index") -ceq $before -or
             (Get-CompositionStamp $backup) -ceq $before)) {
            Assert-CompositionStamp $source $after
            [IO.File]::Move($source, $path)
            Assert-CompositionStamp $path $after
            return $true
        }
        if ($actual -cne $before) { throw "Composition file identity or content changed at '$path'." }
        Assert-CompositionStamp $backup 'absent'
        if ($after -ne 'absent') { Assert-CompositionStamp $source $after }
        if ($before -eq 'absent') { [IO.File]::Move($source, $path) }
        elseif ($after -eq 'absent') { [IO.File]::Move($path, $backup) }
        else { [IO.File]::Replace($source, $path, $backup) }
        Assert-CompositionStamp $path $after
        Assert-CompositionStamp $backup $before
        return $true
    }
    finally { if ($current) { $current.Dispose() } }
}

function Restore-CompositionJournal($Session) {
    if ((Open-CompositionStore $Session) -and (Get-CompositionDirectory $Session $Session.Journal) -eq 'absent' -and
        (Get-CompositionDirectory $Session $Session.Staging) -ne 'absent') {
        # The writer exited before the atomic journal publication. There are
        # no output writes to reverse, and no authority to sweep scratch data.
        return [pscustomobject]@{ OperationId = $Session.OperationId; Changed = @(); State = 'rolled_back'; Unpublished = $true }
    }
    $plan = Read-CompositionJournal $Session
    $state = Get-CompositionTransactionState $Session.Journal
    $changed = [Collections.Generic.List[string]]::new()
    if ($state -ne 'rolled_back') {
        if ($state -ne 'reverting') { Write-CompositionBytes "$($Session.Journal)\reverting" @() }
        foreach ($dir in $plan.Directories) {
            $actual = Get-CompositionParentId $Session $dir.Path
            if ($actual -cnotin $dir.Before, $dir.After) { throw "Changed composition directory '$($dir.Path)'." }
        }
        $issues = [Collections.Generic.List[string]]::new()
        for ($i = $plan.Files.Count - 1; $i -ge 0; $i--) {
            $file = $plan.Files[$i]
            if ($file.Before -eq $file.After) { continue }
            try {
                if (Set-CompositionFile $Session $file $i -Revert) { $changed.Add($file.Path) }
            }
            catch { $issues.Add("$($file.Path): $($_.Exception.Message)") }
        }
        if ($issues.Count) { throw ($issues -join ' | ') }
        foreach ($file in $plan.Files) {
            if ($file.Before -ne $file.After) {
                Assert-CompositionStamp ([IO.Path]::GetFullPath($file.Path, $Session.Root)) $file.Before
            }
        }
        for ($i = $plan.Directories.Count - 1; $i -ge 0; $i--) {
            $dir = $plan.Directories[$i]
            if ($dir.Before -ne 'absent' -or (Get-CompositionParentId $Session $dir.Path) -eq 'absent') { continue }
            $path = [IO.Path]::GetFullPath($dir.Path, $Session.Root)
            if ($Session.Pins[$path].Id -cne $dir.After) { throw "Changed composition directory '$path'." }
            $Session.Pins[$path].Dispose()
            $Session.Pins.Remove($path)
            # Never recurse. A new child belongs to someone else.
            [VoidAgent.CompositionLease]::DeleteEmptyDirectory($path, $dir.After)
        }
        Write-CompositionBytes "$($Session.Journal)\rolled_back" @()
    }
    [pscustomobject]@{ OperationId = $Session.OperationId; Changed = $changed.ToArray(); State = 'rolled_back' }
}

function Undo-CompositionWrite {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$OperationId
    )
    $ErrorActionPreference = 'Stop'
    $session = Open-CompositionSession $Root $OperationId
    try { Restore-CompositionJournal $session }
    catch { throw "Unresolved composition transaction '$OperationId': $($_.Exception.Message)" }
    finally { Close-CompositionSession $session }
}

function Invoke-CompositionWrite {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][AllowEmptyCollection()][Collections.IDictionary[]]$Files,
        [Parameter(Mandatory)][long]$MaxBytes,
        [Parameter(Mandatory)][scriptblock]$Validate,
        [string]$OperationId = [guid]::NewGuid().ToString('D')
    )
    $ErrorActionPreference = 'Stop'
    $session = Open-CompositionSession $Root $OperationId
    try {
        Assert-CompositionStoreReady $session
        $plan = New-CompositionWritePlan $session $Files $MaxBytes
        $changed = [string[]]@(foreach ($item in $plan.Files) {
            if ($item.Before -ne $item.After) { $item.Path }
        })
        $null = & $Validate 'before'
        foreach ($dir in $plan.Directories) {
            if ((Get-CompositionParentId $session $dir.Path) -cne $dir.Before) {
                throw "Changed composition directory '$($dir.Path)'."
            }
        }
        foreach ($file in $plan.Files) {
            Assert-CompositionStamp ([IO.Path]::GetFullPath($file.Path, $session.Root)) $file.Before
        }
        if ($changed.Count -and !$PSCmdlet.ShouldProcess($session.Root, "Prepare composition $OperationId")) {
            return [pscustomobject]@{ OperationId = $null; Changed = $changed; State = 'planned' }
        }
        try {
            if ($changed.Count) {
                Publish-CompositionJournal $session $plan $Files
                for ($i = 0; $i -lt $plan.Directories.Count; $i++) {
                    Set-CompositionDirectory $session $plan.Directories[$i] $i
                }
                for ($i = 0; $i -lt $plan.Files.Count; $i++) {
                    $file = $plan.Files[$i]
                    if ($file.Before -ne $file.After) { $null = Set-CompositionFile $session $file $i }
                }
            }
            $null = & $Validate 'after'
            foreach ($dir in $plan.Directories) {
                if ((Get-CompositionParentId $session $dir.Path) -cne $dir.After) {
                    throw "Changed composition directory '$($dir.Path)'."
                }
            }
            foreach ($file in $plan.Files) {
                Assert-CompositionStamp ([IO.Path]::GetFullPath($file.Path, $session.Root)) $file.After
            }
            if (!$changed.Count) {
                return [pscustomobject]@{ OperationId = $null; Changed = $changed; State = 'unchanged' }
            }
            # No success marker unless the entire reversal is still possible.
            $null = Read-CompositionJournal $session
            for ($i = 0; $i -lt $plan.Files.Count; $i++) {
                $file = $plan.Files[$i]
                if ($file.Before -ne $file.After) {
                    Assert-CompositionStamp "$($session.Journal)\prior-$i" $file.Before
                }
            }
            Write-CompositionBytes "$($session.Journal)\committed" @()
            [pscustomobject]@{ OperationId = $session.OperationId; Changed = $changed; State = 'committed' }
        }
        catch {
            $failure = $_.Exception.Message
            if (!$session.Pins.ContainsKey($session.Journal)) { throw }
            try { $null = Restore-CompositionJournal $session }
            catch { throw "Unresolved composition transaction '$OperationId': $failure | $($_.Exception.Message)" }
            throw "Composition transaction '$OperationId' rolled back: $failure"
        }
    }
    finally { Close-CompositionSession $session }
}

# This reader has no dependency on the machine registry. A reviewed Git commit
# is required even if a caller only intends to reuse existing checkouts.
function Get-CompositionDigest([byte[]]$Bytes) {
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)).ToLowerInvariant()
}

function Get-CompositionObjectDigest($Value) {
    Get-CompositionDigest ([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Value -Depth 48 -Compress)))
}

function Assert-CompositionJsonKeys([System.Text.Json.JsonElement]$Node) {
    switch ($Node.ValueKind) {
        Object {
            $seen = @{}
            foreach ($property in $Node.EnumerateObject()) {
                if ($seen.ContainsKey($property.Name)) { throw "Duplicate property '$($property.Name)'." }
                $seen[$property.Name] = $true
                Assert-CompositionJsonKeys $property.Value
            }
        }
        Array { foreach ($value in $Node.EnumerateArray()) { Assert-CompositionJsonKeys $value } }
    }
}

function Read-CompositionJson([string]$Text) {
    $document = [System.Text.Json.JsonDocument]::Parse($Text)
    try { Assert-CompositionJsonKeys $document.RootElement }
    finally { $document.Dispose() }
    ConvertFrom-Json -InputObject $Text -AsHashtable -NoEnumerate -DateKind String
}

function Assert-CompositionShape($Object, [string[]]$Keys, [string[]]$Optional = @()) {
    if ($Object -isnot [Collections.IDictionary]) { throw 'Expected a composition object.' }
    foreach ($key in $Object.Keys) {
        if ($key -cnotin ($Keys + $Optional)) { throw "Unreviewed composition field '$key'." }
    }
    foreach ($key in $Keys) {
        if ($key -cnotin $Object.Keys -or $null -eq $Object[$key]) { throw "Missing composition field '$key'." }
    }
}

function Assert-CompositionName($Value, [string]$Pattern = '^[a-zA-Z0-9][a-zA-Z0-9._-]{0,119}\z') {
    if ($Value -isnot [string] -or $Value -cnotmatch $Pattern) { throw 'Invalid portable value.' }
}

function Assert-CompositionRelative($Path) {
    Assert-CompositionName $Path '^[A-Za-z0-9][A-Za-z0-9._/-]{0,400}\z'
    foreach ($part in $Path.Split('/')) {
        Assert-CompositionName $part '^[A-Za-z0-9_][A-Za-z0-9._-]{0,199}\z'
        if ($part -match '\.$|^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)') { throw 'Reserved path component.' }
    }
}

function Get-CompositionOrder($Workplace, $Definition) {
    Assert-CompositionShape $Workplace @('schemaVersion','displayName','governance','id','members','platformVersion','profileRevision','revision')
    Assert-CompositionShape $Definition @('schemaVersion','workplaceSha256','recipeSha256','sources','dependencies','packages') @('layout')
    if ($Workplace.schemaVersion -isnot [long] -or $Workplace.schemaVersion -ne 1 -or
        $Definition.schemaVersion -isnot [long] -or $Definition.schemaVersion -notin 1,2) {
        throw 'Unsupported composition or workplace revision.'
    }
    if ($Definition.schemaVersion -eq 2) {
        Assert-CompositionName $Definition['layout'] '^workspace-root\z'
    } elseif ($Definition.Contains('layout')) {
        throw 'A legacy composition cannot declare a root layout.'
    }
    Assert-CompositionName $Workplace.id
    Assert-CompositionName $Workplace.displayName '^[\p{L}\d][\p{L}\d ._-]{0,95}\z'
    Assert-CompositionName $Workplace.platformVersion '^\d+(\.\d+){3}\z'
    foreach ($revision in $Workplace.revision,$Workplace.profileRevision) { Assert-CompositionName $revision '^\d+\z' }
    Assert-CompositionShape $Workplace.governance @('authority') @('blockedOperations')
    Assert-CompositionShape $Workplace.governance.authority @() @('baseline','documentation','evidence','instructions','solution')
    foreach ($path in $Workplace.governance.authority.Values) {
        Assert-CompositionRelative ($path -creplace '^\.governance/','')
        if ($path -notmatch '\.(md|slnx|slnf|sln)\z') { throw 'Unsupported governance locator.' }
    }
    if ($Workplace.governance.Contains('blockedOperations')) {
        if ($Workplace.governance.blockedOperations -isnot [array]) { throw 'Invalid blocked operations.' }
        foreach ($op in $Workplace.governance.blockedOperations) { Assert-CompositionName $op '^(push|publish|deploy|release)\z' }
    }
    if ($Workplace.members -isnot [array] -or !$Workplace.members.Count -or
        $Definition.sources -isnot [array] -or $Definition.dependencies -isnot [array] -or
        $Definition.packages -isnot [array]) { throw 'Composition collections must be arrays with declared membership.' }

    $pending = [ordered]@{}
    $folders = @{}
    $origins = @{}
    foreach ($m in $Workplace.members) {
        Assert-CompositionShape $m @('profileId','remoteName')
        Assert-CompositionName $m.profileId
        if ($m.remoteName -cne 'origin' -or $pending.Contains($m.profileId)) { throw 'Duplicate owner or unsupported remote name.' }
        $pending[$m.profileId] = @()
    }
    foreach ($s in $Definition.sources) {
        Assert-CompositionShape $s @('id','folder','repository','commit')
        Assert-CompositionName $s.id
        Assert-CompositionName $s.folder
        Assert-CompositionRelative $s.folder
        Assert-CompositionName $s.repository '^https://[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?/[\w-]+/[A-Za-z0-9_][A-Za-z0-9_.-]*\.git\z'
        Assert-CompositionName $s.commit '^[0-9a-f]{40}\z'
        if ($s.id -cnotin $pending.Keys -or $s.folder -in 'Integration','SDKs','Worktrees','Evidence','artifacts' -or
            ($Definition.schemaVersion -eq 2 -and $s.folder -in 'recipes','workplace.json','composition.json','README.md','Bootstrap.ps1','LICENSE') -or
            $folders.ContainsKey($s.folder) -or $origins.ContainsKey($s.repository) -or $s.id -in $folders.Values) {
            throw "Ambiguous repository owner or path for '$($s.id)'."
        }
        $folders[$s.folder] = $s.id
        $origins[$s.repository] = $s.id
    }
    if ($pending.Count -ne $folders.Count) { throw 'Missing source for a workplace member.' }
    foreach ($edge in $Definition.dependencies) {
        Assert-CompositionShape $edge @('consumer','requires','kind')
        Assert-CompositionName $edge.kind '^(build|documentation)\z'
        foreach ($name in $edge.consumer,$edge.requires) {
            Assert-CompositionName $name
            if ($name -cnotin $pending.Keys) { throw 'Unknown dependency endpoint.' }
        }
        if ($edge.kind -ceq 'build') { $pending[$edge.consumer] += $edge.requires }
    }
    $claims = @{}
    foreach ($p in $Definition.packages) {
        Assert-CompositionShape $p @('id','consumer','manifest','sha256') @('selector','consumerInputs')
        Assert-CompositionName $p.id
        Assert-CompositionName $p.consumer
        Assert-CompositionRelative $p.manifest
        Assert-CompositionName $p.sha256 '^[a-f0-9]{64}\z'
        if ($p.Contains('selector')) { Assert-CompositionRelative $p.selector }
        if ($p.Contains('consumerInputs')) {
            if ($p.consumerInputs -isnot [Collections.IDictionary] -or !$p.consumerInputs.Count) {
                throw 'Invalid consumer input mapping.'
            }
            foreach ($name in $p.consumerInputs.Keys) {
                Assert-CompositionRelative $name
                Assert-CompositionRelative $p.consumerInputs[$name]
            }
        }
        $key = "$($p.consumer)/$($p.id)"
        if ($p.consumer -cnotin $pending.Keys -or $claims.ContainsKey($key) -or
            $p.manifest -cnotmatch '^SDKs/.+/(sdk|manifest)\.json\z') { throw "Invalid package claim '$key'." }
        $claims[$key] = $true
    }
    $order = @()
    while ($pending.Count) {
        $ready = @($pending.Keys | Where-Object { !@($pending[$_] | Where-Object { $_ -notin $order }).Count })
        if (!$ready.Count) { throw "Build dependency cycle among $($pending.Keys -join ', ')." }
        foreach ($id in $ready) { $order += $id; $pending.Remove($id) }
    }
    $order
}

function Assert-CompositionRecipe($Recipe, $Definition) {
    Assert-CompositionShape $Recipe @('schemaVersion','name','configurations','requiredFiles','managed','native') @('groups','baseline','catalogDigests','referenceProperties')
    if ($Recipe.schemaVersion -ne 1 -or $Recipe.managed -isnot [array] -or $Recipe.native -isnot [array]) { throw 'Invalid solution recipe.' }
    Assert-CompositionName $Recipe.name
    $allowed = @($Definition.sources.id)
    $uses = @{}
    foreach ($source in $Recipe.managed + $Recipe.native) {
        if ($source.member -cnotin $allowed) { throw 'Unknown solution member.' }
        $uses[$source.member] = $true
        if ($source.Contains('source')) { Assert-CompositionRelative $source.source }
        Assert-CompositionRelative $source.folder
    }
    if ($uses.Count -ne $allowed.Count) { throw 'Missing solution member.' }
    foreach ($item in $Recipe.managed) {
        Assert-CompositionShape $item @('member','folder','source') @('startup','verifyFileHash')
        if ($item.Contains('verifyFileHash')) {
            $check = $item.verifyFileHash
            Assert-CompositionShape $check @('properties','targets','catalog','sha256')
            Assert-CompositionName $check.properties '^\.local/[\w.-]+\.props\z'
            Assert-CompositionRelative $check.targets
            $matchesPin = @($Definition.packages | Where-Object {
                $_.consumer -ceq $item.member -and $_.manifest -ceq $check.catalog -and $_.sha256 -ceq $check.sha256
            })
            if ($matchesPin.Count -ne 1) { throw 'Managed SDK selection differs from package requirements.' }
        }
    }
    foreach ($item in $Recipe.native) {
        Assert-CompositionShape $item @('member','folder','primary','declarations','options') @('configureProject','subprojects','tests','source','requires','companions')
        if ($item.Contains('subprojects')) {
            Assert-CompositionShape $item.subprojects @('directory','function','definition')
            Assert-CompositionRelative $item.subprojects.definition
            Assert-CompositionRelative $item.subprojects.directory
        }
        if ($item.Contains('tests')) {
            Assert-CompositionShape $item.tests @('file') @('rangeVariable','caseList','caseTarget')
            Assert-CompositionRelative $item.tests.file
        }
        foreach ($path in $item.declarations.Keys) { Assert-CompositionRelative $path }
        foreach ($name in $item.options.Keys) {
            if ($name -match '(SECRET|TOKEN|PASSWORD|CREDENTIAL|PRIVATE_KEY)' -or
                $item.options[$name] -notmatch '^(@\w+/)?[\w.-][\w./-]*\z') { throw 'Nonportable build parameter.' }
        }
        if ($item.Contains('requires') -and !($Definition.dependencies | Where-Object {
            $_.kind -ceq 'build' -and $_.consumer -ceq $item.member -and $_.requires -ceq $item.requires
        })) { throw 'Undeclared native build dependency.' }
    }
    if ($Recipe.Contains('baseline')) {
        $selector = $Recipe.baseline
        Assert-CompositionShape $selector @('member','source','root','requiredFiles')
        Assert-CompositionRelative $selector.root
        if (!($Definition.packages | Where-Object {
            $_.consumer -ceq $selector.member -and $_['selector'] -ceq $selector.source -and
            $_.manifest.StartsWith($selector.root + '/', [StringComparison]::Ordinal)
        })) { throw 'Unmatched package selector.' }
    }
    if ($Recipe.Contains('catalogDigests')) {
        foreach ($entry in $Recipe.catalogDigests) {
            Assert-CompositionShape $entry @('manifest','key','file')
            Assert-CompositionRelative $entry.file
            if ($entry.manifest -cnotin $Definition.packages.manifest) { throw 'Unpinned catalog.' }
        }
    }
    foreach ($entry in $Recipe.requiredFiles) {
        Assert-CompositionRelative $entry
        if ($entry -cnotmatch '^SDKs/') { throw 'Unsupported package input.' }
    }
}

function Assert-CompositionPublicText([string]$Text) {
    # Check common machine and credential markers in prose as well as data.
    # The content review of each portable file remains a separate decision.
    if ($Text -match '(?im)(?:\b[a-z]:[\\/]|\\\\[^\\\s]+\\|/(?:home|Users|private/var|mnt)/|https?://[^/\s]+@|-----BEGIN [^-\r\n]*PRIVATE KEY-----|\b(?:authorization:\s*bearer|password|api[_-]?key|access[_-]?token)\s*[:= ]\s*\S|\.governance/(?:state|databases|recovery|\.local)/|(?:^|[/\\])(?:bindings|activations)\.json\b)') {
        throw 'Private state or a machine-specific value was found in portable content.'
    }
}

function Get-CompositionIgnoreText {
    param([switch]$WithLicense)
    $lines = @('/*','!/.gitattributes','!/.gitignore','!/Bootstrap.ps1')
    if ($WithLicense) { $lines += '!/LICENSE' }
    $lines += '!/README.md','!/composition.json','!/workplace.json','!/recipes/','/recipes/*','!/recipes/solution.json',''
    $lines -join [char]10
}

function Assert-CompositionGitEnvironment {
    for ($i=0; $i -lt [int]$env:GIT_CONFIG_COUNT; $i++) {
        if ([Environment]::GetEnvironmentVariable("GIT_CONFIG_KEY_$i") -notmatch '^(credential|http)\.') {
            throw 'Conflicting injected Git configuration.'
        }
    }
    foreach ($key in 'GIT_DIR','GIT_WORK_TREE','GIT_COMMON_DIR','GIT_INDEX_FILE','GIT_OBJECT_DIRECTORY',
        'GIT_ALTERNATE_OBJECT_DIRECTORIES','GIT_CONFIG_PARAMETERS','GIT_TEMPLATE_DIR','GIT_SHALLOW_FILE',
        'GIT_REPLACE_REF_BASE','GIT_NAMESPACE','GIT_PREFIX') {
        if ([Environment]::GetEnvironmentVariable($key)) { throw "Conflicting Git context ($key)." }
    }
}

function Get-CompositionRootIdentity([string]$Root) {
    Assert-CompositionGitEnvironment
    $rootPath = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Root))
    $gitPath = Join-Path $rootPath '.git'
    $identity = [ordered]@{}
    foreach ($path in $rootPath,$gitPath) {
        $lease = [VoidAgent.CompositionLease]::Open($path,$true,0)
        if (!$lease) { throw 'Missing workspace or Git metadata directory.' }
        try { $identity[$path] = $lease.Id } finally { $lease.Dispose() }
    }
    foreach ($name in 'HEAD','config','index') {
        $file = Join-Path $gitPath $name
        $stamp = Get-CompositionStamp $file
        if ($stamp -eq 'absent') { throw "Missing workspace Git $name." }
        # The index file's stat cache can be refreshed independently. Bind
        # the staged Git entries below instead of its mutable file stamp.
        if ($name -ne 'index') { $identity[$name] = $stamp }
    }
    $context = @(& git --no-optional-locks --no-lazy-fetch --no-replace-objects -C $rootPath rev-parse --show-toplevel --absolute-git-dir --path-format=absolute --git-common-dir)
    if ($LASTEXITCODE -or $context.Count -ne 3 -or [IO.Path]::GetFullPath($context[0]) -ine $rootPath -or
        [IO.Path]::GetFullPath($context[1]) -ine $gitPath -or [IO.Path]::GetFullPath($context[2]) -ine $gitPath) {
        throw 'Expected independent root Git metadata.'
    }
    $identity
}

function Read-CompositionDefinition {
    param([string]$DefinitionRoot, [string]$Revision)
    Set-StrictMode -Version Latest
    Assert-CompositionName $Revision '^[a-f0-9]{40}\z'
    Assert-CompositionGitEnvironment
    $head = & git --no-optional-locks --no-lazy-fetch --no-replace-objects -C $DefinitionRoot rev-parse --verify HEAD
    if ($LASTEXITCODE -or $head -cne $Revision) { throw 'The reviewed composition revision is not checked out.' }
    $expected = @('.gitattributes','README.md','composition.json','recipes/solution.json','workplace.json')
    $tree = @(& git --no-optional-locks --no-lazy-fetch --no-replace-objects -C $DefinitionRoot ls-tree -r --full-tree $Revision)
    if ($LASTEXITCODE -or $tree.Count -notin 5,7,8) { throw 'Unexpected composition Git tree.' }
    # Legacy definitions have five files. Independent roots add the bootstrap
    # and ignore policy, with LICENSE as the only permitted eighth file.
    $independentRoot = $tree.Count -in 7,8
    $withLicense = $tree.Count -eq 8
    $identity = $null
    if ($independentRoot) {
        $expected += '.gitignore','Bootstrap.ps1'
        if ($withLicense) { $expected += 'LICENSE' }
        $identity = Get-CompositionRootIdentity $DefinitionRoot
        $index = @(& git --no-optional-locks --no-lazy-fetch -C $DefinitionRoot ls-files --stage -v)
        $wanted = @($tree -creplace '^100644 blob ([a-f0-9]{40})\t',('H 100644 $1 0' + [char]9))
        if ($LASTEXITCODE -or $index.Count -ne $wanted.Count -or
            ($index -join [char]10) -cne ($wanted -join [char]10)) {
            throw 'Workspace root index differs from the approved tree.'
        }
        $identity.Index = Get-CompositionObjectDigest $index
    }
    $contents = @{}
    $utf8 = [Text.UTF8Encoding]::new($false,$true)
    foreach ($item in $tree) {
        if ($item -cnotmatch '^100644 blob ([a-f0-9]{40})\t(.+)\z' -or $Matches[2] -cnotin $expected -or
            $contents.ContainsKey($Matches[2])) {
            throw 'Unapproved file or link in composition tree.'
        }
        $name = $Matches[2]
        $object = $Matches[1]
        $lease = [VoidAgent.CompositionLease]::Open([IO.Path]::GetFullPath($name,$DefinitionRoot),$false,256KB)
        if (!$lease) { throw "Missing portable input '$name'." }
        try { $contents[$name] = $lease.ReadBytes() } finally { $lease.Dispose() }
        # Verify the leased bytes, without reopening the path or applying Git filters.
        $hash = [Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::SHA1)
        try {
            $hash.AppendData([Text.Encoding]::ASCII.GetBytes("blob $($contents[$name].Length)" + [char]0))
            $hash.AppendData($contents[$name])
            if ([Convert]::ToHexString($hash.GetHashAndReset()) -ine $object) { throw "Changed Git input '$name'." }
        } finally { $hash.Dispose() }
        if ($name -ceq 'Bootstrap.ps1') {
            # The generic script itself contains private-path rejection rules.
            # Compare its entire payload with the trusted runtime generator.
            if (!(Get-Command Get-CompositionBootstrapBytes -CommandType Function -ErrorAction SilentlyContinue)) {
                . (Join-Path $PSScriptRoot '../../scripts/composition/Bootstrap.ps1')
            }
            if ((Get-CompositionDigest $contents[$name]) -cne (Get-CompositionDigest (Get-CompositionBootstrapBytes))) {
                throw 'Unrecognized workspace bootstrap.'
            }
        } else { Assert-CompositionPublicText ($utf8.GetString($contents[$name])) }
    }
    # Compare raw blobs in the archive to the files we will actually parse.
    $proc = [Diagnostics.Process]::new()
    $proc.StartInfo = [Diagnostics.ProcessStartInfo]::new('git')
    $proc.StartInfo.WorkingDirectory = $DefinitionRoot
    $proc.StartInfo.UseShellExecute = $false
    $proc.StartInfo.RedirectStandardOutput = $true
    foreach ($arg in '--no-replace-objects','--no-lazy-fetch','archive','--format=zip',$Revision) { $proc.StartInfo.ArgumentList.Add($arg) }
    $stream = [IO.MemoryStream]::new()
    $archive = $null
    try {
        if (!$proc.Start()) { throw 'Cannot inspect composition archive.' }
        $chunk = [byte[]]::new(16384)
        while (($n = $proc.StandardOutput.BaseStream.Read($chunk,0,$chunk.Length)) -gt 0) {
            if ($stream.Length + $n -gt 2MB) { $proc.Kill(); throw 'Composition archive too large.' }
            $stream.Write($chunk,0,$n)
        }
        $proc.WaitForExit()
        if ($proc.ExitCode) { throw 'Could not check the composition archive.' }
        $stream.Position = 0
        $archive = [IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Read)
        $seen = @{}
        foreach ($entry in $archive.Entries) {
            $name = $entry.FullName
            if ($name -ceq 'recipes/' -and !$entry.Length) { continue }
            if ($name -cnotin $expected -or $seen.ContainsKey($name) -or $entry.Length -ne $contents[$name].Length) {
                throw "Unexpected or modified archive entry '$name'."
            }
            $reader = $entry.Open()
            $bytes = [byte[]]::new($entry.Length)
            try { $reader.ReadExactly($bytes) } finally { $reader.Dispose() }
            $seen[$name] = Get-CompositionDigest $bytes
            if ($seen[$name] -cne (Get-CompositionDigest $contents[$name])) { throw "Portable input '$name' differs from the reviewed archive." }
        }
        if ($seen.Count -ne $expected.Count) { throw 'Incomplete composition archive.' }
    } finally {
        if ($archive) { $archive.Dispose() }
        $stream.Dispose()
        $proc.Dispose()
    }
    if ($utf8.GetString($contents['.gitattributes']).Trim() -cne '* -text') { throw 'Unexpected Git attributes.' }
    $workplace = Read-CompositionJson ($utf8.GetString($contents['workplace.json']))
    $definition = Read-CompositionJson ($utf8.GetString($contents['composition.json']))
    $recipe = Read-CompositionJson ($utf8.GetString($contents['recipes/solution.json']))
    $order = @(Get-CompositionOrder $workplace $definition)
    if (($definition.schemaVersion -eq 2) -ne $independentRoot) { throw 'Composition tree and layout disagree.' }
    if ($identity -and $utf8.GetString($contents['.gitignore']) -cne (Get-CompositionIgnoreText -WithLicense:$withLicense)) {
        throw 'Workspace root ignore policy differs from the approved list.'
    }
    Assert-CompositionRecipe $recipe $definition
    if ($definition.workplaceSha256 -cne $seen['workplace.json'] -or $definition.recipeSha256 -cne $seen['recipes/solution.json']) {
        throw 'Unreviewed workplace or recipe projection.'
    }
    [pscustomobject]@{ Revision=$Revision; Workplace=$workplace; Definition=$definition; Order=$order; Recipe=$recipe; Files=$seen; Identity=$identity }
}

function Assert-CompositionSelection([string]$Root, $Selection) {
    $current = Read-CompositionDefinition $Root $Selection.Revision
    if ((Get-CompositionObjectDigest $current.Identity) -cne (Get-CompositionObjectDigest $Selection.Identity)) {
        throw 'Workspace Git identity changed after review.'
    }
}


# Never run an installation, member script, recursive submodule operation or
# source update here. Existing repositories are observations, including dirt.
function Get-CompositionSourceCheckout {
    param([string]$Path, $Source)
    foreach ($file in $Path, (Join-Path $Path '.git'), (Join-Path $Path '.git/config')) {
        if ([IO.File]::GetAttributes($file) -band [IO.FileAttributes]::ReparsePoint) {
            throw "Linked source or Git metadata for '$($Source.id)'."
        }
    }
    $top = & git --no-optional-locks -C $Path rev-parse --show-toplevel 2>$null
    if ($LASTEXITCODE -or [IO.Path]::GetFullPath($top) -cne $Path) { throw 'The member is not its own Git checkout.' }
    $urls = @(& git --no-optional-locks -C $Path remote get-url --all origin 2>$null)
    if ($LASTEXITCODE -or $urls.Count -ne 1 -or
        ($urls[0] -creplace '\.git$','') -cne ($Source.repository -creplace '\.git$','')) {
        throw "Expected a single matching HTTPS origin for '$($Source.id)'."
    }
    $git = Get-CompositionGitState $Path
    [pscustomobject]@{
        Id=$Source.id; Root=$Path; Folder=$Source.folder; Remote=$Source.repository
        Commit=$git.Commit; Dirty=$git.Dirty
    }
}

function Measure-CompositionSourceStage {
    param([string]$Path, [long]$Limit)
    $bytes = 0L
    $stack = [Collections.Generic.Stack[IO.DirectoryInfo]]::new()
    $stack.Push([IO.DirectoryInfo]::new($Path))
    while ($stack.Count) {
        $directory = $stack.Pop()
        if ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked acquisition directory.' }
        foreach ($item in $directory.EnumerateFileSystemInfos()) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked acquisition entry.' }
            if ($item -is [IO.DirectoryInfo]) { $stack.Push($item); continue }
            $bytes += $item.Length
            if ($bytes -gt $Limit) { throw 'Source acquisition exceeded its byte budget.' }
        }
    }
    $bytes
}

function Invoke-CompositionStageGit {
    param([string]$Stage, [string[]]$Arguments, [long]$Limit, [switch]$Network)
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = (Get-Command git -CommandType Application | Select-Object -First 1).Source
    $start.WorkingDirectory = $Stage
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.Environment['GIT_TERMINAL_PROMPT'] = '0'
    $start.Environment['GCM_INTERACTIVE'] = 'never'
    $start.Environment['GIT_NO_LAZY_FETCH'] = '1'
    # Keep configured HTTPS credentials available for the fetch only. Never
    # apply user templates, hooks, smudge filters or newline conversions.
    if (!$Network) {
        $start.Environment['GIT_CONFIG_NOSYSTEM'] = '1'
        $start.Environment['GIT_CONFIG_GLOBAL'] = 'NUL'
        $null = $start.Environment.Remove('GIT_CONFIG_COUNT')
    }
    foreach ($arg in @('-c','core.hooksPath=NUL','-c','core.fsmonitor=false','-c','protocol.allow=never',
        '-c','protocol.https.allow=always','-c','http.followRedirects=false','-c','http.sslVerify=true',
        '-c','fetch.fsckObjects=true','-c','maintenance.auto=false') + $Arguments) {
        $start.ArgumentList.Add($arg)
    }
    $process = [Diagnostics.Process]::Start($start)
    try {
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        $timer = [Diagnostics.Stopwatch]::StartNew()
        while (!$process.WaitForExit(250)) {
            if ($timer.Elapsed.TotalMinutes -gt 10) { throw 'Git acquisition timed out.' }
            $null = Measure-CompositionSourceStage $Stage $Limit
        }
        $null = $stderr.GetAwaiter().GetResult()
        if ($process.ExitCode) { throw "Git $($Arguments[0]) failed for the requested source." }
        $null = Measure-CompositionSourceStage $Stage $Limit
        $stdout.GetAwaiter().GetResult().TrimEnd()
    } finally {
        if (!$process.HasExited) { $process.Kill($true); $process.WaitForExit() }
        $process.Dispose()
    }
}

function New-CompositionSourceStage {
    param([string]$Stage, $Source, [long]$Limit)
    $null = Invoke-CompositionStageGit $Stage @('init','--quiet','--template=','--object-format=sha1') $Limit
    $null = Invoke-CompositionStageGit $Stage @('remote','add','origin',$Source.repository) $Limit
    $resolved = Invoke-CompositionStageGit $Stage @('remote','get-url','--all','origin') $Limit -Network
    if ($resolved -cne $Source.repository) { throw 'Git rewrote the requested origin.' }
    $null = Invoke-CompositionStageGit $Stage @('fetch','--quiet','--no-tags','--no-recurse-submodules',
        '--no-auto-maintenance','--depth=1','origin',$Source.commit) $Limit -Network
    $commit = Invoke-CompositionStageGit $Stage @('rev-parse','--verify',"$($Source.commit)^{commit}") $Limit
    if ($commit -cne $Source.commit) { throw 'The fetched object is not the requested commit.' }
    $bytes = Measure-CompositionSourceStage $Stage $Limit
    $entries = Invoke-CompositionStageGit $Stage @('ls-tree','-r','-l',$commit) $Limit
    foreach ($line in $entries -split '\r?\n') {
        if ($line -cnotmatch '^100(?:644|755) blob [a-f0-9]{40}\s+([0-9]+)\t') {
            throw 'Only regular files can be materialized. Review links and submodules separately.'
        }
        $bytes += [long]$Matches[1]
        if ($bytes -gt $Limit) { throw 'Source checkout would exceed its byte budget.' }
    }
    $null = Invoke-CompositionStageGit $Stage @('checkout','--quiet','--no-recurse-submodules','--detach',$commit) $Limit
    $check = Get-CompositionSourceCheckout $Stage $Source
    if ($check.Dirty -or $check.Commit -cne $commit) { throw 'The staged checkout differs from the requested source.' }
    Measure-CompositionSourceStage $Stage $Limit
}

function Get-CompositionSources {
    <#
    .SYNOPSIS
    Reads independent Git members from a reviewed definition without a local registration.
    .DESCRIPTION
    The workspace directory must already exist. Acquire explicitly permits a
    shallow HTTPS fetch of missing commits into new directories on Windows.
    Never overwrite, update or clean a checkout. A retry validates completed
    members, then stages missing members anew. RequireClean rejects dirty
    members before staging any missing source. Failed stages remain in .local
    for manual review. MaxBytes bounds new logical content including Git data.
    Download sampling is a stop condition, not an operating system disk quota.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][Collections.IDictionary]$Definition,
        [switch]$Acquire,
        [switch]$RequireClean,
        [string]$Revision,
        [switch]$ReportMissing,
        [long]$MaxBytes = 4GB
    )
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    if (!(Get-Command Get-CompositionGitState -CommandType Function -ErrorAction SilentlyContinue)) {
        . (Join-Path $PSScriptRoot 'Authority.ps1')
    }
    if ($ReportMissing -and $Acquire) { throw 'Inspection cannot acquire sources.' }
    if (![IO.Path]::IsPathFullyQualified($Root) -or $Root -match '^[\\/]{2}' -or $MaxBytes -lt 0) {
        throw 'Expected a local absolute workspace root and a nonnegative byte budget.'
    }
    foreach ($key in 'GIT_DIR','GIT_WORK_TREE','GIT_COMMON_DIR','GIT_INDEX_FILE','GIT_OBJECT_DIRECTORY',
        'GIT_ALTERNATE_OBJECT_DIRECTORIES','GIT_CONFIG_PARAMETERS','GIT_TEMPLATE_DIR') {
        if ([Environment]::GetEnvironmentVariable($key)) { throw "Conflicting Git context ($key)." }
    }
    $Root = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Root))
    $rootGit = Test-Path -LiteralPath (Join-Path $Root '.git')
    for ($part=$Root; $part; $part=[IO.Path]::GetDirectoryName($part)) {
        if (([IO.File]::GetAttributes($part) -band [IO.FileAttributes]::ReparsePoint) -or
            ($part -ine $Root -and (Test-Path -LiteralPath (Join-Path $part '.git')))) { throw 'Linked or Git-owned workspace root.' }
    }
    if ($rootGit) {
        if (!(Test-Path -LiteralPath (Join-Path $Root 'composition.json') -PathType Leaf)) {
            throw 'Linked or Git-owned workspace root.'
        }
        if (!$Revision) {
            if ($Acquire) { throw 'Acquisition requires the reviewed root revision.' }
            $Revision = (Get-CompositionGitState $Root).Commit
        }
        $approved = Read-CompositionDefinition $Root $Revision
        if ($approved.Definition.schemaVersion -ne 2 -or
            ($Definition.Contains('schemaVersion') -and
             (Get-CompositionObjectDigest $Definition) -cne (Get-CompositionObjectDigest $approved.Definition))) {
            throw 'Git-owned workspace root must match its reviewed composition.'
        }
        if ($Acquire -and !$Definition.Contains('schemaVersion')) { throw 'Acquisition needs the complete reviewed definition.' }
    } elseif ($Definition['schemaVersion'] -eq 2) {
        throw 'Missing workspace root Git metadata.'
    }
    $sources = @($Definition.sources)
    if (!$sources.Count -or $sources.Count -gt 256) { throw 'Invalid number of source definitions.' }
    $folders = @{}
    $ids = @{}
    $remotes = @{}
    foreach ($source in $sources) {
        if ($source.id -isnot [string] -or $source.folder -isnot [string] -or
            $source.repository -isnot [string] -or $source.commit -isnot [string] -or
            $source.id -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9_.-]{0,119}\z' -or
            $source.folder -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9_.-]{0,119}(?<!\.)\z' -or
            $source.folder -in 'Integration','SDKs','Worktrees','Evidence','artifacts' -or
            ($rootGit -and $source.folder -in 'recipes','workplace.json','composition.json','README.md','Bootstrap.ps1','LICENSE') -or
            $source.folder -match '^(?:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\.|$)' -or
            $source.repository -cnotmatch '\Ahttps://[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?/[\w-]+/[A-Za-z0-9_][A-Za-z0-9_.-]*\.git\z' -or
            $source.commit -cnotmatch '\A[0-9a-f]{40}\z') {
            throw 'Invalid source identity, folder, credential-free HTTPS URL or commit pin.'
        }
        $folders.Add($source.folder,$source)
        $ids.Add($source.id,$true)
        $remotes.Add(($source.repository -creplace '\.git$',''),$true)
    }
    foreach ($entry in [IO.DirectoryInfo]::new($Root).EnumerateFileSystemInfos()) {
        if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked workspace entry.' }
        if ($entry.Name -eq '.governance') { continue }
        if ($folders.ContainsKey($entry.Name)) {
            if ($entry.Name -cne $folders[$entry.Name].folder -or $entry -isnot [IO.DirectoryInfo]) {
                throw 'Member path is occupied or differs in spelling.'
            }
        } elseif ($entry -is [IO.DirectoryInfo] -and (Test-Path -LiteralPath (Join-Path $entry.FullName '.git'))) {
            throw 'Unexpected Git member in workspace.'
        }
    }
    $existing = @{}
    $missing = @(foreach ($source in $sources) {
        $path = Join-Path $Root $source.folder
        if (![IO.Directory]::Exists($path)) { $source; continue }
        $checkout = Get-CompositionSourceCheckout $path $source
        if ($RequireClean -and $checkout.Dirty) { throw "A clean checkout is required for '$($source.id)'." }
        if ($Acquire -and $checkout.Commit -cne $source.commit) { throw "An existing commit differs for '$($source.id)'." }
        $existing[$source.id] = $checkout
    })
    if ($ReportMissing -or !$missing.Count) {
        foreach ($source in $sources) {
            if ($existing.ContainsKey($source.id)) { $existing[$source.id] }
            else {
                [pscustomobject]@{
                    Id=$source.id; Folder=$source.folder; Root=(Join-Path $Root $source.folder)
                    Remote=$source.repository; Commit=$null; Dirty=$false
                }
            }
        }
        return
    }
    if (!$Acquire) { throw "Missing source members: $($missing.id -join ', ')." }
    if (!$IsWindows) { throw 'Acquiring missing members requires Windows directory leases.' }
    if (!(Get-Command Open-CompositionSession -CommandType Function -ErrorAction SilentlyContinue)) {
        . (Join-Path $PSScriptRoot 'Transaction.ps1')
    }
    $session = Open-CompositionSession $Root ([guid]::NewGuid().ToString('D'))
    try {
        Assert-CompositionStoreReady $session
        $local = Join-Path $Root '.local'
        if ((Get-CompositionDirectory $session $local) -eq 'absent') {
            if ($MaxBytes -lt 1MB) { throw 'Insufficient source byte budget.' }
            [VoidAgent.CompositionLease]::CreateDirectory($local)
            $null = Get-CompositionDirectory $session $local -Required
        }
        foreach ($source in $missing) {
            $target = Join-Path $Root $source.folder
            $available = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Root)).AvailableFreeSpace
            $limit = [Math]::Min($MaxBytes, ($available - 64MB))
            if ($limit -lt 1MB) { throw 'Insufficient source budget or free space.' }
            if (Test-Path -LiteralPath $target) { throw 'An acquisition destination appeared.' }
            if ($rootGit) { Assert-CompositionSelection $Root $approved }
            $stage = Join-Path $local ('composition-source-' + [guid]::NewGuid().ToString('N'))
            [VoidAgent.CompositionLease]::CreateDirectory($stage)
            try {
                $lease = [VoidAgent.CompositionLease]::Open($stage,$true,0)
                if (!$lease) { throw 'Missing stage.' }
                try { $MaxBytes -= New-CompositionSourceStage $stage $source $limit }
                finally { $lease.Dispose() }
                if ($rootGit) { Assert-CompositionSelection $Root $approved }
                [IO.Directory]::Move($stage,$target)
            } catch { throw "Source acquisition stopped at '$stage'. $($_.Exception.Message)" }
        }
        $checked = @(Get-CompositionSources -Root $Root -Definition $Definition -RequireClean:$RequireClean -Revision $Revision)
        foreach ($item in $checked) {
            if ($item.Commit -cne $folders[$item.Folder].commit) { throw 'Source changed during acquisition.' }
        }
        $checked
    } finally { Close-CompositionSession $session }
}

# Verify each package independently. Equal names or versions do not imply
# identical contents. Only a collision at the same physical path conflicts.
function Get-CompositionPackages {
    param([string]$Root, $Definition, $Members, [string]$Mode)
    $verified = @{}
    $paths = @{}
    foreach ($claim in $Definition.packages) {
        $manifest = $claim.manifest
        $digest = $claim.sha256
        $selector = $null
        $pin = $null
        if ($claim.Contains('selector')) {
            $selector = Assert-VawSolutionPath $Members[$claim.consumer] $claim.selector
            $pin = Read-CompositionJson ([IO.File]::ReadAllText($selector))
            Assert-CompositionName $pin.productVersion '^\d+(\.\d+){1,3}\z'
            foreach ($field in $pin.catalogSha256,$pin.sdkId) { Assert-CompositionName $field '^[a-f0-9]{64}\z' }
            $base = $manifest -creplace '/[0-9.]+/[0-9a-f]{8}-[0-9a-f]{8}/sdk\.json\z',''
            if ($base -ceq $manifest) { throw 'Expected a versioned SDK selector.' }
            $digest = $pin.catalogSha256
            $manifest = "$base/$($pin.productVersion)/$($pin.sdkId.Substring(0,8))-$($digest.Substring(0,8))/sdk.json"
        }
        $drift = $manifest -cne $claim.manifest -or $digest -cne $claim.sha256
        if ($drift -and $Mode -eq 'qualified') { throw "Changed package pin for '$($claim.consumer)'." }
        $path = Assert-VawSolutionPath $Root $manifest
        if ($paths.ContainsKey($path) -and $paths[$path] -cne $digest) { throw 'Incompatible requirements for a shared package path.' }
        $paths[$path] = $digest
        $cacheKey = $path
        if ($claim.Contains('consumerInputs')) {
            $cacheKey += "|" + $claim.consumer + "|" + (Get-CompositionObjectDigest $claim.consumerInputs)
        }
        if (!$verified.ContainsKey($cacheKey)) {
            $lease = [VoidAgent.CompositionLease]::Open($path,$false,16MB)
            try {
                if (!$lease -or $lease.Stamp.Split(':')[-1] -ne $digest) { throw "Package digest mismatch at '$manifest'." }
                $data = ConvertFrom-Json -InputObject ([Text.Encoding]::UTF8.GetString($lease.ReadBytes())) -AsHashtable -DateKind String
            } finally { if ($lease) { $lease.Dispose() } }
            $base = [IO.Path]::GetDirectoryName($path)
            $entries = @{}
            if ($data.files -is [Collections.IDictionary]) {
                foreach ($key in $data.files.Keys) { $entries.Add($key,$data.files[$key]) }
                if ($data.Contains('graphSha256')) { $entries.Add('graph.json',$data.graphSha256) }
            } elseif ($data.files -is [array]) {
                foreach ($record in $data.files) { $entries.Add($record.path,$record.sha256) }
                if ($data.Contains('profiles')) {
                    foreach ($profile in $data.profiles) {
                        if ($entries.ContainsKey($profile.manifest) -and $entries[$profile.manifest] -cne $profile.manifestSha256) {
                            throw 'Conflicting package profile hashes.'
                        }
                        $entries[$profile.manifest] = $profile.manifestSha256
                    }
                }
            }
            if (!$entries.Count) { throw "No content pins in '$manifest'." }
            if ($claim.Contains('consumerInputs')) {
                foreach ($name in $claim.consumerInputs.Keys) {
                    if ($name -cnotin $entries.Keys) { throw 'Consumer mapping has no matching digest.' }
                }
            }
            foreach ($key in $entries.Keys) {
                Assert-CompositionRelative $key
                Assert-CompositionName $entries[$key] '^[a-f0-9]{64}\z'
                if ($claim.Contains('consumerInputs') -and $claim.consumerInputs.Contains($key)) {
                    $member = $Members[$claim.consumer]
                    $relative = $claim.consumerInputs[$key]
                    $item = Assert-VawSolutionPath $member $relative
                    $tracked = & git --no-optional-locks --no-lazy-fetch --literal-pathspecs -C $member ls-files -v -- $relative
                    if ($LASTEXITCODE -or $tracked -cne "H $relative") { throw 'Consumer package input must be tracked.' }
                } else {
                    $item = Assert-VawSolutionPath $base $key
                }
                if ((Get-CompositionStamp $item).Split(':')[-1] -ne $entries[$key]) {
                    throw "Package content differs at '$manifest' / '$key'."
                }
            }
            $verified[$cacheKey] = @{ Data=$data; Count=$entries.Count }
        }
        $result = $verified[$cacheKey]
        if ($pin -and ($pin.sdkId -cne $result.Data.sdkId -or $pin.productVersion -cne $result.Data.productVersion)) {
            throw 'SDK manifest identity differs from the consumer selection.'
        }
        [pscustomobject]@{
            Consumer=$claim.consumer; Package=$claim.id; Manifest=$manifest
            Sha256=$digest; Files=$result.Count; Drift=$drift
        }
    }
}

function Get-CompositionMemberMap($Composition, $Observed, [string]$Mode) {
    $roots = [ordered]@{}
    if ($Observed.Count -ne $Composition.Definition.sources.Count) { throw 'Unexpected member count.' }
    foreach ($source in $Composition.Definition.sources) {
        $found = @($Observed | Where-Object Id -CEQ $source.id)
        if ($found.Count -ne 1 -or $found[0].Remote -cne $source.repository -or $found[0].Folder -cne $source.folder) {
            throw "Source identity mismatch for '$($source.id)'."
        }
        if ($Mode -eq 'qualified' -and ($found[0].Dirty -or $source.commit -cne $found[0].Commit)) {
            throw "Qualified mode requires a clean checkout at the reviewed commit for '$($source.id)'."
        }
        $roots.Add($source.id,$found[0].Root)
    }
    $roots
}

function Assert-CompositionInputs($Solution, $Members, $Recipe, [string]$RecipePath) {
    # A clean Git status alone cannot see ignored additions or paths hidden
    # by assume-unchanged and skip-worktree. A generated integration must not
    # silently require an extra local source on the next machine.
    $skip = @{}
    foreach ($spec in $Recipe.managed) {
        if ($spec['verifyFileHash']) {
            $skip.Add([IO.Path]::GetFullPath($spec.verifyFileHash.properties,$Members[$spec.member]),$true)
        }
    }
    $sdk = Join-Path $Solution.WorkspaceRoot 'SDKs'
    $paths = @($Solution.Inputs.Keys | Where-Object {
        $_ -ne $RecipePath -and !$skip.ContainsKey($_) -and !$_.StartsWith("$sdk\",[StringComparison]::OrdinalIgnoreCase)
    })
    $matched = 0
    foreach ($rootPath in $Members.Values) {
        $files = @(foreach ($file in $paths) {
            if ($file.StartsWith("$rootPath\",[StringComparison]::OrdinalIgnoreCase)) {
                [IO.Path]::GetRelativePath($rootPath,$file).Replace('\','/')
            }
        })
        if (!$files.Count) { throw 'Missing tracked solution inputs for a member.' }
        $listing = @(& git --no-optional-locks --no-lazy-fetch --literal-pathspecs -C $rootPath ls-files -v -- @files)
        if ($LASTEXITCODE) { throw 'Cannot inspect source input ownership.' }
        foreach ($file in $files) {
            if ("H $file" -cnotin $listing) { throw "Untracked or masked solution input '$file'." }
        }
        $matched += $files.Count
    }
    if ($matched -ne $paths.Count) { throw 'Solution inputs extend beyond their declared owners.' }
}

# Read-only solution planner. Native wrappers describe CMake tasks. No configure, restore or build runs here.
function Assert-VawSolutionPath {
    param([string]$Root, [string]$Path, [switch]$Output)
    $rootPath = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Root))
    $full = [IO.Path]::GetFullPath($Path, $rootPath)
    if (!$full.StartsWith($rootPath + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Solution path escapes its root: $Path"
    }
    for ($p = $full; $p; $p = [IO.Path]::GetDirectoryName($p)) {
        try { $attrs = [IO.File]::GetAttributes($p) }
        catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] {
            if ($Output) { continue }
            throw "Missing solution input: $p"
        }
        if ($attrs -band [IO.FileAttributes]::ReparsePoint) { throw "Solution path contains a link: $p" }
    }
    $full
}

function Get-VawSolutionTools {
    param([string]$WorkspaceRoot, [string]$SdkVersion)
    $locator = Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Microsoft Visual Studio/Installer/vswhere.exe'
    if (![IO.File]::Exists($locator)) { throw 'Visual Studio locator unavailable.' }
    $vs = & $locator -latest -products '*' -version '[18.0,19.0)' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 Microsoft.VisualStudio.Component.VC.CMake.Project -property installationPath
    if (!$vs -or $LASTEXITCODE) { throw 'Visual Studio 2026 x64 C++ and CMake are required.' }
    $cmake = Join-Path $vs 'Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin/cmake.exe'
    $msbuild = Join-Path $vs 'MSBuild/Current/Bin/MSBuild.exe'
    $toolset = [IO.File]::ReadAllText((Join-Path $vs 'VC/Auxiliary/Build/Microsoft.VCToolsVersion.default.txt')).Trim()
    $compiler = Join-Path $vs "VC/Tools/MSVC/$toolset/bin/Hostx64/x64/cl.exe"
    $dotnet = (Get-Command dotnet.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    if ($SdkVersion) {
        if ($SdkVersion -notmatch '^\d+\.\d+\.\d+$') { throw 'Unsupported .NET SDK pin.' }
        $roots = @([IO.Path]::GetDirectoryName($dotnet), $env:DOTNET_ROOT, (Join-Path $WorkspaceRoot ".local/dotnet-sdk-$SdkVersion"))
        $root = $roots | Where-Object { $_ -and [IO.File]::Exists((Join-Path $_ "sdk/$SdkVersion/MSBuild.dll")) } | Select-Object -First 1
        if (!$root) { throw "Missing pinned .NET SDK $SdkVersion." }
        $dotnet = Join-Path $root 'dotnet.exe'
    }
    $python = (Get-Command python.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $tools = [ordered]@{ CMake=$cmake; MSBuild=$msbuild; Compiler=$compiler; DotNet=$dotnet; Python=$python }
    foreach ($file in $tools.Values) {
        if (![IO.File]::Exists($file)) { throw "Required tool unavailable: $file" }
    }
    $tools['CompilerVersion'] = [Diagnostics.FileVersionInfo]::GetVersionInfo($compiler).FileVersion
    $tools['CMakeVersion'] = (& $cmake --version | Select-Object -First 1)
    if ($tools.CMakeVersion -notmatch '^cmake version 4\.(?:[2-9]|\d{2,})\.') { throw 'CMake 4.2+ with Visual Studio 2026 support required.' }
    $tools['DotNetSdk'] = $SdkVersion
    $tools
}

# Only support the concrete declarations represented by this recipe format. This does not evaluate CMake.
function Get-VawNativeDeclarations {
    param($Spec, [string]$Source)
    $targets = [ordered]@{}
    function Add-DeclaredTarget([string]$Name, [string]$File, [bool]$Daily) {
        if ($Name -notmatch '^[A-Za-z0-9_][A-Za-z0-9_.-]*$' -or $targets.Contains($Name)) {
            throw "Invalid or duplicate build target: $Name"
        }
        $targets.Add($Name, @{ File=$File; Daily=$Daily })
    }
    $targetPattern = '(?m)^\s*add_(?:executable|library|custom_target)\s*\(\s*([A-Za-z0-9_][A-Za-z0-9_.-]*)(?=[\s)])(?!\s+(?:INTERFACE|ALIAS|IMPORTED)\b)'
    foreach ($path in $Spec.declarations.Keys) {
        $file = Assert-VawSolutionPath $Source $path
        $contents = Read-SolutionText $file
        $declared = @([regex]::Matches($contents, $targetPattern) | ForEach-Object { $_.Groups[1].Value })
        foreach ($name in $Spec.declarations[$path]) {
            if ($name -cnotin $declared) { throw "Missing CMake declaration for $name in $path." }
            Add-DeclaredTarget $name $file $true
        }
    }
    if ($Spec['subprojects']) {
        $group = $Spec.subprojects
        $parent = Assert-VawSolutionPath $Source $group.directory
        $index = Read-SolutionText (Join-Path $parent 'CMakeLists.txt')
        $definition = Read-SolutionText (Assert-VawSolutionPath $Source $group.definition)
        $command = [regex]::Escape($group.function)
        if ($definition -cnotmatch "(?m)^\s*function\($command\s+(\w+)\)") { throw 'Missing CMake target function.' }
        $argument = [regex]::Escape('$' + '{' + $Matches[1] + '}')
        $suffixes = [regex]::Matches($definition, "(?m)^\s*add_(?:executable|library)\(\s*$argument([\w-]*)(?=\s)")
        $children = [regex]::Matches($index, '(?m)^\s*add_subdirectory\(([\w-]+)\)')
        if (!$suffixes.Count -or !$children.Count) { throw 'Missing native subproject declarations.' }
        foreach ($child in $children) {
            $file = Join-Path $parent ($child.Groups[1].Value + '/CMakeLists.txt')
            $contents = Read-SolutionText $file
            if ($contents -cmatch "(?m)^\s*$command\(([\w-]+)\s") {
                $name = $Matches[1]
                foreach ($suffix in $suffixes) { Add-DeclaredTarget ($name + $suffix.Groups[1].Value) $file $true }
            } elseif ($contents -cmatch $targetPattern) {
                Add-DeclaredTarget $Matches[1] $file $true
            } else { throw "Unsupported native subproject in $file." }
        }
    }
    if ($Spec['tests']) {
        $test = $Spec.tests
        $file = Assert-VawSolutionPath $Source $test.file
        $contents = Read-SolutionText $file
        foreach ($match in [regex]::Matches($contents, $targetPattern)) { Add-DeclaredTarget $match.Groups[1].Value $file $false }
        if ($test['rangeVariable']) {
            $key = [regex]::Escape($test.rangeVariable)
            if ($contents -cnotmatch "(?m)^\s*foreach\($key RANGE 0 (\d+)\)" -or [int]$Matches[1] -gt 256) { throw 'Invalid native test range.' }
            $last = [int]$Matches[1]
            if ($contents -cnotmatch ('(?m)^\s*add_library\(([\w-]+)\$\{' + $key + '\}\s')) { throw 'Missing native test range target.' }
            $prefix = $Matches[1]
            foreach ($i in 0..$last) { Add-DeclaredTarget "$prefix$i" $file $false }
        }
        if ($test['caseList']) {
            $list = [regex]::Escape($test.caseList)
            $variable = [regex]::Escape($test.caseTarget)
            if ($contents -cnotmatch "(?m)^\s*set\($list ([\w -]+)\)") { throw 'Missing native test cases.' }
            $cases = $Matches[1].Trim() -split '\s+'
            if ($contents -cnotmatch ('(?m)^\s*add_library\(\$\{' + $variable + '\}\s') -or
                $contents -cnotmatch ('(?m)^\s*set\(' + $variable + ' ([\w-]+)\$\{\w+\}\)')) { throw 'Missing native test case target.' }
            $prefix = $Matches[1]
            foreach ($case in $cases) { Add-DeclaredTarget "$prefix$case" $file $false }
        }
    }
    if (!$targets.Contains($Spec.primary)) { throw 'The primary CMake target has no declaration.' }
    foreach ($name in $Spec['companions']) {
        if (!$targets.Contains($name) -or $name -eq $Spec.primary) { throw "Invalid companion target $name." }
        $targets.Remove($name)
    }
    if ($Spec['configureProject']) { Add-DeclaredTarget 'ZERO_CHECK' (Join-Path $Source 'CMakeLists.txt') $true }
    $targets
}

function New-VawCompositionSolutionPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$RecipePath,
        [Parameter(Mandatory)][Collections.IDictionary]$Members,
        [Parameter(Mandatory)][string]$OutputRoot
    )
    $WorkspaceRoot = [IO.Path]::GetFullPath($WorkspaceRoot)
    $OutputRoot = Assert-VawSolutionPath $WorkspaceRoot $OutputRoot -Output
    $RecipePath = [IO.Path]::GetFullPath($RecipePath)
    $inputs = [ordered]@{}
    $files = [ordered]@{}
    $projects = [ordered]@{}
    $roots = @{}
    $primary = @{}
    function Read-SolutionText([string]$Path, [switch]$Digest, [string]$Root = $WorkspaceRoot) {
        $path = Assert-VawSolutionPath $Root $Path
        $bytes = [IO.File]::ReadAllBytes($path)
        $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
        if ($inputs.Contains($path) -and $inputs[$path] -ne $hash) { throw "Solution input changed: $path" }
        $inputs[$path] = $hash
        if ($Digest) { return $hash }
        [Text.UTF8Encoding]::new($false, $true).GetString($bytes).TrimStart([char]0xFEFF)
    }
    function Add-SolutionFile([string]$Name, [string]$Text) {
        $path = Assert-VawSolutionPath $OutputRoot $Name -Output
        $files.Add($path, [pscustomobject]@{ Path=$Name; Bytes=[Text.Encoding]::UTF8.GetBytes($Text.Replace("`r`n","`n").TrimEnd() + "`n") })
    }
    function Add-Project([string]$Path, [string]$Folder, [bool]$Daily, [bool]$Build, [bool]$Startup, [string]$Requires) {
        if ($Folder -notmatch '^[\w.-]+(/[\w.-]+)*$') { throw "Invalid solution folder: $Folder" }
        $relative = [IO.Path]::GetRelativePath($OutputRoot, $Path).Replace('\','/')
        $projects.Add($Path, @{ Name=$relative; Folder=$Folder; Daily=$Daily; Build=$Build; Startup=$Startup; Requires=$Requires })
    }
    function Get-MemberRoot([string]$Key) {
        if (!$roots.ContainsKey($Key)) { throw "Unknown solution member: $Key" }
        $roots[$Key]
    }
    function Get-XmlText([string]$Value) { [Security.SecurityElement]::Escape($Value) }

    foreach ($key in $Members.Keys) {
        if ($key -notmatch '^[\w.-]+$') { throw "Invalid solution member key: $key" }
        $roots[$key] = Assert-VawSolutionPath $WorkspaceRoot $Members[$key]
    }
    $recipe = Read-SolutionText $RecipePath -Root ([IO.Path]::GetDirectoryName($RecipePath)) | ConvertFrom-Json -AsHashtable
    if ($recipe.schemaVersion -ne 1 -or $recipe.name -notmatch '^[\w-][\w.-]*$' -or !$recipe.configurations.Count) { throw 'Invalid solution recipe.' }
    foreach ($path in $recipe.requiredFiles) {
        if ($path -notmatch '^SDKs/[\w./-]+$' -or $path.Contains('..')) { throw "Invalid SDK input: $path" }
        $null = Read-SolutionText $path -Digest
    }
    foreach ($pair in $recipe['catalogDigests']) {
        $manifest = Read-SolutionText $pair.manifest | ConvertFrom-Json -AsHashtable
        if ($manifest[$pair.key] -ne (Read-SolutionText $pair.file -Digest)) { throw "Catalog digest mismatch: $($pair.file)" }
    }
    $baseline = $null
    if ($recipe['baseline']) {
        $selection = $recipe.baseline
        $baseline = Read-SolutionText (Assert-VawSolutionPath (Get-MemberRoot $selection.member) $selection.source) | ConvertFrom-Json -AsHashtable
        if ($baseline.productVersion -notmatch '^\d+(\.\d+){3}$' -or $baseline.sdkId -notmatch '^[a-f0-9]{64}$' -or
            $baseline.catalogSha256 -notmatch '^[a-f0-9]{64}$' -or $baseline.profile -notmatch '^[\w.-]+$' -or
            $baseline.configuration -cnotin $recipe.configurations) { throw 'Invalid SDK baseline selection.' }
        $directory = $selection.root + '/' + $baseline.productVersion + '/' + $baseline.sdkId.Substring(0,8) + '-' + $baseline.catalogSha256.Substring(0,8)
        $baselineRoot = Assert-VawSolutionPath $WorkspaceRoot $directory
        $manifest = Join-Path $baselineRoot 'sdk.json'
        $catalog = Read-SolutionText $manifest | ConvertFrom-Json -AsHashtable
        if ($inputs[$manifest] -ne $baseline.catalogSha256 -or $catalog.sdkId -ne $baseline.sdkId -or
            $catalog.productVersion -ne $baseline.productVersion -or
            !($catalog.profiles | Where-Object { $_.profile -ceq $baseline.profile -and $_.configuration -ceq $baseline.configuration })) {
            throw 'SDK catalog does not match the selected consumer baseline.'
        }
        foreach ($name in $selection.requiredFiles) { $null = Read-SolutionText (Assert-VawSolutionPath $baselineRoot $name) -Digest }
    }
    $sdkVersion = ''
    $sdkProperties = [ordered]@{}
    foreach ($spec in $recipe.managed) {
        $member = Get-MemberRoot $spec.member
        $globalJson = Join-Path $member 'global.json'
        if ([IO.File]::Exists($globalJson)) {
            $pin = (Read-SolutionText $globalJson | ConvertFrom-Json -AsHashtable).sdk
            if ($pin['rollForward'] -eq 'disable') {
                if ($sdkVersion -and $sdkVersion -ne $pin.version) { throw 'Conflicting pinned .NET SDK versions.' }
                $sdkVersion = $pin.version
            }
        }
        if ($spec['verifyFileHash']) {
            # Resolve only simple literal properties from the local selection. Never evaluate arbitrary MSBuild.
            $selection = $spec.verifyFileHash
            $propsFile = Assert-VawSolutionPath $member $selection.properties -Output
            $hasProps = [IO.File]::Exists($propsFile)
            if ($hasProps) { [xml]$props = Read-SolutionText $propsFile }
            $catalogPath = Assert-VawSolutionPath $WorkspaceRoot $selection.catalog
            $catalog = Read-SolutionText $catalogPath | ConvertFrom-Json -AsHashtable
            if ($inputs[$catalogPath] -ne $selection.sha256) { throw 'Managed SDK catalog mismatch.' }
            $sdkRoot = [IO.Path]::GetDirectoryName($catalogPath)
            $pins = @{ 'sdk.json'=$selection.sha256 }
            foreach ($entry in $catalog.files) { $pins.Add($entry.path, $entry.sha256) }
            [xml]$contract = Read-SolutionText (Assert-VawSolutionPath $member $spec.verifyFileHash.targets)
            $checks = $contract.SelectNodes('//VerifyFileHash')
            if (!$checks.Count) { throw 'Missing SDK file checks.' }
            foreach ($check in $checks) {
                if ($check.File -notmatch '^\$\((\w+)\)/([\w./-]+)$') { throw 'Unsupported SDK file.' }
                $rootKey = $Matches[1]
                $sdkFile = $Matches[2]
                if ($check.Hash -notmatch '^\$\((\w+)\)$') { throw 'Unsupported SDK selection.' }
                $hashKey = $Matches[1]
                if ($pins[$sdkFile] -ne (Read-SolutionText (Assert-VawSolutionPath $sdkRoot $sdkFile) -Digest)) { throw "SDK digest mismatch: $sdkFile" }
                if ($hasProps -and ([string]$props.Project.PropertyGroup.$rootKey -ne $sdkRoot -or
                    [string]$props.Project.PropertyGroup.$hashKey -ne $pins[$sdkFile])) { throw "Local SDK selection differs: $sdkFile" }
                $sdkProperties[$rootKey] = $sdkRoot
                $sdkProperties[$hashKey] = $pins[$sdkFile]
            }
        }
        $source = Assert-VawSolutionPath $member $spec.source
        if ($source.EndsWith('.slnx')) {
            [xml]$solution = Read-SolutionText $source
            $items = $solution.SelectNodes('/Solution//Project')
            if (!$items.Count) { throw "No managed projects: $source" }
            foreach ($item in $items) {
                $file = Assert-VawSolutionPath $member ([IO.Path]::GetFullPath($item.Path, [IO.Path]::GetDirectoryName($source)))
                if (!$file.EndsWith('.csproj')) { throw "Unsupported managed project: $file" }
                Add-Project $file $spec.folder (!$file.EndsWith('.Tests.csproj')) $true $false ''
            }
        } elseif ($source.EndsWith('.csproj')) {
            Add-Project $source $spec.folder $true $true ([bool]$spec['startup']) ''
        } else { throw "Unsupported managed solution input: $source" }
    }
    $tools = Get-VawSolutionTools $WorkspaceRoot $sdkVersion
    $groups = if ($recipe['groups']) { $recipe.groups } else { '*' }
    $configs = foreach ($group in $groups) {
        if ($group -ne '*' -and $group -notmatch '^\w+$') { throw 'Invalid solution group.' }
        foreach ($mode in $recipe.configurations) {
            if ($mode -cnotin 'Debug','Release') { throw 'Unsupported solution configuration.' }
            $type = if ($group -eq @($groups)[0]) { $mode } else { "$group $mode" }
            @{ Type=$type; Group=$group; Mode=$mode }
        }
    }
    $projectModes = foreach ($mode in $recipe.configurations) {
        "    <ProjectConfiguration Include=`"$mode|x64`"><Configuration>$mode</Configuration><Platform>x64</Platform></ProjectConfiguration>"
    }
    foreach ($spec in $recipe.native) {
        $key = $spec.member
        $source = Get-MemberRoot $key
        if ($spec['source']) { $source = Assert-VawSolutionPath $source $spec.source }
        $targets = Get-VawNativeDeclarations $spec $source
        $folder = "native/$key"
        $base = Join-Path $OutputRoot $folder
        $sourcePath = [IO.Path]::GetRelativePath($base, $source)
        if ($sourcePath -notmatch '^[\w .\\/-]+$') { throw "Unsupported native source path: $sourcePath" }
        $arguments = foreach ($option in $spec.options.Keys) {
            $value = $spec.options[$option]
            if ($option -notmatch '^\w+$' -or $value -notmatch '^(@\w+/)?[\w./-]+$' -or $value.Contains('..')) { throw "Invalid CMake option: $option" }
            if ($value -eq '@baseline/profile') { $value = $baseline.profile }
            if ($value -eq '@baseline/root') { $value = '@workspace/' + [IO.Path]::GetRelativePath($WorkspaceRoot, $baselineRoot).Replace('\','/') }
            if ($value -match '^@build/(.+)$') {
                $value = '$(CompositionBuildRoot)\' + $Matches[1].Replace('/','\')
            } elseif ($value.StartsWith('@')) {
                if ($value -match '^@member/([^/]+)/(.+)$') {
                    $path = Assert-VawSolutionPath (Get-MemberRoot $Matches[1]) $Matches[2]
                } elseif ($value -match '^@workspace/(SDKs/.+)$') {
                    $path = Assert-VawSolutionPath $WorkspaceRoot $Matches[1]
                } else { throw "Unsupported input for $option" }
                $relative = [IO.Path]::GetRelativePath($base, $path)
                if ($relative -notmatch '^[\w .\\/-]+$') { throw "Unsupported native dependency path: $relative" }
                $value = '$(MSBuildThisFileDirectory)' + $relative
            }
            '"-D' + $option + '=' + $value + '"'
        }
        $common = @'
<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <ItemGroup Label="ProjectConfigurations">
{0}
  </ItemGroup>
  <Import Project="$(VCTargetsPath)\Microsoft.Cpp.Default.props" />
  <PropertyGroup Label="Configuration">
    <ConfigurationType>Makefile</ConfigurationType>
  </PropertyGroup>
  <Import Project="$(VCTargetsPath)\Microsoft.Cpp.props" />
  <PropertyGroup>
    <CMakeTool>$(VSInstallDir)Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe</CMakeTool>
    <NativeSource>$(MSBuildThisFileDirectory){1}</NativeSource>
    <HasBuildRoot Condition="$([System.Text.RegularExpressions.Regex]::IsMatch('$(CompositionBuildRoot)', '^[a-zA-Z]:[\\/][^\\/]')) And Exists('$(CompositionBuildRoot)')">true</HasBuildRoot>
    <NMakeBuildCommandLine>echo Provide an existing registered CompositionBuildRoot &amp; exit /b 1</NMakeBuildCommandLine>
    <NMakeReBuildCommandLine>$(NMakeBuildCommandLine)</NMakeReBuildCommandLine>
    <NMakeCleanCommandLine>$(NMakeBuildCommandLine)</NMakeCleanCommandLine>
  </PropertyGroup>
  <PropertyGroup Condition="'$(HasBuildRoot)' == 'true'">
    <NativeBuild>$(CompositionBuildRoot)\{2}</NativeBuild>
    <Configure>"$(CMakeTool)" -S "$(NativeSource)" -B "$(NativeBuild)" -G "Visual Studio 18 2026" -A x64 -T host=x64 -DFETCHCONTENT_FULLY_DISCONNECTED=ON {3}</Configure>
    <CompileCommand>"$(CMakeTool)" --build "$(NativeBuild)" --config "$(Configuration)" --parallel 2 --target $(NativeTargets)</CompileCommand>
    <NMakeBuildCommandLine>$(Configure) &amp;&amp; $(CompileCommand)</NMakeBuildCommandLine>
    <NMakeReBuildCommandLine>$(Configure) &amp;&amp; $(CompileCommand) --clean-first</NMakeReBuildCommandLine>
    <NMakeCleanCommandLine>"$(CMakeTool)" --build "$(NativeBuild)" --config "$(Configuration)" --target clean</NMakeCleanCommandLine>
    <NMakeBuildCommandLine Condition="'$(NativeTargets)' == 'ZERO_CHECK'">$(Configure)</NMakeBuildCommandLine>
    <NMakeReBuildCommandLine Condition="'$(NativeTargets)' == 'ZERO_CHECK'">$(Configure)</NMakeReBuildCommandLine>
  </PropertyGroup>
  <Target Name="RequireCompositionRoot" BeforeTargets="PrepareForBuild;Build;Rebuild;Clean;ClCompile">
    <Error Condition="'$(HasBuildRoot)' != 'true'" Text="Provide an existing absolute CompositionBuildRoot for the registered build." />
  </Target>
  <Import Project="$(VCTargetsPath)\Microsoft.Cpp.targets" />
</Project>
'@ -f ($projectModes -join "`n"), $sourcePath, $key, ($arguments -join ' ')
        Add-SolutionFile "$folder/CMake.targets" $common
        foreach ($name in $targets.Keys) {
            $target = $targets[$name]
            $isPrimary = $name -ceq $spec.primary
            $buildNames = if ($isPrimary) { (@($name) + @($spec['companions'])) -join ' ' } else { $name }
            $identifier = [Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("$key/$name"))
            $guid = [guid]::new([byte[]]$identifier[0..15]).ToString('B')
            $path = "$folder/$name.vcxproj"
            $file = Join-Path $OutputRoot $path
            if ($isPrimary) { $primary.Add($key, $file) }
            $requires = if ($isPrimary) { [string]$spec['requires'] } else { '' }
            $section = if ($target.Daily) { $spec.folder } else { $spec.folder + '/Tests' }
            $declaration = [IO.Path]::GetRelativePath($base, $target.File)
            $wrapper = @'
<Project DefaultTargets="Build" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup Label="Globals">
    <ProjectGuid>{0}</ProjectGuid>
    <Keyword>MakeFileProj</Keyword>
    <ProjectName>{1}</ProjectName>
    <NativeTargets>{2}</NativeTargets>
  </PropertyGroup>
  <ItemGroup><None Include="{3}" /></ItemGroup>
  <Import Project="CMake.targets" />
</Project>
'@ -f $guid, $name, $buildNames.Trim(), (Get-XmlText $declaration)
            Add-SolutionFile $path $wrapper
            Add-Project $file $section $target.Daily $isPrimary $false $requires
            $projects[$file].Id = $guid.Trim('{}')
        }
    }

    $references = [Collections.Generic.List[object]]::new()
    foreach ($file in $projects.Keys) {
        if (!$file.EndsWith('.csproj')) { continue }
        [xml]$project = Read-SolutionText $file
        $dir = [IO.Path]::GetDirectoryName($file)
        foreach ($node in $project.SelectNodes('//*[local-name()="ProjectReference" and @Include]')) {
            $path = $node.Include
            if ($path -match '^\$\((\w+)\)[\\/](.+)$') {
                $prop = $Matches[1]
                $suffix = $Matches[2]
                if (!$recipe['referenceProperties'] -or !$recipe.referenceProperties[$prop]) { throw "Unresolved project reference: $path" }
                $path = Assert-VawSolutionPath (Get-MemberRoot $recipe.referenceProperties[$prop]) $suffix
            } else {
                $path = Assert-VawSolutionPath $WorkspaceRoot ([IO.Path]::GetFullPath($path, $dir))
            }
            if (!$projects.Contains($path)) { throw "Referenced project missing from solution: $path" }
            $references.Add(@{ From=$file; To=$path })
        }
    }
    $solutionName = $recipe.name + '.slnx'
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add('<Solution>')
    $lines.Add('  <Configurations>')
    foreach ($entry in $configs) { $lines.Add('    <BuildType Name="' + $entry.Type + '" />') }
    $lines.Add('    <Platform Name="x64" />')
    $lines.Add('  </Configurations>')
    $daily = [Collections.Generic.List[string]]::new()
    foreach ($folder in ($projects.Values.Folder | Sort-Object -Unique)) {
        $lines.Add('  <Folder Name="/' + $folder + '/">')
        foreach ($item in $projects.Values) {
            if ($item.Folder -ne $folder) { continue }
            if ($item.Daily) { $daily.Add($item.Name.Replace('/','\')) }
            $attributes = if ($item['Id']) { ' Id="' + $item.Id + '"' } elseif ($item.Startup) { ' DefaultStartup="true"' } else { '' }
            $lines.Add('    <Project Path="' + (Get-XmlText $item.Name) + '"' + $attributes + '>')
            if ($item.Requires) {
                if (!$primary.ContainsKey($item.Requires)) { throw "Missing native dependency: $($item.Requires)" }
                $dependency = $projects[$primary[$item.Requires]].Name
                $lines.Add('      <BuildDependency Project="' + (Get-XmlText $dependency) + '" />')
            }
            if ($item.Name.EndsWith('.csproj')) { $lines.Add('      <Platform Solution="*|x64" Project="Any CPU" />') }
            foreach ($entry in $configs) {
                $selection = $entry.Type + '|x64'
                if ($entry.Mode -ne $entry.Type) { $lines.Add('      <BuildType Solution="' + $selection + '" Project="' + $entry.Mode + '" />') }
                if (!$item.Build -or ($entry.Group -ne '*' -and $entry.Group -ne $folder.Split('/')[0])) {
                    $lines.Add('      <Build Solution="' + $selection + '" Project="false" />')
                }
            }
            $lines.Add('    </Project>')
        }
        $lines.Add('  </Folder>')
    }
    $lines.Add('</Solution>')
    if (!$daily.Count) { throw 'The solution filter is empty.' }
    Add-SolutionFile $solutionName ($lines -join "`n")
    $filterName = $recipe.name + '.slnf'
    $filter = [ordered]@{ solution=[ordered]@{ path=$solutionName; projects=$daily.ToArray() } }
    Add-SolutionFile $filterName ($filter | ConvertTo-Json -Depth 5)
    [pscustomobject]@{
        Files=@($files.Values); Inputs=$inputs; Tools=$tools; SdkProperties=$sdkProperties
        Solution=$solutionName; Filter=$filterName; ProjectCount=$projects.Count; FilterCount=$daily.Count
        ReferenceCount=$references.Count; WorkspaceRoot=$WorkspaceRoot; OutputRoot=$OutputRoot
    }
}

function Test-VawCompositionSolution {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$OutputRoot,
        [Parameter(Mandatory)]$Plan
    )
    $OutputRoot = Assert-VawSolutionPath $WorkspaceRoot $OutputRoot
    if ($Plan.OutputRoot -ne $OutputRoot -or $Plan.WorkspaceRoot -ne [IO.Path]::GetFullPath($WorkspaceRoot)) { throw 'Solution plan root mismatch.' }
    foreach ($path in $Plan.Inputs.Keys) {
        $file = Assert-VawSolutionPath ([IO.Path]::GetDirectoryName($path)) $path
        if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $Plan.Inputs[$path]) { throw "Solution input changed: $file" }
    }
    foreach ($file in $Plan.Files) {
        $path = Assert-VawSolutionPath $OutputRoot $file.Path
        $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($file.Bytes))
        if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $hash) { throw "Solution output differs from plan: $path" }
    }
    $filterFile = Assert-VawSolutionPath $OutputRoot $Plan.Filter
    $filter = [IO.File]::ReadAllText($filterFile) | ConvertFrom-Json -AsHashtable
    $solutionFile = Assert-VawSolutionPath $OutputRoot $filter.solution.path
    if ($filter.solution.path -cne $Plan.Solution) { throw 'Unexpected solution in filter.' }
    [xml]$solution = [IO.File]::ReadAllText($solutionFile)
    $paths = @{}
    foreach ($item in $solution.SelectNodes('/Solution//Project')) {
        $path = Assert-VawSolutionPath $WorkspaceRoot ([IO.Path]::GetFullPath($item.Path, $OutputRoot))
        $paths.Add($path, $true)
        if ($path.EndsWith('.vcxproj')) {
            [xml]$project = [IO.File]::ReadAllText($path)
            foreach ($ref in $project.SelectNodes('//*[local-name()="None"]/@Include | //*[local-name()="Import"]/@Project')) {
                $null = Assert-VawSolutionPath $WorkspaceRoot ([IO.Path]::GetFullPath($ref.Value,[IO.Path]::GetDirectoryName($path)))
            }
        }
    }
    foreach ($dep in $solution.SelectNodes('//BuildDependency')) {
        if (!$paths.ContainsKey([IO.Path]::GetFullPath($dep.Project, $OutputRoot))) { throw 'Unresolved solution build dependency.' }
    }
    $daily = @{}
    foreach ($name in $filter.solution.projects) {
        $path = [IO.Path]::GetFullPath($name, $OutputRoot)
        if (!$paths.ContainsKey($path)) { throw "Unknown solution filter project: $name" }
        $daily.Add($path, $true)
    }
    if ($paths.Count -ne $Plan.ProjectCount -or $daily.Count -ne $Plan.FilterCount) { throw 'Unexpected solution project count.' }
    [pscustomobject]@{ ProjectCount=$paths.Count; FilterCount=$daily.Count; ReferenceCount=$Plan.ReferenceCount; Verified=$true }
}

# Shared workspace entry point
function Get-WorkspaceDirectory([string]$Path) {
    if (!$IsWindows -or $Path -notmatch '^[A-Za-z]:[\\/].' -or $Path -match '(?:^|[\\/])\.\.?(?:[\\/]|$)') {
        throw 'Supply an absolute local Windows path.'
    }
    $full = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Path))
    $lease = [VoidAgent.CompositionLease]::Open($full,$true,0)
    if (!$lease) { throw "Directory unavailable: $full" }
    $lease.Dispose()
    $full
}

function Test-InstalledWorkplace([string]$Path) {
    # A fresh preparation can already have a composition journal. Other
    # governance records require the actual installation and its authority.
    $gov = Join-Path $Path '.governance'
    foreach ($folder in $gov,(Join-Path $gov 'state')) {
        if (![IO.Directory]::Exists($folder)) { return $false }
        $null = Get-WorkspaceDirectory $folder
        $own = if ($folder -eq $gov) { 'state' } else { 'composition' }
        foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($folder)) {
            if ([IO.Path]::GetFileName($entry) -cne $own) { return $true }
        }
    }
    $false
}

function Get-WorkspaceReview($Context) {
    $inputSet = Read-CompositionDefinition $Context.Repo $Context.Revision
    if (($inputSet.Definition.schemaVersion -eq 2) -ne ($Context.Root -ieq $Context.Repo)) {
        throw 'The composition does not match this workspace layout.'
    }
    $sources = @(Get-CompositionSources -Root $Context.Root -Definition $inputSet.Definition -Revision $Context.Revision)
    $memberRoots = Get-CompositionMemberMap $inputSet $sources $Context.Mode
    $fingerprint = 'unregistered'
    if (Test-InstalledWorkplace $Context.Root) {
        if ($standalone) { throw 'Use the installed VAW runtime to prepare this workspace.' }
        $installed = Get-CompositionAuthority -Root $Context.Root -RuntimeRoot $Context.Runtime
        $null = Get-CompositionMemberMap $inputSet $installed.Members $Context.Mode
        $activeFile = [IO.Path]::GetFullPath(".governance/workplaces/$($inputSet.Workplace.id)/workplace.json",$Context.Root)
        if ($installed.Workplace.id -cne $inputSet.Workplace.id -or
            (Get-CompositionStamp $activeFile).Split(':')[-1] -ne $inputSet.Definition.workplaceSha256) {
            throw 'The local workplace projection differs from the approved definition.'
        }
        foreach ($expected in $sources) {
            $actual = $installed.Members | Where-Object Id -CEQ $expected.Id
            if ($actual.Root -ine $expected.Root -or $actual.Commit -cne $expected.Commit -or $actual.Dirty -ne $expected.Dirty) {
                throw 'Installed and independent source resolutions differ.'
            }
        }
        $fingerprint = $installed.Fingerprint
    }
    $subdir = if ($fingerprint -eq 'unregistered') { 'Integration' } else { '.governance/state/composition/current' }
    $destination = [IO.Path]::GetFullPath($subdir,$Context.Root)
    $packages = @(Get-CompositionPackages $Context.Root $inputSet.Definition $memberRoots $Context.Mode)
    $recipePath = Join-Path $Context.Repo 'recipes/solution.json'
    $solution = New-VawCompositionSolutionPlan -WorkspaceRoot $Context.Root -RecipePath $recipePath -Members $memberRoots -OutputRoot $destination
    if ($solution.Inputs[$recipePath] -ne $inputSet.Definition.recipeSha256) { throw 'Solution recipe changed during review.' }
    if ($Context.Mode -eq 'qualified') { Assert-CompositionInputs $solution $memberRoots $inputSet.Recipe $recipePath }
    $digests = [ordered]@{}
    foreach ($output in $solution.Files) {
        $key = "$subdir/$($output.Path.Replace('\','/'))"
        Assert-CompositionOutputPath $key
        $digests.Add($key,(Get-CompositionDigest $output.Bytes))
    }
    $drift = @(foreach ($member in $sources) {
        $pin = $inputSet.Definition.sources | Where-Object id -CEQ $member.Id
        if ($member.Commit -cne $pin.commit -or $member.Dirty) { $member.Id }
    })
    $observation = [ordered]@{
        Context=$Context; RootIdentity=$inputSet.Identity; Authority=$fingerprint; Sources=$sources; Packages=$packages
        Inputs=$solution.Inputs; Tools=$solution.Tools; Outputs=$digests
    }
    [pscustomobject]@{
        Identity=Get-CompositionObjectDigest $observation
        Workspace=$inputSet.Workplace.id; Sources=$sources; Order=$inputSet.Order; Drift=$drift
        Packages=$packages; Prefix=$subdir; Solution=$solution; OutputHashes=$digests
    }
}

$Root = Get-WorkspaceDirectory $Root
Assert-CompositionGitEnvironment
if ($standalone -and $Action -ne 'inspect' -and (Test-InstalledWorkplace $Root)) {
    throw 'This workspace has a private installation. Run the operation through VAW.'
}
if ($Action -eq 'restore') {
    if (!$OperationId) { throw 'Specify the exact composition OperationId to restore.' }
    return Undo-CompositionWrite -Root $Root -OperationId $OperationId
}
if (!$DefinitionRoot) { $DefinitionRoot = $Root }
$DefinitionRoot = Get-WorkspaceDirectory $DefinitionRoot
if ($Root -ine $DefinitionRoot -and [IO.Path]::GetDirectoryName($Root) -ine [IO.Path]::GetDirectoryName($DefinitionRoot)) {
    throw 'Use the workspace Git root or a legacy sibling definition.'
}
if ($Action -in 'inspect','acquire') {
    if (!$Revision -and $Action -eq 'inspect') { $Revision = (Get-CompositionGitState $DefinitionRoot).Commit }
    $definition = Read-CompositionDefinition $DefinitionRoot $Revision
    if (($definition.Definition.schemaVersion -eq 2) -ne ($Root -ieq $DefinitionRoot)) {
        throw 'The composition does not match this workspace layout.'
    }
    if ($Action -eq 'acquire' -and ((Test-InstalledWorkplace $Root) -or !$SourceBytes)) {
        throw 'Acquisition needs an unregistered destination and a separate nonzero SourceBytes budget.'
    }
    $showMissing = $Action -eq 'inspect' -and $definition.Definition.schemaVersion -eq 2
    $members = @(Get-CompositionSources -Root $Root -Definition $definition.Definition -Acquire:($Action -eq 'acquire') -RequireClean:($Mode -eq 'qualified') -MaxBytes $SourceBytes -Revision $Revision -ReportMissing:$showMissing)
    $missing = @($members | Where-Object { !$_.Commit } | ForEach-Object { $_.Id })
    if (!$missing.Count) { $null = Get-CompositionMemberMap $definition $members $Mode }
    $state = if ($missing.Count) { 'missing_sources' } else { 'inspected' }
    return [pscustomobject]@{
        State=$state; Revision=$Revision; Members=$members; Missing=$missing; Order=$definition.Order
        Pins=$definition.Definition.sources; Packages=$definition.Definition.packages
        Files=$definition.Files; SourceByteBudget=$SourceBytes
    }
}

$reviewContext = [ordered]@{
    Root=$Root; Repo=$DefinitionRoot; Runtime=$runtimePath; Revision=$Revision; Mode=$Mode; MaxBytes=$MaxBytes
}
$review = Get-WorkspaceReview $reviewContext
$proposed = @(foreach ($output in $review.Solution.Files) {
    $key = "$($review.Prefix)/$($output.Path.Replace('\','/'))"
    $stamp = Get-CompositionStamp ([IO.Path]::GetFullPath($key,$Root))
    $previous = $stamp.Split(':')[-1]
    # Never claim a foreign file for replacement, even at a known name.
    # Restore a prior generation with its transaction before changing it.
    if ($previous -ne 'absent' -and $previous -ne $review.OutputHashes[$key]) {
        throw "Different output at '$key'. Review the file or restore its previous operation first."
    }
    @{ Path=$key; Bytes=$output.Bytes; Before=$previous; Stamp=$stamp }
})
$prior = @($proposed | ForEach-Object { $_.Stamp })
$approval = Get-CompositionObjectDigest ([ordered]@{ Review=$review.Identity; Prior=$prior })
if ($Action -eq 'prepare' -and $PlanId -cne $approval) { throw 'Missing or stale PlanId. Review a new preview.' }
if ($Action -eq 'verify' -and 'absent' -in $prior) { throw 'Missing composition output.' }
$reviewedIdentity = $review.Identity
$verify = {
    param($phase)
    if ($phase -eq 'before') {
        foreach ($expected in $proposed) {
            Assert-CompositionStamp ([IO.Path]::GetFullPath($expected.Path,$reviewContext.Root)) $expected.Stamp
        }
    }
    if ($Action -ne 'preview') {
        $current = Get-WorkspaceReview $reviewContext
        if ($current.Identity -cne $reviewedIdentity) { throw 'Composition inputs changed after review.' }
        if ($phase -eq 'after') {
            $checked = Test-VawCompositionSolution -WorkspaceRoot $reviewContext.Root -OutputRoot $current.Solution.OutputRoot -Plan $current.Solution
            if (!$checked.Verified) { throw 'Solution verification failed.' }
        }
    }
}
$tx = Invoke-CompositionWrite -Root $Root -Files $proposed -MaxBytes $MaxBytes -Validate $verify -WhatIf:($Action -ne 'prepare')
[pscustomobject]@{
    State=$tx.State; OperationId=$tx.OperationId; PlanId=$approval; Mode=$Mode
    Workspace=$review.Workspace; Revision=$Revision; Members=$review.Sources; Drift=$review.Drift
    Packages=$review.Packages; Order=$review.Order; Tools=$review.Solution.Tools
    SdkProperties=$review.Solution.SdkProperties; Changed=$tx.Changed
    Solution=Join-Path $review.Solution.OutputRoot $review.Solution.Solution
    Filter=Join-Path $review.Solution.OutputRoot $review.Solution.Filter
    Projects=$review.Solution.ProjectCount; Filtered=$review.Solution.FilterCount
    References=$review.Solution.ReferenceCount; Files=$proposed.Count
    Bytes=($proposed | ForEach-Object { $_.Bytes.Length } | Measure-Object -Sum).Sum
}
