# Switching a 5090 to Optimus Crime and back

## Our PC (live since 13 Dec 2026 22:59 AEDT)

Optimus Crime is what the PC's 5090 serves now: user unit `qwen4-qwengine-5090.service`, port 18951, model folder
`~/swiftsb-5090/SwiftSB-NVFP4-mtp1207`, `--ctx 524288`, same model alias as before (so OpenCode and Hermes needed no change).

Roll back to the previous build (BE, `Ours-Heretic-NVFP4-s6t149-mtp1207`):

```bash
cp ~/.config/systemd/user/qwen4-qwengine-5090.service ~/swiftsb-5090/unit-backup/qwen4-qwengine-5090.service.optimus-crime
cp ~/swiftsb-5090/unit-backup/qwen4-qwengine-5090.service.20261213 ~/.config/systemd/user/qwen4-qwengine-5090.service
systemctl --user daemon-reload && systemctl --user restart qwen4-qwengine-5090
curl -s 127.0.0.1:18951/health      # {"status":"ok"} after about a minute
```

Switch back to Optimus Crime: copy `qwen4-qwengine-5090.service.optimus-crime` back the same way and restart.
Downtime is the model load, about 60-90 s. Only one model fits on the card: the old unit has `Conflicts=` with the Basalt and
EXL3 units, so only one of them runs.

## Any other 5090 box

Stop whatever holds the GPU (it needs about 30 GB free), then:

```bash
HF_TOKEN=hf_... bash install.sh        # or OC_MODEL_DIR=/path/to/weights to skip the download
systemctl --user stop optimus-crime    # to free the card again
systemctl --user disable optimus-crime # to stop it starting at login
```

The installer leaves everything under `~/optimus-crime`; delete that folder and
`~/.config/systemd/user/optimus-crime.service` to remove it.
