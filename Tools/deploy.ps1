<#
    deploy.ps1 - Deploy Glass Gear to the WoW: Forever AddOns folder.

    Usage:
        pwsh Tools/deploy.ps1
        pwsh Tools/deploy.ps1 -SiblingLibs  # ...with ..\LibGlass as it is
        pwsh Tools/deploy.ps1 -AddOnsPath "D:\Games\WoW\_forever_\Interface\AddOns"
        pwsh Tools/deploy.ps1 -Probe        # ...and GlassGearProbe (needs ../ForeverProbe)
        pwsh Tools/deploy.ps1 -ProbeOnly    # just GlassGearProbe (Glass Gear's deployed copy untouched)

    TOC-driven (Shatter's Tools/deploy.ps1 pattern): the deployed folder gets
    GlassGear.toc, LICENSE and exactly the files the TOC loads, each at its own
    relative path. A file the TOC names that is missing, or differs in case from
    the TOC line, fails the deploy before anything is copied.

    The embedded LibGlass-1.0 is deployed at its .pkgmeta pin, what the release
    ships, through that library's own Tools\deploy.ps1, first. The shared
    Use-LibAt.ps1 makes a clean cached copy at the pin and prints its commit.
    An $env:LIBGLASS already set wins (Use-LibAt.ps1 -Lib LibGlass -PR <n>
    -Deploy). If the pin can't be resolved, nothing is deployed. -SiblingLibs
    skips the pin, to try local library work: $env:LIBGLASS, else ..\LibGlass,
    on whatever branch it is. A checkout off the pin is a warning, not a failure.

    The probe goes through ForeverProbe's own deploy.ps1 -Module
    ($env:FOREVERPROBE, else ..\ForeverProbe), which deploys the host first,
    refuses a broken module, lints its globals and stamps its copied TOC.
#>

param(
    [string]$AddOnsPath = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns",
    # ...and GlassGearProbe (Tools\GlassGearProbe), a ForeverProbe module.
    [switch]$Probe,
    # Just GlassGearProbe.
    [switch]$ProbeOnly,
    # LibGlass from $env:LIBGLASS, else ..\LibGlass, not at its .pkgmeta pin.
    [switch]$SiblingLibs
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot

if ($AddOnsPath -match '_anniversary_') {
    throw "Refusing to deploy the Forever build into the TBC Anniversary client ($AddOnsPath)."
}
if (-not (Test-Path -LiteralPath $AddOnsPath)) {
    throw "AddOns path not found: $AddOnsPath"
}

$ForeverProbe = if ($env:FOREVERPROBE) { $env:FOREVERPROBE } else { Join-Path (Split-Path -Parent $RepoRoot) "ForeverProbe" }

# GlassGearProbe is a ForeverProbe module: the host's own deploy checks both,
# and a refusal copies nothing (ForeverProbe docs/GUIDE.md, section 6).
function Deploy-Probe {
    $hostDeploy = Join-Path $ForeverProbe "Tools\deploy.ps1"
    if (-not (Test-Path -LiteralPath $hostDeploy)) {
        throw "ForeverProbe checkout not found at $ForeverProbe (or set `$env:FOREVERPROBE)"
    }
    # A checkout from before ForeverProbe#47 has no -Module: PowerShell would put
    # the argument in $args, deploy only the host and exit 0.
    if (-not (Get-Command -Name $hostDeploy).Parameters.ContainsKey("Module")) {
        throw "ForeverProbe at $ForeverProbe has no deploy.ps1 -Module (ForeverProbe#47): update that checkout"
    }
    & pwsh -NoProfile -File $hostDeploy -AddOnsPath $AddOnsPath -Module (Join-Path $RepoRoot "Tools\GlassGearProbe")
    if ($LASTEXITCODE -ne 0) { throw "probe deploy refused; GlassGearProbe was not touched" }
    Write-Host "  in game: /reload, then /fp steps gg stats" -ForegroundColor Yellow
}

if ($ProbeOnly) {
    Deploy-Probe
    exit 0
}

$tocPath = Join-Path $RepoRoot "GlassGear.toc"
$tocLines = Get-Content -LiteralPath $tocPath
if (-not ($tocLines | Where-Object { $_ -match '^##\s*Interface:\s*16001\s*$' })) {
    throw "GlassGear.toc is not a Forever TOC (## Interface: 16001 missing)."
}

$files = @()
foreach ($line in $tocLines) {
    $entry = $line.Trim()
    if ($entry -eq "" -or $entry.StartsWith("#") -or $entry.StartsWith("Libs\")) { continue }
    $files += $entry
}

# Validate everything first: a half-copied addon is worse than none.
$missing = @()
foreach ($rel in $files) {
    $src = Join-Path $RepoRoot $rel
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) { $missing += $rel; continue }
    $dir = $RepoRoot
    foreach ($segment in ($rel -split '\\')) {
        $actual = (Get-ChildItem -LiteralPath $dir -Force | Where-Object { $_.Name -ieq $segment } | Select-Object -First 1).Name
        if ($actual -cne $segment) { $missing += "$rel (case: on disk '$actual')"; break }
        $dir = Join-Path $dir $actual
    }
}
if ($missing.Count -gt 0) {
    throw "GlassGear.toc names files that are missing or differ in case:`n  " + ($missing -join "`n  ")
}

# The library at its .pkgmeta pin. Use-LibAt.ps1 -PassThru returns the path (a
# variable already set is kept and returned as it is) and sets nothing here. No
# path back stops the deploy: never a silent sibling.
if ($SiblingLibs) {
    $LibGlass = if ($env:LIBGLASS) { $env:LIBGLASS } else { Join-Path (Split-Path -Parent $RepoRoot) "LibGlass" }
} else {
    $useLibAt = "C:\Projects\WoW\References\Tools\Use-LibAt.ps1"
    Write-Host "LibGlass at its .pkgmeta pin (-SiblingLibs for the sibling checkout):" -ForegroundColor Cyan
    $libs = $null
    try {
        $global:LASTEXITCODE = 0
        $libs = & $useLibAt -Repo $RepoRoot -Pin -KeepSet -PassThru |
            Where-Object { $_ -is [Collections.IDictionary] } | Select-Object -Last 1
        if ($LASTEXITCODE -ne 0) { $libs = $null }
    } catch {
        Write-Host $_.Exception.Message -ForegroundColor Red
    }
    if (-not ($libs -and $libs["LIBGLASS"])) {
        throw "LibGlass's pin could not be resolved by $useLibAt; nothing was deployed (-SiblingLibs deploys the sibling checkout)."
    }
    $LibGlass = $libs["LIBGLASS"]
}
if (-not (Test-Path -LiteralPath (Join-Path $LibGlass "Tools\deploy.ps1"))) {
    throw "LibGlass checkout not found at $LibGlass (clone github.com/Spotnick2/LibGlass there, or set `$env:LIBGLASS)."
}
. (Join-Path $PSScriptRoot "LibGlassPin.ps1")
Write-LibGlassPinStatus $RepoRoot $LibGlass "this deploy tests a library the release won't ship"
& pwsh -NoProfile -File (Join-Path $LibGlass "Tools\deploy.ps1") -Addon GlassGear -AddOnsPath $AddOnsPath
if ($LASTEXITCODE -ne 0) { throw "LibGlass deploy refused; Glass Gear was not touched." }

$dest = Join-Path $AddOnsPath "GlassGear"
Write-Host "Deploying Glass Gear (Forever) -> $dest" -ForegroundColor Cyan
foreach ($rel in @("GlassGear.toc", "LICENSE") + $files) {
    $src = Join-Path $RepoRoot $rel
    $target = Join-Path $dest $rel
    $targetDir = Split-Path -Parent $target
    if (-not (Test-Path -LiteralPath $targetDir)) { New-Item -ItemType Directory -Path $targetDir -Force | Out-Null }
    Copy-Item -LiteralPath $src -Destination $target -Force
}
Write-Host "  copied $($files.Count + 2) files" -ForegroundColor DarkGray

$expected = @{}
foreach ($rel in @("GlassGear.toc", "LICENSE") + $files) { $expected[$rel.ToLowerInvariant()] = $true }
foreach ($item in Get-ChildItem -LiteralPath $dest -Recurse -File | Where-Object { $_.FullName -notlike (Join-Path $dest "Libs\*") }) {
    $rel = $item.FullName.Substring($dest.Length + 1)
    if (-not $expected.ContainsKey($rel.ToLowerInvariant())) {
        Write-Host "  note: $rel is in the deployed folder but not in the TOC" -ForegroundColor DarkYellow
    }
}

# Substitute @project-version@ in the DEPLOYED copy only.
$rev = $null
if (Get-Command git -ErrorAction SilentlyContinue) {
    try { $rev = (git -C $RepoRoot rev-parse --short HEAD 2>$null) } catch { $rev = $null }
}
$label = if ($rev) { "dev-$rev" } else { "dev" }
$deployedToc = Join-Path $dest "GlassGear.toc"
(Get-Content -LiteralPath $deployedToc -Raw).Replace('@project-version@', $label) |
    Set-Content -LiteralPath $deployedToc -NoNewline
Write-Host "  version -> $label (deployed copy only)" -ForegroundColor DarkGray

if ($Probe) { Deploy-Probe }

Write-Host "Done." -ForegroundColor Green
Write-Host ""
Write-Host "In-game:" -ForegroundColor Yellow
Write-Host "  /console scriptErrors 1   (errors are OFF by default on this client)"
Write-Host "  /reload"
Write-Host "  /gg"
