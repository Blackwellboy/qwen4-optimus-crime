# Switching a 5090 to Optimus Crime and back

## Back to a previous build

The installer touches nothing outside its own folder (`~/optimus-crime`) and its own `optimus-crime` user service. To go back
to whatever the card served before, stop this one and start the old one:

```bash
systemctl --user disable --now optimus-crime
systemctl --user enable --now <your previous service>
```

## Installing next to another build

Stop whatever holds the GPU (it needs about 30 GB free), then:

```bash
bash install.sh                        # or OC_MODEL_DIR=/path/to/weights to skip the download
systemctl --user stop optimus-crime    # to free the card again
systemctl --user disable optimus-crime # to stop it starting at login
```

The installer leaves everything under `~/optimus-crime`; delete that folder and
`~/.config/systemd/user/optimus-crime.service` to remove it.
