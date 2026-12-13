$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$env:WSLENV = 'ORIGINAL'
$env:OC_GPU = '1'
function wsl.exe {
    $global:LASTEXITCODE = 0
    if ($args[1] -eq 'wslpath') { return '/mock/install.sh' }
    if ($args[1] -eq 'bash' -and $args[3] -ne 'nvidia-smi -L') {
        if ($env:WSLENV -notmatch 'OC_GPU') { throw 'OC_GPU missing' }
        $global:called = $true
        $global:LASTEXITCODE = $global:resultCode
    }
}
foreach ($code in 0, 23) {
    $global:called = $false
    $global:resultCode = $code
    $failed = $false
    try { & "$root/install.ps1" }
    catch {
        if ($_.Exception.Message -notmatch 'installation failed') { throw }
        $failed = $true
    }
    if (-not $global:called -or $failed -ne ($code -ne 0) -or $env:WSLENV -ne 'ORIGINAL') { throw 'WSL wrapper regression' }
}
Write-Output 'WSL wrapper tests passed'
