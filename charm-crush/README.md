# HASSCrush

Charm [Crush](https://github.com/charmbracelet/crush), a terminal AI coding agent, in your Home Assistant sidebar.

Install steps, all options and usage are in **[DOCS.md](DOCS.md)** (also shown in the add-on's **Documentation** tab) and the repository [README.md](../README.md).

## Files in this folder

| File | Contents |
|---|---|
| `config.yaml` | Add-on definition: options and their schema. |
| `Dockerfile`, `build.yaml` | Image build. |
| `rootfs/run.sh` | Start-up script. |
| `rootfs/lib.sh` | Helper functions used by `run.sh`. |
| `rootfs/touchbar.js` | On-screen key bar and copy/paste helpers for the web terminal. |
| `apparmor.txt` | AppArmor profile. |
| `translations/en.yaml` | Option labels and descriptions shown in Home Assistant. |
| `DOCS.md` | Full documentation. |
| `CHANGELOG.md` | Release notes. |
| `icon.png`, `logo.png` | Icons. |

## A note on AI assistance

Parts of this project — code, configuration, and documentation — were written with the help of generative AI. Everything in here was reviewed, tested, and corrected by a human before being committed; nothing was accepted on the model's say-so.

## License

BSD 2-Clause — see [LICENSE](../LICENSE).
