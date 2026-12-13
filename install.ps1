# Optimus Crime installer for Windows: runs install.sh inside WSL2 (Ubuntu).
#   irm https://raw.githubusercontent.com/Blackwellboy/qwen4-optimus-crime/main/install.ps1 | iex
# Needs WSL2 with a Linux distro and an NVIDIA driver 580+ on Windows (WSL uses the Windows driver).
# Settings pass through: set $env:HF_TOKEN, $env:OC_PORT, $env:OC_CTX ... before running.
$ErrorActionPreference = 'Stop'
if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) {
    Write-Host 'WSL is not installed. In an admin PowerShell run: wsl --install -d Ubuntu  then reboot and run this again.'
    return
}
& wsl.exe -e true 2>$null
if ($LASTEXITCODE -ne 0) {
    Write-Host 'WSL has no working Linux distro yet. Run: wsl --install -d Ubuntu  then open Ubuntu once and run this again.'
    return
}
& wsl.exe -e bash -lc 'nvidia-smi -L'
if ($LASTEXITCODE -ne 0) { Write-Host 'WSL cannot see the GPU. Update the NVIDIA driver on Windows (580 or newer).'; return }
$names = 'HF_TOKEN','OC_DIR','OC_PORT','OC_HOST','OC_CTX','OC_KV','OC_MODEL_ID','OC_MODEL_DIR','OC_DRY_RUN','OC_NO_SERVICE','OC_THINK_BUDGET'
$pass = ($names | Where-Object { Test-Path "env:$_" }) -join ':'
if ($pass) { $env:WSLENV = (@($env:WSLENV, $pass) | Where-Object { $_ }) -join ':' }
$url = 'https://raw.githubusercontent.com/Blackwellboy/qwen4-optimus-crime/main/install.sh'
& wsl.exe -e bash -lc "curl -fsSL $url | bash"
