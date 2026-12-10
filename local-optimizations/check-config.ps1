# check-config.ps1 - say exactly what a run config is missing before the engine starts.
#
#   .\check-config.ps1 -Config ..\gfx1100\configs\fork-8090.example.json
#   .\check-config.ps1 -Config my-production.json -Quiet
#
# Exit code 0 = every path resolves, 1 = something is missing or still a placeholder.
# The engine only ever names the first file it cannot open; this names all of them.

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Config,

    # print only the problems
    [switch]$Quiet,

    # treat a missing log/reserve directory as a warning rather than an error
    [switch]$LenientLog
)

$ErrorActionPreference = 'Stop'

function Write-Item {
    param([string]$State, [string]$Role, [string]$Value)
    $colour = switch ($State) {
        'OK'     { 'Green' }
        'PLACE'  { 'Yellow' }
        'WARN'   { 'Yellow' }
        default  { 'Red' }
    }
    Write-Host ("  [{0,-6}] {1,-16} {2}" -f $State, $Role, $Value) -ForegroundColor $colour
}

function Test-PathValue {
    param([string]$Role, [string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) { return }

    # not a path at all: flags, numbers, enum words
    if ($Value -notmatch '[:\\/]' -and $Value -notmatch '^<') { return }

    if ($Value -match '<[A-Z_]+>') {
        $script:problems++
        Write-Item 'PLACE' $Role $Value
        return
    }

    # arguments that are paths: validate each one
    if (-not (Test-Path -LiteralPath $Value)) {
        $script:problems++
        Write-Item 'MISS' $Role $Value
        return
    }
    $script:ok++
    if (-not $Quiet) { Write-Item 'OK' $Role $Value }
}

# ---------------------------------------------------------------------------------------------

if (-not (Test-Path -LiteralPath $Config)) {
    Write-Host "config not found: $Config" -ForegroundColor Red
    exit 1
}

$raw = Get-Content -LiteralPath $Config -Raw -Encoding UTF8
$raw = $raw.TrimStart([char]0xFEFF)
try {
    $json = $raw | ConvertFrom-Json
} catch {
    Write-Host "not valid JSON: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

$script:ok = 0
$script:problems = 0

Write-Host ""
Write-Host "checking $Config" -ForegroundColor Cyan
Write-Host ""

# 1) the engine itself
if ($json.exe) { Test-PathValue 'engine' $json.exe }

# 2) every argument that is a path, named by the flag before it
$flag = ''
for ($i = 0; $i -lt $json.args.Count; $i++) {
    $a = [string]$json.args[$i]
    if ($a.StartsWith('--')) { $flag = $a; continue }
    if ($a -eq '') { continue }
    Test-PathValue $flag.TrimStart('-') $a
}

# 3) explicit top-level fields a launcher also needs
foreach ($k in @('log', 'tokenizer')) {
    if ($json.$k) {
        $dir = Split-Path -Parent ([string]$json.$k)
        if ($dir) { Test-PathValue $k $dir }
    }
}
if ($json.lib_dirs) { foreach ($d in $json.lib_dirs) { Test-PathValue 'lib_dirs' ([string]$d) } }

# 4) environment values that are paths (ROCBLAS_TENSILE_LIBPATH, tuning tables, ...)
if ($json.env) {
    foreach ($p in $json.env.PSObject.Properties) {
        $v = [string]$p.Value
        if ($v -match '[:\\/]' -and $v -notmatch '^[0-9.]+$') { Test-PathValue $p.Name $v }
    }
}

# ---------------------------------------------------------------------------------------------

Write-Host ""
if ($script:problems -eq 0) {
    Write-Host "all $($script:ok) paths resolve - this config can start" -ForegroundColor Green
    exit 0
}

Write-Host ("{0} of {1} paths need attention" -f $script:problems, ($script:problems + $script:ok)) -ForegroundColor Yellow
Write-Host ""
Write-Host "PLACE = still a <PLACEHOLDER> from the example file - replace it with your own path"
Write-Host "MISS  = the path does not exist on this machine - the engine will stop on it"
Write-Host ""
Write-Host "See QUICKSTART.md for what each placeholder means."
exit 1
