---
license: apache-2.0
base_model: Qwen/Qwen4-35B-A3B
pipeline_tag: text-generation
language:
- en
tags:
- qwen4
- moe
- nvfp4
- rtx-5090
- blackwell
- qwengine
- swift
- spellbreaker
- uncensored
- speculative-decoding
- mtp
---

![Optimus Crime: Qwen4 35B uncensored, 753 tok/s, 524K context](assets/hero.jpg)

# Optimus Crime

**Qwen4-35B-A3B at 753 code and 505 prose tok/s on one RTX 5090: Swift's shorter thinking plus Spellbreaker's uncensor edit, NVFP4 experts,
Qwen's 7 Dec MTP drafter, 524K context in 32 GB.**

```bash
curl -fsSL https://raw.githubusercontent.com/Blackwellboy/qwen4-optimus-crime/main/install.sh | bash
```

On Windows (runs the same installer inside WSL), in PowerShell:

```powershell
irm https://raw.githubusercontent.com/Blackwellboy/qwen4-optimus-crime/main/install.ps1 | iex
```

One command checks the card and driver, builds qwengine at the tested commit, downloads the weights from
[Hugging Face](https://huggingface.co/BlackwellBoy/Qwen4-35B-A3B-Optimus-Crime) (resumable, every file hash-checked),
starts an OpenAI-compatible server on `127.0.0.1:8004` and asks it one question.

There is also an optional [coding profile](#the-coding-profile-optional): faster code and file edits, several requests at once and image
input, with slightly slower prose and thinking. The command above installs the standard profile.

## Installation checks and recovery

From a clone, run `bash install.sh` or `.\install.ps1`; Windows then uses the sibling script on disk. No login is needed.

- Choose a physical index with `OC_GPU=1`. The default is the first compatible card. Check the selected card is available first. The launcher saves its GPU UUID. Use absolute Linux paths without spaces.
- Downloads require the exact SHA256SUMS digest pinned in install.sh. The default is [model commit 42ff13d2](https://huggingface.co/BlackwellBoy/Qwen4-35B-A3B-Optimus-Crime/tree/42ff13d20aff2ae1c0686f725fdc63edbe1c7ad2). The installer records the downloaded revision in `model/.oc-revision`. For a repeatable reinstall set `OC_HF_REVISION` to that full 40-character SHA. An incomplete upload, changed manifest or missing shard fails closed. Existing local packs also require the release manifest.
- `OC_DRY_RUN=1` still builds and writes files. Use a separate directory for staging. An active service, an occupied port on startup or an existing service unit in service mode blocks installation. Keep prior deployments separate.
- The server must report the requested model ID, qwengine owner and context and return a nonempty answer under that ID. Only then is the new user unit enabled at login. Startup failure removes the new service or terminates the new background process group and restores any previous launcher. Downloaded files and build changes remain.
- Run `python3 -m unittest discover -s tests -v` and `pwsh -NoProfile -File tests/windows.ps1` for offline checks. The tests simulate external tools and model data. GPU performance comes from the [original measurement records](evidence/5090.json).

## Overview

Optimus Crime serves Qwen4-35B-A3B (35B total, 3B active MoE) on a single RTX 5090 with
[qwengine](https://github.com/satellitedown/qwengine). The routed experts are our own NVFP4 quantization of the original
model; the attention weights are UkisAI's Swift post-train with Spellbreaker's uncensor edit added; the drafter is the MTP head
from Qwen's 7 Dec 2026 update. Compared with our previous 5090 build (BE, same engine, same run) it writes about 7% faster,
thinks about 16% less, and scores similarly on GSM8K and MMLU. It is the build our own 5090 serves since 13 Dec 2026.

Sister builds: [Swift Getaway](https://github.com/Blackwellboy/qwen4-swift-getaway) (**coming soon** — DGX Spark release candidates in final testing) and
[Grand Theft Autoregressive](https://github.com/Blackwellboy/qwen4-grand-theft-autoregressive) (the same Swift + Spellbreaker
weights on a DGX Spark; private for now), [Spellbreaking Bad](https://github.com/Blackwellboy/qwen4-spellbreaking-bad),
[Basalt and Battery](https://github.com/Blackwellboy/qwen4-basalt-and-battery). Earlier 5090 build:
[qwen4-be-5090](https://github.com/Blackwellboy/qwen4-be-5090).

## Build components

| Component | Source | Revision | sha256 | Licence |
|---|---|---|---|---|
| Base model | [Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B) | `e45bb952` (7 Dec 2026) | | Apache-2.0 |
| Routed experts | Our NVFP4 (W4A4) of the original BF16: NVIDIA Model Optimizer 0.48.0 (`56e8d564`), local_hessian, 512 x 2,048-token calibration set; n-gram table FP8; every other tensor BF16 bytes of the source | built 4 Dec 2026 | per file: `SHA256SUMS` in the HF repo | Apache-2.0 |
| Shorter thinking | [ukisai/Swift-Qwen4-35B-A3B](https://huggingface.co/ukisai/Swift-Qwen4-35B-A3B): attention post-train (30 GDN `in_proj_qkv` / `in_proj_z` / `out_proj`, 10 each `q/k/v/o_proj`) | `b4be5d49` | | Apache-2.0 |
| Uncensor edit | [benthecarman/Qwen4-35B-A3B-uncensored](https://huggingface.co/benthecarman/Qwen4-35B-A3B-uncensored) (Spellbreaker), applied to Swift as a task vector (Swift + (Spellbreaker − original)) in fp32, rounded to BF16 | `93b43903` | | MIT |
| Attention overlay | the 130 Swift + Spellbreaker BF16 attention tensors, `swiftsb-attn.safetensors` (2.56 GB); `model.safetensors.index.json` points those names at it | 13 Dec 2026 | `0814ceae6175db1c4fa23be57c795b025b9fed62202291361edb09b7ff5545fd` | Apache-2.0 + MIT |
| Drafter | Qwen's MTP head from the 7 Dec update (31 `mtp.*` tensors, BF16), `mtp-1207.safetensors` | `e45bb952` | `2d56ba9c6d4148c455d7e009a637976f8e5e9610dace229d6aa934da32d11377` | Apache-2.0 |
| Engine | [satellitedown/qwengine](https://github.com/satellitedown/qwengine), built with a private CUDA 13.4.92 toolkit | `c1a62a3` (10 Dec 2026; was `8d8d559` until 14 Dec) | | Apache-2.0 |
| Coding profile only: engine | the same project at v2.3, with [our patch](patches/qwengine-9ebc60f-coding.patch) | `9ebc60f` | `f9e0013ba7141978a0532023c7b767ba6bca3369739cadc614400b92d15bc763` (patch) | Apache-2.0 |
| Coding profile only: drafter | [BlackwellBoy/Qwen4-35B-A3B-Mix-DFlash2](https://huggingface.co/BlackwellBoy/Qwen4-35B-A3B-Mix-DFlash2) | `0ca5ccef` | `862df26e2887e8735b2265e4b9089f605e25e79730ec739a43aef92262df29d8` | Apache-2.0 |
| Installer | `install.sh`, `install.ps1` (this repo) | | | Apache-2.0 |

The Hugging Face repo holds the complete runnable folder (about 48 GB: 11 NVFP4 shards, the overlay, the MTP head, tokenizer
and configs). The shards still contain the previous attention tensors, which the index no longer uses.

## Performance

One RTX 5090 (32 GB), WSL2 on Windows 11, qwengine `8d8d559`, one user, fresh held-out prompts, 13 Dec 2026. All three builds
ran in the same session with the same harness. Source: `rtx5090/optimus-crime-2026-12-13/` on the findings branch of
Blackwellboy/qwen4-dense-weight-quant.

| Measure | **Optimus Crime** | Spellbreaker only | BE (previous build) |
|---|---|---|---|
| 1 user greedy, thinking off: code / prose / chat / other tok/s | **753 / 505 / 551 / 407** | 715 / 480 / 564 / 399 | 706 / 471 / 544 / 402 |
| GSM8K 200 / MMLU 400 (greedy, thinking off) | **195 / 298** | 195 / 294 | 196 / 297 |
| Thinking tokens, 189 paired prompts: mean (median) | **2,318 (1,393)** | 2,765 (1,731) | 2,767 (1,576) |

| Long prompt (fresh text each request), 13 Dec on `8d8d559` | 2K | 32K | 128K | 250K | 330K | 450K |
|---|---|---|---|---|---|---|
| Writing tok/s, median | 587 | 572 | 571 | 503 | 433 | 406 |
| Time to first word | 0.1 s | 2.4 s | 10.3 s | 19.3 s | 27.1 s | 38.6 s |

### 14 Dec 2026: engine update to qwengine `c1a62a3`

Same weights, same harness, same card; the old and new engine measured back to back (three one-user passes each). The
installer now builds `c1a62a3`.

| Measure | qwengine `8d8d559` | **qwengine `c1a62a3`** |
|---|---|---|
| 1 user greedy, thinking off: code / prose tok/s (three passes) | 727-745 / 497-527 | **736-750 / 505-518** |
| GSM8K 200 / MMLU 400 (greedy, thinking off) | 195 / 298 | **195 / 298** |
| Greedy answers identical to the 13 Dec run | 600/600 | **600/600** |

| Long prompt, writing tok/s median (time to first word) | 2K | 32K | 128K | 250K | 330K | 450K |
|---|---|---|---|---|---|---|
| qwengine `8d8d559` | 590 (0.1 s) | 587 (2.4 s) | 593 (9.8 s) | 580 (18.6 s) | 452 (26.3 s) | 425 (37.7 s) |
| **qwengine `c1a62a3`** | 594 (0.1 s) | 557 (2.4 s) | 584 (9.8 s) | 575 (18.1 s) | **554 (25.4 s)** | **532 (36.0 s)** |

Short-context speed is unchanged within run-to-run noise; past 300K the new engine writes about 20-25% faster (all four
text kinds improved). One sample per kind per size, so treat single cells as approximate.

We also tried upstream's DFlash2 drafter (stock and a BE-matched one) on these weights: code was about level with MTP
(712-807 tok/s) but prose was about 25% slower (375-394), so Optimus Crime stays on MTP. Numbers: [evidence/5090.json](evidence/5090.json).

| Users at once | 1 | 2 | 4 | 8 |
|---|---|---|---|---|
| Total tok/s | 718-784 | 698-769 | 608-693 | 595-674 |
| Time to first token, median (worst) | 0.03 s | 0.3 s (0.6 s) | 0.9 s (1.8 s) | 2.0 s (4.6 s) |

qwengine runs one request at a time; extra users queue. Uncensor results (judge, labels only) are in the findings file above
and `quality/REFUSAL-CHECK.md`.

## The coding profile (optional)

Same weights, with a newer engine, our engine changes and a different drafter. It is what our own 5090 runs. **Pick it for coding, agents,
file edits or several users. Stay on the standard profile for one person mostly writing prose or thinking through problems, or for prompts
over 128K tokens, which we have not measured on it.**

```bash
curl -fsSL https://raw.githubusercontent.com/Blackwellboy/qwen4-optimus-crime/main/install.sh | OC_PROFILE=coding bash
```

```powershell
$env:OC_PROFILE = 'coding'; irm https://raw.githubusercontent.com/Blackwellboy/qwen4-optimus-crime/main/install.ps1 | iex
```

One RTX 5090, 23 Dec 2026, both profiles in the same session on the same harness:

| Measure | Standard | Coding | Change |
|---|---|---|---|
| Code, tok/s | 783 | **883** | 13% faster |
| Editing a file, tok/s (edits exactly right) | 1,291 (6 of 8) | **1,947** (5 of 8) | 51% faster |
| Chat, tok/s | 599 | 614 | 3% faster |
| Prose, tok/s | **531** | 513 | 3% slower |
| Thinking on: code / prose / chat, tok/s | **702 / 607 / 567** | 663 / 591 / 546 | 6 / 3 / 4% slower |
| 1 / 2 / 4 / 8 users at once, total tok/s | 808 / 783 / 702 / 678 | **995 / 1,084 / 1,258 / 1,275** | 23 / 38 / 79 / 88% faster |
| 32K prompt: writing tok/s (first word) | 636 (2.4 s) | 654 (**1.4 s**) | 3% faster |
| 128K prompt: writing tok/s (first word) | 621 (9.8 s) | 610 (**6.1 s**) | 2% slower |
| GSM8K 200 / MMLU 400 (greedy, thinking off) | 195 / 298 (14 Dec) | 195 / 300 | level |

- It answers up to 4 requests at once (`OC_USERS`, 1 to 4) and reads images. The standard profile does neither.
- It used up to 30.0 GiB of the card in our test, about 1.8 GiB more than the standard profile, so close other GPU programs first. Idle chats
  may take up to 8 GB of system RAM, on top of the page cache described below.
- One session, so read differences of a few percent as level. The engine's reply cache was off in the test. The installed server leaves it
  on, so repeated text can write faster than these numbers.
- Not measured: prompts over 128K, `OC_CTX=786432`, and harder tests such as AIME or LiveCodeBench on this exact build.

**What is different.** The engine is qwengine v2.3 (`9ebc60f`) plus [one patch](patches/qwengine-9ebc60f-coding.patch), which the installer
applies before building. The first two changes below are settings that
are off in the engine by default; the installer's start script turns them on. The third, a fix, is always on.

- Long chats stay ready when several are open, instead of being read again from the start (`QWENGINE_SNAPSHOT_SPREAD`,
  `QWENGINE_SLOT_KEEP_TOKENS`).
- Long unchanged stretches of a file are copied up to 128 tokens at a time (`QWENGINE_WIDE_COPY`). This works when one request runs alone.
- With a DFlash2 drafter, plain v2.3 could turn the drafter off after text it guessed badly and leave it off for later replies. In our test
  that halved the speed of a whole test. The patch keeps checking, so the drafter comes back.

The drafter is [Mix-DFlash2](https://huggingface.co/BlackwellBoy/Qwen4-35B-A3B-Mix-DFlash2), an average of two existing drafters.

[SWITCH.md](SWITCH.md) shows how to change between the two profiles. Numbers: [evidence/5090.json](evidence/5090.json).

## Memory and context

Served context 524,288 tokens with k8v8 KV cache: about 29.2 GB of the card's 32 GB. Measured ceiling (13 Dec, same tensor
shapes, BE pack):

| Context, KV cache | GPU memory | Result |
|---|---|---|
| **524,288, k8v8 (default)** | 29.2 GB | served |
| 786,432, k8v4 | 30.4 GB | needle 3/3 at 623K in 55 s; 359-367 tok/s at 552-638K; first word 51-61 s |
| 786,432, k8v8 | 32.1 GB | too tight, needle not answered in 600 s |
| 1,048,576, any | 32.1-33.1 GB | does not fit; spills into system RAM |

`OC_CTX=786432 OC_KV=k8v4 bash install.sh` sets up the larger window. Keep about 50 GB of system RAM for the page cache: the
n-gram table (about 19 GB) is read from disk on every token and the start script keeps it warm (cold, speed halves).

## Quick start

`install.sh` settings: `OC_DIR` (default `~/optimus-crime`), `OC_PORT` (8004), `OC_HOST`, `OC_CTX`, `OC_KV`,
`OC_MODEL_ID` (`optimus-crime`), `OC_MODEL_DIR` (use weights you already have), `OC_DRY_RUN=1` (install and
check, don't start), `OC_NO_SERVICE=1` (no systemd user service), `OC_PROFILE=coding` (the optional profile above, with `OC_USERS` and `OC_DRAFT_DIR`). Needs Linux x86_64 or WSL2, NVIDIA driver 580+, git, curl,
python3-venv, a C++ compiler (GCC 12-16), about 56 GB of disk. No system CUDA needed; drivers are never touched.

```bash
curl -s 127.0.0.1:8004/v1/chat/completions -H 'Content-Type: application/json' -d '{
  "model": "optimus-crime", "messages": [{"role": "user", "content": "Write a haiku about a heist."}],
  "chat_template_kwargs": {"enable_thinking": false}}'
```

Thinking is on by default (capped at 16,384 tokens; `OC_THINK_BUDGET` changes it). Sampling defaults follow Qwen's
`generation_config.json` (T 1.0, top_p 0.95, top_k 20).

## Also runs on

| Hardware | How | Measured | Status |
|---|---|---|---|
| **RTX 5090 (32 GB)** | this repo | 753 code / 505 prose tok/s | tested |
| DGX Spark (GB10, 128 GB) | [Swift Getaway](https://github.com/Blackwellboy/qwen4-swift-getaway): same Swift + Spellbreaker attention on the ALDRISE engine | 208 code / 107 prose tok/s baseline (13 Dec); tuned release candidates in final testing | coming soon |
| DGX Spark (GB10, 128 GB) | [Grand Theft Autoregressive](https://github.com/Blackwellboy/qwen4-grand-theft-autoregressive): Basalt engine, also reads images | 181 code / 106 prose tok/s, 1 user greedy (13 Dec) | tested, private |
| RTX PRO 6000 Blackwell and other sm_120 cards with 32 GB+ | this repo; qwengine supports them | not measured | untested |
| Smaller cards (8-24 GB) | none for Swift + Spellbreaker yet. A Spellbreaker-only GGUF (IQ4_XS, 31.8 GB) exists privately, without Swift | | not yet |

qwengine targets compute capability 12.0 (sm_120a); its kernels don't run on Hopper, Ampere or Ada cards. On a DGX Spark use the sibling builds above.

## Switching

See [SWITCH.md](SWITCH.md) to move a 5090 that already serves another build to this one, and back.

## Limitations

- Standard profile: one request at a time. Fine for one person or an agent; a queue for teams. The coding profile answers up to 4 at once.
- Standard profile: text only. The coding profile reads images.
- Spellbreaker costs about 0.8 points of full MMLU against the original model, mostly maths and physics questions (measured on
  Spellbreaker's own weights, findings `research/SPELLBREAKER-AB-2026-12-09.md`); MMLU 400 here is level with our previous build.
- KL against Swift + Spellbreaker BF16 has not been measured.
- It is uncensored: it will answer requests the original model refuses. You are responsible for how you use it.
- One card, one day of runs; speed varies a few percent run to run and depends on the n-gram table staying in RAM.

## Credits and licences

- **Qwen team, Alibaba Cloud**: Qwen4-35B-A3B and its 7 Dec 2026 MTP head, Apache-2.0.
- **UkisAI**: Swift-Qwen4-35B-A3B, Apache-2.0. We modified its weights (added the Spellbreaker edit). Please cite
  `swift-qwen4-35b-a3b` (UkisAI, 2026).
- **Spellbreaker** by Ben Carman ([benthecarman/spellbreaker](https://github.com/benthecarman/spellbreaker)): the uncensoring
  edit and Qwen4-35B-A3B-uncensored weights, MIT.
- **qwengine** by satellitedown ([satellitedown/qwengine](https://github.com/satellitedown/qwengine)): the inference engine,
  Apache-2.0. We changed it for the coding profile (see the patch).
- **RadixArk** ([Qwen4-35B-A3B-Dflash2](https://huggingface.co/RadixArk/Qwen4-35B-A3B-Dflash2)) and **dari-ai**
  ([Qwen4-35B-A3B-DFlash2-Agent](https://huggingface.co/dari-ai/Qwen4-35B-A3B-DFlash2-Agent)): the drafters behind the coding profile's
  drafter, Apache-2.0.
- **NVIDIA**: Model Optimizer (NVFP4 quantization) and the CUDA 13.4 toolkit wheels the installer fetches, under NVIDIA's
  licences.
- NVFP4 quantization, overlay, installer and measurements: BlackwellBoy, Apache-2.0. Third-party licences: [NOTICE](NOTICE).
- "Optimus Crime" is BlackwellBoy's own build name, not a Qwen, UkisAI, Spellbreaker or qwengine release.

## Citation

```bibtex
@misc{blackwellboy2026optimuscrime,
  title  = {Optimus Crime: Qwen4-35B-A3B with Swift and the Spellbreaker edit on one RTX 5090 (qwengine, NVFP4, MTP)},
  author = {BlackwellBoy},
  year   = {2026},
  url    = {https://huggingface.co/BlackwellBoy/Qwen4-35B-A3B-Optimus-Crime}
}
```

Upstream: [Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B) ·
[ukisai/Swift-Qwen4-35B-A3B](https://huggingface.co/ukisai/Swift-Qwen4-35B-A3B) ·
[benthecarman/spellbreaker](https://github.com/benthecarman/spellbreaker) ·
[benthecarman/Qwen4-35B-A3B-uncensored](https://huggingface.co/benthecarman/Qwen4-35B-A3B-uncensored) ·
[satellitedown/qwengine](https://github.com/satellitedown/qwengine)
