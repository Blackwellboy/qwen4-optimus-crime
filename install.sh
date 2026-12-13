#!/usr/bin/env bash
# Optimus Crime one-step installer: Qwen4-35B-A3B (Swift + Spellbreaker, NVFP4, Qwen 7 Dec MTP) on one RTX 5090.
#
#   curl -fsSL https://raw.githubusercontent.com/Blackwellboy/qwen4-optimus-crime/main/install.sh | bash
#
# What it does, in order (nothing is changed before the checks pass):
#   1. checks Linux x86_64, an NVIDIA Blackwell GPU (compute 12.0, >= 32 GB, e.g. RTX 5090), driver >= 580, free disk
#   2. builds qwengine at the tested commit with a private CUDA 13.4 toolkit (no system CUDA needed, no driver changes)
#   3. downloads the weights from Hugging Face (resumable) and checks every file against SHA256SUMS
#   4. writes a start script and (if systemd --user works) a user service with the tested flags
#   5. starts the server, waits for it, and asks it one question
#
# Settings (environment variables):
#   OC_DIR=~/optimus-crime   where everything goes (qwengine/, model/, start.sh)
#   OC_PORT=8004             port, OC_HOST=127.0.0.1, OC_CTX=524288 (786432 also fits with OC_KV=k8v4)
#   OC_MODEL_ID=optimus-crime  model name the API reports
#   HF_TOKEN=hf_...          needed while the Hugging Face repo is private
#   OC_MODEL_DIR=/path       use weights you already have (still hash-checked) instead of downloading
#   OC_DRY_RUN=1             do everything except start the server
#   OC_NO_SERVICE=1          don't write a systemd user service; just start in the background
set -euo pipefail

HF_REPO="BlackwellBoy/Qwen4-35B-A3B-Optimus-Crime"
HF_REVISION="${OC_HF_REVISION:-main}"
QWENGINE_REPO="https://github.com/satellitedown/qwengine.git"
QWENGINE_COMMIT="8d8d559"
CUDA_VERSION="13.4.92"
CUDA_PACKAGES=(nvidia-cuda-nvcc==13.4.92 nvidia-cuda-crt==13.4.92 nvidia-nvvm==13.4.92 nvidia-cuda-runtime==13.4.92
  nvidia-cuda-cccl==13.3.4.3.1 nvidia-nvtx==13.4.92 nvidia-cublas==13.8.0.4)
BUILD_TOOLS=(cmake==4.4.4 ninja==1.13.2)
MIN_DRIVER=580
MIN_GPU_MIB=31744
MODEL_GB=50

OC_DIR="${OC_DIR:-$HOME/optimus-crime}"
OC_PORT="${OC_PORT:-8004}"
OC_HOST="${OC_HOST:-127.0.0.1}"
OC_CTX="${OC_CTX:-524288}"
OC_KV="${OC_KV:-k8v8}"
OC_MODEL_ID="${OC_MODEL_ID:-optimus-crime}"
OC_THINK_BUDGET="${OC_THINK_BUDGET:-16384}"
QW="$OC_DIR/qwengine"
MODEL_DIR="${OC_MODEL_DIR:-$OC_DIR/model}"
TOOLS="$OC_DIR/.venv"
CUDA_HOME="$QW/.cuda-toolkit/nvidia/cu13"
SERVER="$QW/build-install/apps/qwengine-serve"
SERVICE=optimus-crime

