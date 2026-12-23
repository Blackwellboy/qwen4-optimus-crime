# Prefer a checked-out copy for private repositories. Use bash in WSL2.
& {
    $ErrorActionPreference = 'Stop'
    if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) {
        throw 'Install WSL2 first with wsl --install -d Ubuntu.'
    }
    & wsl.exe -e true
    if ($LASTEXITCODE -ne 0) { throw 'Open a working WSL distro before installing.' }
    & wsl.exe -e bash -lc 'nvidia-smi -L'
    if ($LASTEXITCODE -ne 0) { throw 'WSL cannot see the GPU. Check the Windows driver.' }
    $names = 'HF_TOKEN','OC_HF_REVISION','OC_GPU','OC_DIR','OC_PORT','OC_HOST','OC_CTX','OC_KV','OC_MODEL_ID','OC_MODEL_DIR','OC_PROFILE','OC_USERS','OC_DRAFT_DIR','OC_DRY_RUN','OC_NO_SERVICE','OC_THINK_BUDGET'
    $original = $env:WSLENV
    try {
        $pass = ($names | Where-Object { Test-Path "env:$_" }) -join ':'
        $env:WSLENV = (@($original, $pass) | Where-Object { $_ }) -join ':'
        if ($PSScriptRoot) {
            $file = Join-Path $PSScriptRoot 'install.sh'
            if (-not (Test-Path -LiteralPath $file)) { throw 'Missing sibling install.sh' }
            $linux = & wsl.exe -e wslpath -a -u $file
            if ($LASTEXITCODE -ne 0 -or -not $linux) { throw 'Cannot translate installer path.' }
            & wsl.exe -e bash $linux
        } else {
            $url = 'https://raw.githubusercontent.com/Blackwellboy/qwen4-optimus-crime/main/install.sh'
            & wsl.exe -e bash -lc "set -e; f=`$(mktemp); trap 'rm -f -- `$f' EXIT; curl -fsSL $url -o `$f; bash `$f"
        }
        if ($LASTEXITCODE -ne 0) { throw "Optimus Crime installation failed (exit $LASTEXITCODE)." }
    } finally {
        $env:WSLENV = $original
    }
}
