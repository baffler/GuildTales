# Builds the release zip: dist\GuildTales-<version>.zip, holding one folder, GuildTales,
# to unzip into World of Warcraft\_forever_\Interface\AddOns.
#
# It packs the last commit (or the commit, tag or branch given as -Ref), never the
# working folder, so a release is always something git can show again. The version is
# the one in GuildTales.toc at that commit. Files marked export-ignore in .gitattributes
# (the roadmap, this script) are left out.
#
#   .\package.ps1            the last commit
#   .\package.ps1 -Ref v0.6.0
param([string]$Ref = "HEAD")

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path

function Fail($message) {
    Write-Host "package: $message" -ForegroundColor Red
    exit 1
}

$commit = (git -C $root rev-parse --short $Ref)
if ($LASTEXITCODE -ne 0) { Fail "git doesn't know '$Ref'." }

$toc = git -C $root show "${Ref}:GuildTales.toc"
if ($LASTEXITCODE -ne 0) { Fail "no GuildTales.toc at $Ref." }
$versionLine = $toc | Where-Object { $_ -match '^## Version:\s*(\S+)' } | Select-Object -First 1
if (-not $versionLine) { Fail "GuildTales.toc has no '## Version:' line." }
$version = ($versionLine -replace '^## Version:\s*', '').Trim()

# The version the addon tells guildmates has to be the same one.
$core = git -C $root show "${Ref}:Core.lua"
$coreLine = $core | Where-Object { $_ -match '^ns\.VERSION\s*=\s*"([^"]+)"' } | Select-Object -First 1
if (-not $coreLine -or $coreLine -notmatch [regex]::Escape("`"$version`"")) {
    Fail "GuildTales.toc says $version but Core.lua says: $coreLine"
}

# Every file the TOC loads has to be in that commit.
$missing = @()
foreach ($line in $toc) {
    $file = $line.Trim()
    if ($file -eq "" -or $file.StartsWith("#")) { continue }
    git -C $root cat-file -e "${Ref}:$($file -replace '\\', '/')" 2>$null
    if ($LASTEXITCODE -ne 0) { $missing += $file }
}
if ($missing.Count -gt 0) { Fail "the TOC lists files that aren't committed: $($missing -join ', ')" }

if (git -C $root status --porcelain) {
    Write-Host "package: there are uncommitted changes. They are NOT in the zip." -ForegroundColor Yellow
}

$dist = Join-Path $root "dist"
New-Item -ItemType Directory -Force -Path $dist | Out-Null
$zip = Join-Path $dist "GuildTales-$version.zip"
if (Test-Path $zip) { Remove-Item $zip -Confirm:$false }
git -C $root archive --format=zip --prefix=GuildTales/ -o $zip $Ref
if ($LASTEXITCODE -ne 0) { Fail "git archive failed." }

# Developer-only files (export-ignore: Probe.lua, Icons.lua) aren't in the zip, so the
# zip's TOC mustn't list them either, or the game reports them missing.
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [System.IO.Compression.ZipFile]::Open($zip, [System.IO.Compression.ZipArchiveMode]::Update)
try {
    $names = @{}
    foreach ($entry in $archive.Entries) { $names[$entry.FullName] = $true }
    $tocEntry = $archive.GetEntry("GuildTales/GuildTales.toc")
    $reader = New-Object System.IO.StreamReader($tocEntry.Open())
    $lines = $reader.ReadToEnd() -split "`r?`n"
    $reader.Close()
    $kept = @()
    $dropped = @()
    foreach ($line in $lines) {
        $file = $line.Trim()
        if ($file -ne "" -and -not $file.StartsWith("#") -and -not $names.ContainsKey("GuildTales/" + ($file -replace '\\', '/'))) {
            $dropped += $file
            continue
        }
        $kept += $line
    }
    if ($dropped.Count -gt 0) {
        $tocEntry.Delete()
        $tocEntry = $archive.CreateEntry("GuildTales/GuildTales.toc")
        $writer = New-Object System.IO.StreamWriter($tocEntry.Open(), (New-Object System.Text.UTF8Encoding($false)))
        $writer.Write($kept -join "`r`n")
        $writer.Close()
        Write-Host "package: left out of the zip and its TOC: $($dropped -join ', ')"
    }
} finally {
    $archive.Dispose()
}

$size = [math]::Round((Get-Item $zip).Length / 1KB)
Write-Host "package: $zip ($size KB), version $version from commit $commit."
