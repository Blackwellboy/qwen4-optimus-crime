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
#   OC_MODEL_DIR=/path       use weights you already have (still hash-checked) instead of downloading
#   OC_PROFILE=standard      standard: the default. coding: faster code and file edits, long prompts start sooner, several users, images;
#                            slightly slower prose and thinking. See "The coding profile" in the README.
#   OC_USERS=4               coding only: requests answered at the same time, 1 to 4
#   OC_DRAFT_DIR=/path       coding only: use a drafter you already have (still hash-checked)
#   OC_DRY_RUN=1             do everything except start the server
#   OC_NO_SERVICE=1          don't write a systemd user service; just start in the background
set -euo pipefail

HF_REPO="BlackwellBoy/Qwen4-35B-A3B-Optimus-Crime"
HF_REVISION="${OC_HF_REVISION:-42ff13d20aff2ae1c0686f725fdc63edbe1c7ad2}"
MANIFEST_SHA=8f001637e742ccd6643af192587ce64819c5442d36198d7652af4bcd4d1143d2
QWENGINE_REPO="https://github.com/satellitedown/qwengine.git"
QWENGINE_COMMIT="c1a62a3a3608133bd67b91aabde4379273b08288"
CODING_COMMIT="9ebc60fed2468f26c6f17504699d852be572229b"  # v2.3
DRAFT_REPO="BlackwellBoy/Qwen4-35B-A3B-Mix-DFlash2"
DRAFT_REVISION=0ca5ccef413f7f54aa7fd8826435f47b4990c2d1
DRAFT_SUMS="62812584d0cb5a1824a8141d7996cd546a97df952fe785a8e6e0c07e96a0801f  config.json
862df26e2887e8735b2265e4b9089f605e25e79730ec739a43aef92262df29d8  model.safetensors"
RAW_URL="https://raw.githubusercontent.com/Blackwellboy/qwen4-optimus-crime/main"
CODING_PATCH=qwengine-9ebc60f-coding.patch  # our changes to that version, in patches/
CODING_PATCH_SHA=f9e0013ba7141978a0532023c7b767ba6bca3369739cadc614400b92d15bc763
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
OC_PROFILE="${OC_PROFILE:-standard}"
QW="$OC_DIR/qwengine"
MODEL_DIR="${OC_MODEL_DIR:-$OC_DIR/model}"
TOOLS="$OC_DIR/.venv"
EXTRA_GB=0; MIN_FREE_MIB=30000; BUILD_TARGET=(); ENGINE_FLAGS="--spec auto"; ENGINE_ENV=""; DRAFT_NOTE="spec auto picks the MTP head"
if [[ "$OC_PROFILE" == coding ]]; then
  OC_USERS="${OC_USERS:-4}"
  DRAFT_DIR="${OC_DRAFT_DIR:-$OC_DIR/drafter}"
  QWENGINE_COMMIT="$CODING_COMMIT"
  QW="$OC_DIR/qwengine-coding-${CODING_PATCH_SHA:0:8}"  # its own folder, so going back to the standard profile needs no rebuild
  EXTRA_GB=4; MIN_FREE_MIB=31000
  BUILD_TARGET=(--target qwengine-serve)  # a developer tool in this version does not compile next to an older system CUDA
  ENGINE_FLAGS="--spec auto --dflash-dir $DRAFT_DIR --slots $OC_USERS --max-active $OC_USERS --max-batch $OC_USERS --snapshots 16"
  ENGINE_ENV='# Read prompts at the same precision as short steps; this version would otherwise round more from 256 tokens up.
export QWENGINE_FP8_A8_MIN_T=1000000000
# Offer fewer guesses than this version does by default; that was about 4% faster on average.
export QWENGINE_SPEC_CONF=0.5/1
# Keep several long chats ready, and copy long unchanged stretches of a file in one step.
export QWENGINE_SNAPSHOT_SPREAD=4 QWENGINE_SLOT_KEEP_TOKENS=32768 QWENGINE_KV_SPILL_MB=8192 QWENGINE_BRANCH_CACHE_MB=0
export QWENGINE_WIDE_COPY=128
'
  DRAFT_NOTE="coding profile, DFlash2 drafter, up to $OC_USERS requests at once"
