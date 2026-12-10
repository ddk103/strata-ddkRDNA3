# switch-model.ps1 - start one of the two local engines, stopping the other first.
#
#   .\switch-model.ps1 -Model v31      # Qwen3.8-Flash-Next V31 (abliterated) on 8090
#   .\switch-model.ps1 -Model qwen4    # Qwen4-35B-A3B Q4_K_M on 8092
#   .\switch-model.ps1 -Status
#
# Only one of them fits in 24 GB of VRAM, so the other is always stopped.

param(
    [ValidateSet('v31', 'qwen4')]
    [string]$Model = 'v31',
    [switch]$Status
)

$ErrorActionPreference = 'Continue'
$py = 'E:\Strata\data\terminal\current\python\python.exe'
$srv = 'E:\Strata\src\Strata-rdna3-main\serve\server.py'
$rocm = 'E:\Strata\src\.rocm-1010\Lib\site-packages\_rocm_sdk_devel'
$work = 'E:\Strata\src\Strata-rdna3-main'

$targets = @{
    v31   = @{ cfg = 'E:\Strata\fork-8090.json';    port = 8090; name = 'Qwen3.8-Flash-Next V31'; extraPath = 'E:\Strata\fork-1010' }
    qwen4 = @{ cfg = 'E:\Strata\fork-q4-8092.json'; port = 8092; name = 'Qwen4-35B-A3B Q4_K_M';   extraPath = 'E:\Strata\q4lite-rdna3' }
}

function Show-Status {
    foreach ($k in @('v31', 'qwen4')) {
        $t = $targets[$k]
        $state = 'stopped'
        try {
            $h = Invoke-RestMethod "http://127.0.0.1:$($t.port)/health" -TimeoutSec 2
            if ($h.loaded) { $state = 'loaded' }
        } catch { }
        $proc = Get-Process strata -ErrorAction SilentlyContinue
        $gb = if ($proc) { [math]::Round(($proc | Measure-Object WorkingSet64 -Sum).Sum / 1GB, 1) } else { 0 }
        "  {0,-6} {1,-26} port {2}  {3,-8} engine RAM {4} GB" -f $k, $t.name, $t.port, $state, $gb
    }
}

if ($Status) { Show-Status; return }

$t = $targets[$Model]

# 1. stop everything (the engine and the HTTP server that owns it)
Get-Process strata, strata-vision -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Get-CimInstance Win32_Process -Filter "Name='python.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -and $_.CommandLine -match 'server\.py' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

# 2. wait until the RAM the old engine held is actually free, otherwise the next load is starved
for ($i = 0; $i -lt 40; $i++) {
    $freeGb = [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB, 1)
    if ($freeGb -gt 100) { break }
    Start-Sleep -Seconds 5
}

# 3. environment: the HIP runtime, and for Qwen4 the package's own ROCm 10.2 DLLs come first
$env:PATH = "$rocm\bin;$rocm\lib;$($t.extraPath);" + $env:PATH
$env:HIP_VISIBLE_DEVICES = '1'
$env:STRATA_PROMPT_COMPRESS = '0.9'
$env:STRATA_PROMPT_COMPRESS_MIN = '50000'
$env:STRATA_SELECT_FORCE11 = '1'
$env:STRATA_PF_FUSED = '1'
$env:STRATA_QSA_ROWS = '1'
if ($Model -eq 'qwen4') {
    $env:STRATA_HIPBLASLT_TUNING = 'E:\Strata\q4lite-rdna3\tuning\gfx1100-hipblaslt-100401.txt'
} else {
    $env:STRATA_HIPBLASLT_TUNING = 'E:\Strata\fork-1010\tuning\gfx1100-hipblaslt-100401.txt'
}

# 4. start and wait for the model to report loaded
Start-Process -FilePath $py `
    -ArgumentList $srv, '--engine', 'strata', '--config', $t.cfg, '--port', "$($t.port)" `
    -WorkingDirectory $work `
    -RedirectStandardOutput "E:\Models\serve-$($Model).out" `
    -RedirectStandardError "E:\Models\serve-$($Model).err"

$loaded = $false
for ($i = 0; $i -lt 120; $i++) {
    Start-Sleep -Seconds 5
    try {
        $h = Invoke-RestMethod "http://127.0.0.1:$($t.port)/health" -TimeoutSec 3
        if ($h.loaded) { $loaded = $true; break }
    } catch { }
}
"  $($t.name) on port $($t.port): loaded=$loaded"
Show-Status