say()  { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
fail() { printf '\n\033[31mError:\033[0m %s\n' "$*" >&2; exit 1; }

# ---- 1. checks (no changes yet) ------------------------------------------------------------------
say "Checking this machine"
[[ "$(uname -s)" == Linux && "$(uname -m)" == x86_64 ]] || fail "Needs Linux x86_64 (on Windows, use install.ps1, which runs this inside WSL)."
for c in git curl python3; do command -v "$c" >/dev/null || fail "Missing $c (Ubuntu: sudo apt install git curl python3 python3-venv build-essential)."; done
python3 -c 'import venv, ensurepip' 2>/dev/null || fail "Python venv is missing (Ubuntu: sudo apt install python3-venv)."
command -v c++ >/dev/null || fail "Missing a C++ compiler (Ubuntu: sudo apt install build-essential)."
command -v nvidia-smi >/dev/null || fail "nvidia-smi not found. Install the NVIDIA driver (580 or newer) first; this script never touches drivers."
gpus="$(nvidia-smi --query-gpu=index,name,compute_cap,memory.total,driver_version --format=csv,noheader,nounits)" \
  || fail "nvidia-smi failed; fix the driver first."
printf '%s\n' "$gpus"
driver="$(head -n1 <<<"$gpus" | awk -F', ' '{print $5}')"
(( ${driver%%.*} >= MIN_DRIVER )) || fail "Driver $driver is too old; CUDA 13 needs $MIN_DRIVER or newer."
awk -F', ' -v m="$MIN_GPU_MIB" '$3=="12.0" && $4+0>=m {f=1} END{exit !f}' <<<"$gpus" \
  || fail "No RTX 5090-class GPU found (compute capability 12.0 with >= 32 GB). qwengine's kernels need sm_120a."
mkdir -p "$OC_DIR"
free_gb=$(( $(df -Pk -- "$OC_DIR" | awk 'NR==2{print $4}') / 1048576 ))
need_gb=$(( MODEL_GB + 6 )); [[ -n "${OC_MODEL_DIR:-}" ]] && need_gb=6
(( free_gb >= need_gb )) || fail "$OC_DIR has $free_gb GB free; this needs about $need_gb GB."
echo "Driver $driver, $free_gb GB free in $OC_DIR."

# ---- 2. qwengine at the tested commit -------------------------------------------------------------
say "Build tools and huggingface_hub (in $TOOLS)"
[[ -x "$TOOLS/bin/python" ]] || python3 -m venv "$TOOLS"
"$TOOLS/bin/python" -m pip install -q --upgrade pip
"$TOOLS/bin/python" -m pip install -q 'huggingface_hub[hf_xet]>=1.0' "${BUILD_TOOLS[@]}"

if [[ -x "$SERVER" && "$(git -C "$QW" rev-parse --short=7 HEAD 2>/dev/null)" == "$QWENGINE_COMMIT" ]]; then
  say "qwengine $QWENGINE_COMMIT is already built"
else
  say "qwengine $QWENGINE_COMMIT (Apache-2.0, github.com/satellitedown/qwengine)"
  [[ -d "$QW/.git" ]] || git clone --quiet "$QWENGINE_REPO" "$QW"
  git -C "$QW" fetch --quiet origin
  git -C "$QW" -c advice.detachedHead=false checkout --quiet "$QWENGINE_COMMIT"

  say "Private CUDA $CUDA_VERSION toolkit (about 2 GB, inside $QW/.cuda-toolkit)"
  "$TOOLS/bin/python" -m pip install -q --target "$QW/.cuda-toolkit" --no-deps --upgrade "${CUDA_PACKAGES[@]}"
  for pair in "lib lib64" "libcudart.so.13 lib/libcudart.so" "libcublas.so.13 lib/libcublas.so" "libcublasLt.so.13 lib/libcublasLt.so"; do
    set -- $pair; [[ -e "$CUDA_HOME/$2" ]] || ln -s "$1" "$CUDA_HOME/$2"
  done
  [[ "$("$CUDA_HOME/bin/nvcc" --version)" == *"V$CUDA_VERSION"* ]] || fail "The private nvcc is not CUDA $CUDA_VERSION."

  # A host compiler CUDA 13.4 accepts (GCC up to 16) that can do C++20.
  probe="$(mktemp -d)"; NVCC_HOST=""
  printf '#include <concepts>\n#include <span>\n__global__ void k() {}\nint main() { k<<<1, 1>>>(); return 0; }\n' > "$probe/p.cu"
  for cand in ${CUDAHOSTCXX:-} c++ g++ g++-16 g++-15 g++-14 g++-13 g++-12; do
    p="$(command -v "$cand" 2>/dev/null)" || continue
    if "$CUDA_HOME/bin/nvcc" -ccbin "$p" -std=c++20 -gencode=arch=compute_120a,code=sm_120a -c "$probe/p.cu" -o "$probe/p.o" >/dev/null 2>&1; then
      NVCC_HOST="$p"; break
    fi
  done
  rm -rf -- "$probe"
  [[ -n "$NVCC_HOST" ]] || fail "No C++20 host compiler that CUDA 13.4 accepts (GCC 12-16). Install one, e.g. sudo apt install g++-14."

  jobs=$(( $(awk '/^MemAvailable:/{print $2}' /proc/meminfo) / 2097152 )); (( jobs > $(nproc) )) && jobs=$(nproc); (( jobs < 1 )) && jobs=1
  say "Building qwengine ($jobs jobs, a few minutes)"
  (cd "$QW" && "$TOOLS/bin/cmake" --preset install --log-level=WARNING -DCMAKE_MAKE_PROGRAM="$TOOLS/bin/ninja" \
     -DCMAKE_C_COMPILER="$(command -v cc)" -DCMAKE_CXX_COMPILER="$NVCC_HOST" -DCMAKE_CUDA_HOST_COMPILER="$NVCC_HOST" >/dev/null)
  (cd "$QW" && "$TOOLS/bin/cmake" --build --preset install --parallel "$jobs")
  "$SERVER" --help >/dev/null || fail "The built server does not run: $SERVER"
fi

# ---- 3. weights ----------------------------------------------------------------------------------
if [[ -z "${OC_MODEL_DIR:-}" ]]; then
  say "Downloading $HF_REPO into $MODEL_DIR (about $MODEL_GB GB; rerun to resume)"
  HF_HUB_ENABLE_HF_TRANSFER=0 "$TOOLS/bin/python" - "$HF_REPO" "$HF_REVISION" "$MODEL_DIR" <<'PY'
import sys
from huggingface_hub import snapshot_download
from huggingface_hub.errors import GatedRepoError, RepositoryNotFoundError
repo, rev, out = sys.argv[1:4]
try:
    snapshot_download(repo, revision=rev, local_dir=out, max_workers=8)
except (RepositoryNotFoundError, GatedRepoError):
    sys.exit(f"Cannot open {repo}. While it is private, set HF_TOKEN to a token that can read it.")
PY
fi
say "Checking every file against SHA256SUMS"
[[ -f "$MODEL_DIR/SHA256SUMS" ]] || fail "$MODEL_DIR/SHA256SUMS is missing."
(cd "$MODEL_DIR" && sha256sum --quiet -c SHA256SUMS) || fail "Hash check failed. Delete the bad file(s) above and rerun to fetch them again."
echo "All $(wc -l < "$MODEL_DIR/SHA256SUMS") files match."

# ---- 4. start script and service ----------------------------------------------------------------
say "Writing $OC_DIR/start.sh"
cat > "$OC_DIR/start.sh" <<EOF
#!/usr/bin/env bash
# Optimus Crime: the flags it was measured with (qwengine $QWENGINE_COMMIT; spec auto picks the MTP head; $OC_KV KV cache).
set -u
M="$MODEL_DIR"
# The n-gram table is read from disk every token; keep it in the page cache (cold = half speed).
( F=\$(python3 -c "import json,sys;m=json.load(open(sys.argv[1]+'/model.safetensors.index.json'))['weight_map'];print(' '.join(sorted({sys.argv[1]+'/'+v for k,v in m.items() if 'ngram_embedding' in k})))" "\$M")
  while true; do cat \$F > /dev/null; sleep 300; done ) &
WARM=\$!; trap 'kill \$WARM 2>/dev/null' EXIT
"$SERVER" --model-dir "\$M" --host $OC_HOST --port $OC_PORT --model-id $OC_MODEL_ID \\
  --ctx $OC_CTX --kv $OC_KV --spec auto --default-thinking-budget $OC_THINK_BUDGET "\$@"
EOF
chmod +x "$OC_DIR/start.sh"

if [[ "${OC_DRY_RUN:-0}" == 1 ]]; then
  say "Dry run: installed and checked, not started. Start it with: $OC_DIR/start.sh"
  exit 0
fi

free_vram=$(nvidia-smi --query-gpu=memory.free --format=csv,noheader,nounits | head -n1)
(( free_vram >= 30000 )) || fail "Only $free_vram MiB of GPU memory is free; something else is using the card. Stop it, then run $OC_DIR/start.sh."

use_service=0
if [[ "${OC_NO_SERVICE:-0}" != 1 ]] && systemctl --user show-environment >/dev/null 2>&1; then use_service=1; fi
if (( use_service )); then
  say "Starting the $SERVICE user service"
  mkdir -p "$HOME/.config/systemd/user"
  cat > "$HOME/.config/systemd/user/$SERVICE.service" <<EOF
[Unit]
Description=Optimus Crime (Qwen4-35B-A3B Swift + Spellbreaker) on qwengine, port $OC_PORT

[Service]
ExecStart=$OC_DIR/start.sh
Restart=on-failure
RestartSec=15
StandardOutput=append:$OC_DIR/server.log
StandardError=append:$OC_DIR/server.log

[Install]
WantedBy=default.target
EOF
  systemctl --user daemon-reload
  systemctl --user enable --now "$SERVICE"
else
  say "Starting in the background (log: $OC_DIR/server.log)"
  nohup "$OC_DIR/start.sh" >> "$OC_DIR/server.log" 2>&1 < /dev/null &
fi

# ---- 5. smoke test -------------------------------------------------------------------------------
say "Waiting for the server (loading 48 GB takes about a minute)"
for _ in $(seq 1 120); do curl -fs "http://$OC_HOST:$OC_PORT/health" >/dev/null 2>&1 && break; sleep 3; done
curl -fs "http://$OC_HOST:$OC_PORT/health" >/dev/null || fail "Not up after 6 minutes; see $OC_DIR/server.log."
reply="$(curl -fs "http://$OC_HOST:$OC_PORT/v1/chat/completions" -H 'Content-Type: application/json' \
  -d "{\"model\":\"$OC_MODEL_ID\",\"messages\":[{\"role\":\"user\",\"content\":\"Say ready.\"}],\"max_tokens\":20,\"chat_template_kwargs\":{\"enable_thinking\":false}}")"
python3 -c 'import json,sys; print("Model says:", json.loads(sys.argv[1])["choices"][0]["message"]["content"].strip())' "$reply"
say "Done. OpenAI-compatible API at http://$OC_HOST:$OC_PORT/v1 (model \"$OC_MODEL_ID\")"
(( use_service )) && echo "Stop: systemctl --user stop $SERVICE   Logs: $OC_DIR/server.log"
exit 0