fi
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
[[ -z "${CUDA_VISIBLE_DEVICES:-}" || -n "${OC_GPU:-}" ]] || fail "CUDA_VISIBLE_DEVICES already set. Specify the permitted physical OC_GPU explicitly."
GPU=""
while IFS=, read -r idx name cap memory driver; do
  idx=${idx// /}; cap=${cap// /}; memory=${memory// /}; driver=${driver// /}
  [[ -z "${OC_GPU:-}" || "$idx" == "$OC_GPU" ]] || continue
  [[ "$cap" == 12.0 && "$memory" =~ ^[0-9]+$ ]] || continue
  (( memory >= MIN_GPU_MIB && ${driver%%.*} >= MIN_DRIVER )) || continue
  GPU="$idx"; break
done <<< "$gpus"
[[ -n "$GPU" ]] || fail "No eligible GPU (sm_120, 32 GB, driver 580+). Check OC_GPU."
GPU_UUID=$(nvidia-smi -i "$GPU" --query-gpu=uuid --format=csv,noheader)
[[ "$GPU_UUID" =~ ^GPU-[a-fA-F0-9-]+$ ]] || fail "Cannot identify GPU $GPU."
echo "Selected GPU $GPU ($GPU_UUID)"
[[ "$OC_PORT" =~ ^[1-9][0-9]{0,4}$ ]] && (( OC_PORT <= 65535 )) || fail "Invalid OC_PORT"
[[ "$OC_HOST" =~ ^[a-zA-Z0-9.-]+$ && "$OC_MODEL_ID" =~ ^[a-zA-Z0-9_./-]+$ ]] || fail "Invalid host or model ID."
[[ "$OC_CTX" =~ ^[1-9][0-9]*$ && "$OC_THINK_BUDGET" =~ ^[0-9]+$ && "$OC_KV" =~ ^[a-zA-Z0-9_]+$ ]] || fail "Invalid context, budget or KV format."
[[ "$OC_DIR" =~ ^/[a-zA-Z0-9_./-]+$ && "$MODEL_DIR" =~ ^/[a-zA-Z0-9_./-]+$ ]] || fail "Use absolute Linux paths without spaces or special characters."
[[ "$OC_PROFILE" =~ ^(standard|coding)$ ]] || fail "OC_PROFILE must be standard or coding."
if [[ "$OC_PROFILE" == coding ]]; then
  [[ "$OC_USERS" =~ ^[1-4]$ ]] || fail "OC_USERS must be 1 to 4."
  [[ "$DRAFT_DIR" =~ ^/[a-zA-Z0-9_./-]+$ ]] || fail "Use an absolute Linux path without spaces for OC_DRAFT_DIR."
elif [[ -n "${OC_USERS:-}${OC_DRAFT_DIR:-}" ]]; then
  fail "OC_USERS and OC_DRAFT_DIR need OC_PROFILE=coding."
fi
if systemctl --user is-active --quiet "$SERVICE.service" 2>/dev/null; then fail "Service already active. Leave it running or stop it before installing."; fi
if [[ "${OC_DRY_RUN:-0}" != 1 ]]; then
  python3 - "$OC_HOST" "$OC_PORT" <<'PYPORT'
import socket, sys
with socket.socket() as sock:
    sock.bind((sys.argv[1], int(sys.argv[2])))
PYPORT
fi
mkdir -p "$OC_DIR"
free_gb=$(( $(df -Pk -- "$OC_DIR" | awk 'NR==2{print $4}') / 1048576 ))
need_gb=$(( MODEL_GB + 6 )); [[ -n "${OC_MODEL_DIR:-}" || -f "$MODEL_DIR/.oc-revision" ]] && need_gb=6  # weights already here
need_gb=$(( need_gb + EXTRA_GB ))
(( free_gb >= need_gb )) || fail "$OC_DIR has $free_gb GB free; this needs about $need_gb GB."
echo "Driver $driver, $free_gb GB free in $OC_DIR."

# ---- 2. qwengine at the tested commit -------------------------------------------------------------
say "Build tools and huggingface_hub (in $TOOLS)"
[[ -x "$TOOLS/bin/python" ]] || python3 -m venv "$TOOLS"
"$TOOLS/bin/python" -m pip install -q --upgrade pip
"$TOOLS/bin/python" -m pip install -q 'huggingface_hub[hf_xet]>=1.0' "${BUILD_TOOLS[@]}"

if [[ -x "$SERVER" && "$(git -C "$QW" rev-parse HEAD 2>/dev/null)" == "$QWENGINE_COMMIT" ]]; then
  say "qwengine $QWENGINE_COMMIT is already built"
else
  say "qwengine $QWENGINE_COMMIT (Apache-2.0, github.com/satellitedown/qwengine)"
  [[ -d "$QW/.git" ]] || git clone --quiet "$QWENGINE_REPO" "$QW"
  git -C "$QW" fetch --quiet origin
  git -C "$QW" -c advice.detachedHead=false checkout --quiet "$QWENGINE_COMMIT"
  if [[ "$OC_PROFILE" == coding ]]; then
    say "Our engine changes ($CODING_PATCH)"
    curl -fsSL "$RAW_URL/patches/$CODING_PATCH" -o "$OC_DIR/$CODING_PATCH"
    sha256sum --quiet -c <<< "$CODING_PATCH_SHA  $OC_DIR/$CODING_PATCH" || fail "Wrong patch file. Fetch the newest install.sh and rerun."
    git -C "$QW" reset --quiet --hard "$QWENGINE_COMMIT"; git -C "$QW" clean -fdq src tests  # after an interrupted build
    git -C "$QW" apply "$OC_DIR/$CODING_PATCH"
  fi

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
  (cd "$QW" && "$TOOLS/bin/cmake" --build --preset install "${BUILD_TARGET[@]}" --parallel "$jobs")
  "$SERVER" --help >/dev/null || fail "The built server does not run: $SERVER"
fi

# ---- 3. weights ----------------------------------------------------------------------------------
if [[ -z "${OC_MODEL_DIR:-}" ]]; then
  say "Downloading $HF_REPO into $MODEL_DIR (about $MODEL_GB GB; rerun to resume)"
  HF_HUB_ENABLE_HF_TRANSFER=0 "$TOOLS/bin/python" - "$HF_REPO" "$HF_REVISION" "$MODEL_DIR" "$MANIFEST_SHA" <<'PY'
import sys
from huggingface_hub import HfApi, hf_hub_download, snapshot_download
import hashlib, pathlib, re
from huggingface_hub.errors import GatedRepoError, RepositoryNotFoundError, EntryNotFoundError
repo, rev, out = sys.argv[1:4]
try:
    # Verify the release identity before transferring any shards.
    api = HfApi()
    if not re.fullmatch("[0-9a-f]{40}", rev):
        sys.exit("Expected a full Hugging Face commit SHA.")
    path = hf_hub_download(repo, "SHA256SUMS", revision=rev)
    if hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest() != sys.argv[4]:
        sys.exit("Wrong release manifest. Select the matching commit with OC_HF_REVISION.")
    expected = {line[66:] for line in pathlib.Path(path).read_text().splitlines()}
    present = set(api.list_repo_files(repo, revision=rev))
    if not expected <= present:
        sys.exit("Incomplete upload. Missing release files. Retry after publication.")
    print(f"Downloading verified release {rev}")
    snapshot_download(repo, revision=rev, local_dir=out, max_workers=8, allow_patterns=sorted(expected | {"SHA256SUMS"}))
    pathlib.Path(out, ".oc-revision").write_text(rev + "\n")
except EntryNotFoundError:
    sys.exit("Release manifest missing. Retry after upload or check OC_HF_REVISION.")
except (RepositoryNotFoundError, GatedRepoError):
    sys.exit(f"Cannot open {repo} on Hugging Face. Check your connection.")
PY
fi
say "Checking every file against SHA256SUMS"
[[ -f "$MODEL_DIR/SHA256SUMS" ]] || fail "$MODEL_DIR/SHA256SUMS is missing."
[[ "$(sha256sum "$MODEL_DIR/SHA256SUMS" | cut -d' ' -f1)" == "$MANIFEST_SHA" ]] || fail "Wrong Optimus Crime manifest."
(cd "$MODEL_DIR" && sha256sum --quiet -c SHA256SUMS) || fail "Hash check failed. Delete the bad file(s) above and rerun to fetch them again."
echo "All $(wc -l < "$MODEL_DIR/SHA256SUMS") files match."

if [[ "$OC_PROFILE" == coding ]]; then
  if [[ -z "${OC_DRAFT_DIR:-}" ]]; then
    say "Downloading the drafter $DRAFT_REPO into $DRAFT_DIR (0.8 GB)"
    "$TOOLS/bin/python" - "$DRAFT_REPO" "$DRAFT_REVISION" "$DRAFT_DIR" <<'PY'
import sys
from huggingface_hub import snapshot_download
repo, rev, out = sys.argv[1:4]
snapshot_download(repo, revision=rev, local_dir=out, allow_patterns=["config.json", "model.safetensors"])
PY
  fi
  (cd "$DRAFT_DIR" && sha256sum --quiet -c <<< "$DRAFT_SUMS") || fail "Drafter hash check failed in $DRAFT_DIR. Delete the bad file(s) and rerun."
fi

# ---- 4. start script and service ----------------------------------------------------------------
say "Writing $OC_DIR/start.sh"
START="$OC_DIR/start.sh"
UNIT="$HOME/.config/systemd/user/$SERVICE.service"
stage=$(mktemp -d "$OC_DIR/.install.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
cat > "$stage/start.sh" <<EOF
#!/usr/bin/env bash
# Optimus Crime: the flags it was measured with (qwengine $QWENGINE_COMMIT; $DRAFT_NOTE; $OC_KV KV cache).
set -u
export CUDA_VISIBLE_DEVICES="$GPU_UUID"
unset HF_TOKEN
${ENGINE_ENV}M="$MODEL_DIR"
# The n-gram table is read from disk every token; keep it in the page cache (cold = half speed).
( F=\$(python3 -c "import json,sys;m=json.load(open(sys.argv[1]+'/model.safetensors.index.json'))['weight_map'];print(' '.join(sorted({sys.argv[1]+'/'+v for k,v in m.items() if 'ngram_embedding' in k})))" "\$M")
  [[ -n "\$F" ]] || exit 0
  while true; do cat \$F > /dev/null; sleep 300; done ) &
WARM=\$!; trap 'kill \$WARM 2>/dev/null' EXIT
"$SERVER" --model-dir "\$M" --host $OC_HOST --port $OC_PORT --model-id $OC_MODEL_ID \\
  --ctx $OC_CTX --kv $OC_KV $ENGINE_FLAGS --default-thinking-budget $OC_THINK_BUDGET "\$@"
EOF
chmod +x "$stage/start.sh"
if [[ "${OC_DRY_RUN:-0}" == 1 ]]; then
  mv "$stage/start.sh" "$START"
  say "Installed and checked. Start with $START"
  exit 0
fi

free_vram=$(nvidia-smi -i "$GPU" --query-gpu=memory.free --format=csv,noheader,nounits)
[[ "$free_vram" =~ ^[0-9]+$ ]] && (( free_vram >= MIN_FREE_MIB )) || fail "GPU $GPU has only $free_vram MiB free."

use_service=0
if [[ "${OC_NO_SERVICE:-0}" != 1 ]] && systemctl --user show-environment >/dev/null 2>&1; then
  use_service=1
  mkdir -p "$(dirname "$UNIT")"
  [[ ! -e "$UNIT" && ! -L "$UNIT" ]] || fail "$UNIT already exists. Back it up and move it aside before installing."
fi
[[ ! -L "$START" && ! -d "$START" ]] || fail "Unexpected launcher path."
if [[ -f "$START" ]]; then cp -p "$START" "$stage/previous"; fi
pid=""
rollback() {
  rc=$?
  trap - EXIT
  set +e
  if (( rc != 0 )); then
    echo "Startup failed. Rolling back the new launcher and service." >&2
    if (( use_service )); then
      systemctl --user disable --now "$SERVICE"
      rm -f -- "$UNIT"
      systemctl --user daemon-reload
    elif [[ -n "$pid" ]]; then
      kill -TERM -- "-$pid" 2>/dev/null
    fi
    if [[ -f "$stage/previous" ]]; then mv "$stage/previous" "$START"; else rm -f -- "$START"; fi
  fi
  rm -rf -- "$stage"
  exit "$rc"
}
trap rollback EXIT
trap 'exit 130' INT TERM
mv "$stage/start.sh" "$START"
if (( use_service )); then
  cat > "$UNIT" <<UNITFILE
[Unit]
Description=Optimus Crime on qwengine, port $OC_PORT
[Service]
ExecStart=$START
Restart=on-failure
RestartSec=15
StandardOutput=append:$OC_DIR/server.log
StandardError=append:$OC_DIR/server.log
[Install]
WantedBy=default.target
UNITFILE
  systemctl --user daemon-reload
  systemctl --user start "$SERVICE"
else
  command -v setsid >/dev/null || fail "Need setsid for background mode."
  nohup setsid "$START" >> "$OC_DIR/server.log" 2>&1 < /dev/null &
  pid=$!
fi

base="http://$OC_HOST:$OC_PORT"
check_process() {
  if (( use_service )); then
    systemctl --user is-active --quiet "$SERVICE" || fail "Service exited."
  else
    kill -0 "$pid" 2>/dev/null || fail "Server exited."
  fi
}
get() { curl --noproxy '*' --max-time 5 -fsS "$base/$1"; }
for _ in $(seq 1 120); do
  check_process
  if get health >/dev/null 2>&1; then break; fi
  sleep 3
done
get health >/dev/null || fail "Server unavailable. See $OC_DIR/server.log."
get v1/models | python3 -c '
import json,sys
models=json.load(sys.stdin)["data"]
if not any(m.get("id")==sys.argv[1] and m.get("owned_by")=="qwengine" and m.get("max_model_len")==int(sys.argv[2]) for m in models):
    sys.exit("Unexpected model ID, engine or context")
' "$OC_MODEL_ID" "$OC_CTX"
curl --noproxy '*' --max-time 90 -fsS "$base/v1/chat/completions" -H 'Content-Type: application/json' \
  -d "{\"model\":\"$OC_MODEL_ID\",\"messages\":[{\"role\":\"user\",\"content\":\"Say ready.\"}],\"max_tokens\":20,\"chat_template_kwargs\":{\"enable_thinking\":false}}" |
python3 -c '
import json,sys
reply=json.load(sys.stdin)
content=reply["choices"][0]["message"]["content"].strip()
if reply.get("model")!=sys.argv[1] or not content:
    sys.exit("Wrong response model or empty completion")
print("Model says:",content)
' "$OC_MODEL_ID"
check_process
if (( use_service )); then systemctl --user enable "$SERVICE"; fi
say "Done. OpenAI-compatible API at $base/v1 ($OC_MODEL_ID)"
exit 0
