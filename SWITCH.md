# Switching a 5090 to Optimus Crime and back

## Back to a previous build

The installer touches nothing outside its own folder (`~/optimus-crime`) and its own `optimus-crime` user service. To go back
to whatever the card served before, stop this one and start the old one:

```bash
systemctl --user disable --now optimus-crime
systemctl --user enable --now <your previous service>
```

## Between the standard and the coding profile

Both use the same folder and weights. The first switch builds the other engine (about 10 minutes) and downloads a 0.8 GB drafter; after that
it takes about a minute, mostly checking file hashes. `OC_DRY_RUN=1` rewrites the start script without starting anything:

```bash
systemctl --user stop optimus-crime
curl -fsSL https://raw.githubusercontent.com/Blackwellboy/qwen4-optimus-crime/main/install.sh | OC_DRY_RUN=1 OC_PROFILE=coding bash
systemctl --user start optimus-crime
```

To go back, run the same three lines with `OC_PROFILE=standard`. If you set other options when you installed (`OC_DIR`, `OC_PORT`, `OC_CTX`
and so on), give them again. If you installed with `OC_NO_SERVICE=1`, stop the server yourself and run `~/optimus-crime/start.sh` afterwards.

## Installing next to another build

Stop whatever holds the GPU (it needs about 30 GB free), then:

```bash
bash install.sh                        # or OC_MODEL_DIR=/path/to/weights to skip the download
systemctl --user stop optimus-crime    # to free the card again
systemctl --user disable optimus-crime # to stop it starting at login
```

The installer leaves everything under `~/optimus-crime`; delete that folder and
`~/.config/systemd/user/optimus-crime.service` to remove it.
