# HASSCrush

<p align="center">
  <img src="charm-crush/logo.png" alt="Crush" width="520">
</p>

HASSCrush is a Home Assistant add-on that puts [Charm Crush](https://github.com/charmbracelet/crush), a terminal AI coding agent, in your Home Assistant sidebar. It uses your own models (Ollama Cloud, an Ollama server on your network, or any OpenAI-compatible service) and can connect to MCP tool servers. The terminal session keeps running when you close the browser tab.

> The shape of this add-on (a web terminal behind HA ingress with a persistent tmux session) was inspired by [robsonfelix's claudecode add-on](https://github.com/robsonfelix/robsonfelix-hass-addons).

## Features

- **Terminal in the sidebar.** A shell with Crush ready to run, protected by your Home Assistant login.
- **Your models.** Ollama Cloud, an OpenAI-compatible service (OpenRouter, OpenAI and others), and optionally your own Ollama server.
- **Persistent sessions.** Close the tab or lose the connection; the session is still there when you come back.
- **MCP servers (optional).** Connect memory, vision, search or other tool servers from one option.
- **Shared config (optional).** Several machines can load one Crush config from a URL.
- **Touch bar (optional).** On phones and tablets, an on-screen row of keys (Shift, Ctrl, Alt, Tab, Esc, Del, Copy, Paste). Swipe it sideways if the keys do not fit the screen.
- **Home Assistant access.** The `ha` command is installed and Crush can call the Home Assistant API.
- **Crush updates (optional, off by default).** Install a newer Crush release at start-up, checked against a hash you supply.

## Requirements

- Home Assistant OS or a Supervised install (any install that runs add-ons).
- A CPU of type `amd64` or `aarch64`.
- One model source:
  - an Ollama Cloud API key, or
  - an OpenAI-compatible service URL and API key.

  An Ollama server on your network (`local_ollama_url`) is added alongside the main provider; it does not replace it.

## Install

1. In Home Assistant open **Settings → Add-ons → Add-on Store → ⋮ → Repositories**.
2. Add `https://github.com/rainyvalley/HASCRUSH` and close the dialog.
3. Refresh the store and install **HASSCrush**.
4. Open the add-on's **Configuration** tab and set a model source:
   - Ollama Cloud: paste your key into `ollama_api_key`.
   - Another service: set `provider` to `third_party`, then fill in `third_party_base_url` and `third_party_api_key`.
5. Click **Start**.
6. Click **HASSCrush** in the sidebar and type `crush`.

The add-on log shows lines starting with `[addon]` during start-up. If Crush shows a "Choose a model" screen, no key was found; see [Troubleshooting](#troubleshooting).

## Configuration

Set these in the add-on's **Configuration** tab, then restart the add-on.

### Model source

| Option | Default | What it does |
|---|---|---|
| `provider` | `ollama` | `ollama`: Ollama Cloud (plus your own Ollama server if `local_ollama_url` is set). `third_party`: any OpenAI-compatible service. |
| `ollama_api_key` | empty | Your Ollama Cloud key. Hidden in the form. Takes priority over `ollama_key_url`. |
| `ollama_key_url` | empty | A URL that returns one line, `OLLAMA_API_KEY=...`. Used when `ollama_api_key` is empty. |
| `local_ollama_url` | empty | Your own Ollama server, for example `http://<ollama-host>:11434/v1`. Adds an `ollama-local` provider whose models appear in the model picker. With `crush_config_url`, see [Central config](#central-config). |
| `third_party_base_url` | empty | With `third_party`: the service's API base URL, for example `https://openrouter.ai/api/v1`. |
| `third_party_api_key` | empty | With `third_party`: the service's API key. Hidden in the form. |
| `disti_token` | empty | Sent as an `X-Disti-Token` header when fetching `ollama_key_url` or an MCP `token_url`, for file servers that require it. URL-safe characters only. Hidden in the form. |

### Models

| Option | Default | What it does |
|---|---|---|
| `crush_large_model` | `ollama-cloud/deepseek-v4.1-flash:1214` | Main model, chosen from a list. |
| `crush_large_model_custom` | empty | Any model id. Overrides the list when set. |
| `crush_small_model` | `ollama-cloud/deepseek-v4.1-flash:1214` | Helper model for titles and summaries, chosen from a list. |
| `crush_small_model_custom` | empty | Any model id. Overrides the list when set. |
| `crush_deep_model` | `ollama-cloud/deepseek-v4.1-flash:1214` | Extra model added to the picker for hard problems. Crush uses it only when you select it. |
| `crush_deep_model_custom` | empty | Any model id. Overrides the list when set. |
| `crush_reasoning_effort` | `high` | Thinking effort for the main model: `low`, `high` or `max`. |
| `crush_discover_models` | `true` | Add every model your providers offer to the picker. Set `false` to show only models listed in the config. |

- A model id has the form `provider/model` and may contain letters, digits and `. _ : / @ + -`.
- The lists offer `ollama-cloud/deepseek-v4.1-flash:1214`, `ollama-cloud/deepseek-v4.1-flash:1017`, `ollama-cloud/deepseek-v4.1-flash`, `ollama-cloud/glm-5.3-flash`, `ollama-cloud/glm-5.3`, `ollama-cloud/kimi-k3` and `ollama-cloud/gemma4:31b`.
- For a model on your own Ollama server, use a **Custom** field, for example `ollama-local/<model-tag>`.

**Model defaults:** the three model slots come from the Configuration tab. `CRUSH_LARGE_MODEL`, `CRUSH_SMALL_MODEL` and `CRUSH_DEEP_MODEL` set in the add-on's environment or env file take precedence over it. The add-on does not write model settings on first start. If an earlier version put those lines in `/config/crushdata/env`, delete them to go back to the Configuration tab. See [Files](#files).

### Servers and shared config

| Option | Default | What it does |
|---|---|---|
| `mcp_servers` | empty | MCP tool servers as one JSON array. See [MCP servers](#mcp-servers). |
| `crush_config_url` | empty | URL of a shared Crush config, fetched at every start. Requires `crush_config_sha256`. See [Central config](#central-config). |
| `crush_config_sha256` | empty | SHA-256 hash the fetched config must match. |
| `crush_config_allow_http` | `false` | Accept a `crush_config_url` starting with `http://`. When `false`, only `https://` is accepted. |

### Terminal

| Option | Default | What it does |
|---|---|---|
| `terminal_font_size` | `14` | Text size, 10 to 24. |
| `terminal_theme` | `dark` | `dark` or `light`. |
| `terminal_mouse` | `true` | `true`: mouse wheel and clicks work inside Crush; select text with Shift+drag (Option+drag on a Mac). `false`: a plain drag selects text. |
| `touch_bar` | `true` | Show the key bar on touch devices. Desktop browsers do not show it. |
| `touch_bar_offset` | `0` | Move the bar up or down by this many pixels (-400 to 400). `0` means automatic (-40 on iPhone and iPad, 0 elsewhere). |
| `osc52_autocopy` | `false` | `false`: when Crush or tmux copies text, a notice with a **Copy** button appears; the clipboard changes only when you tap it. `true`: copy silently. |
| `touch_bar_debug` | `false` | Show position numbers above the bar. Use only if the bar sits in the wrong place. |
| `working_directory` | `/homeassistant` | Folder Crush starts in. Must be under `/homeassistant`, `/config`, `/share` or `/media`; anything else falls back to `/homeassistant`. It does not restrict which paths Crush can open. |
| `session_persistence` | `true` | Keep the terminal session running after you disconnect. |

### Crush updates

| Option | Default | What it does |
|---|---|---|
| `auto_update_crush` | `false` | Install the Crush release named below at start-up. Needs both options below. |
| `crush_update_version` | empty | Exact Crush release to install, for example `0.101.0`. Must be newer than the built-in Crush, otherwise it is ignored. |
| `crush_update_sha256` | empty | SHA-256 of `crush_<version>_Linux_<x86_64 or arm64>.tar.gz`, from that release's `checksums.txt`. The download is used only if it matches. |

If the check or download fails, the built-in Crush is used and the log says why.

## Usage

### Providers

| You want | Set |
|---|---|
| Ollama Cloud | `provider` = `ollama`, `ollama_api_key` |
| Ollama Cloud plus your own Ollama server | the above, plus `local_ollama_url` |
| OpenRouter | `provider` = `third_party`, `third_party_base_url` = `https://openrouter.ai/api/v1`, `third_party_api_key` |
| OpenAI | `provider` = `third_party`, `third_party_base_url` = `https://api.openai.com/v1`, `third_party_api_key` |
| Another OpenAI-compatible service | `provider` = `third_party`, its base URL and key |

With `third_party`, the provider is named `openai-compat-3p`. The listed default models usually do not exist on your service, so set the Custom fields to `openai-compat-3p/<model id>`, for example `openai-compat-3p/meta-llama/llama-3.1-8b-instruct`.

- Custom ids are used as given, without prices or token limits. If Crush reports a missing token limit, add a `model add` line (see [Switching and adding models](#switching-and-adding-models)).
- An `http://` base URL sends your key unencrypted. Use `https://` where possible.
- The third-party key is not saved to disk.
- If the log says `could not be remapped safely`, the config's `provider add ollama-cloud` line is malformed or has more than one `--base-url`. The third-party key is not used until you fix that line.

### Switching and adding models

- **Switch model:** press Ctrl+L in the terminal, or type `/` and choose *models*.
- **Refresh the list:** restart the add-on. The model list is read at start-up.
- **Add model details** (price, context size, reasoning effort): edit `/config/crushdata/config/crush/crushrc` (or your central config) and restart.

```bash
model add ollama-cloud/example-model --name "Example Model" --context-window 1048576 \
  --default-max-tokens 16000 --can-reason true --reasoning-effort high \
  --price-input 3.27 --price-output 16.33
model large ollama-cloud/example-model --reasoning-effort high
model small ollama-cloud/example-model --reasoning-effort high
```

### MCP servers

Put all MCP servers in the `mcp_servers` option as one JSON array, one entry per server. An entry replaces only the server with the same name; other servers in the config are kept. Leave empty to leave the config unchanged.

```json
[{"name":"memory","url":"http://<mcp-host>:8300/mcp","token_url":"http://<mcp-host>/memory-mcp.token"},
 {"name":"vision","url":"http://<mcp-host>:3011/mcp","token":"<your-token>"},
 {"name":"search","url":"http://<mcp-host>:3000/mcp"},
 {"name":"cad","command":"socat","args":["STDIO","TCP:<mcp-host>:3010"],"token_url":"http://<mcp-host>/cad-mcp.token","timeout":20}]
```

| Kind | Fields |
|---|---|
| Web server | `name`, `url`, and optionally `token` or `token_url` (fetched at start). |
| Command (stdio) | `name`, `command`, `args` (a list, one argument per item; no empty items), optional `timeout` in seconds. |
| Command with a token | A command entry with `token` or `token_url`. The token is sent as the first line of the command's input. |

- Names may use letters, digits, `_` and `-`.
- Token URLs are fetched in parallel with a 10-second limit in total. If one fails or returns nothing, that server is added without a token and the log names the URL.
- Commands run inside the add-on. Available: `socat`, `bash`, `curl`, `git`, `ha`. Node.js and npm are **not** installed, so `npx` commands will not run.
- An invalid entry is skipped with a warning; the other entries still apply.
- A `token` pasted into `mcp_servers` is visible in the Configuration tab. Use `token_url` instead.
- Tokens are not written to the config file. The config refers to them as `$MCP_TOKEN_<name>` (`-` in the name becomes `_`). Two names that map to the same variable (for example `a-b` and `a_b`) clash; the later one is skipped.

### Central config

`crush_config_url` points at a Crush config file that several machines can share. It is fetched at every start.

**The file is a shell script that runs as root in the add-on. Always pin its hash and keep keys out of it.**

1. Compute the hash: `sha256sum crushrc.template`.
2. Put the 64-character result in `crush_config_sha256`.
3. Update `crush_config_sha256` every time you change the file.

The fetched file is used only if:

- the URL starts with `https://` (or `http://` with `crush_config_allow_http` on),
- its SHA-256 matches `crush_config_sha256`,
- it is 1 MB or less, contains `provider add`, `model add`, `model large` or `model small` lines, and passes `bash -n`.

Otherwise the last good config is kept and the log says why.

The add-on does not edit a fetched config. It exports these variables for the script to use:

| Variable | Contents |
|---|---|
| `LOCAL_OLLAMA_URL` | The `local_ollama_url` option. Add the provider yourself: `provider add ollama-local --type ollama --base-url "$LOCAL_OLLAMA_URL" --discover-models true` |
| `MCP_TOKEN_<name>` | One per `mcp_servers` entry that has a token. |
| `HA_URL`, `HA_TOKEN`, `SUPERVISOR_TOKEN` | Home Assistant and Supervisor API access. |
| `OLLAMA_API_KEY` | Only with `provider: third_party` (holds that service's key). Otherwise the script must read the Ollama key itself from `/data/options.json` (`.ollama_api_key`) or `$HOME/.config/crush/ollama.env`, as the built-in config does. |

- To enable model discovery in a central config, add `--discover-models true` to its `provider add` lines.
- Optional version check: if the file contains `# config-version: N` and the same folder serves a `config.version` file, the log reports whether your copy is current.

### Environment variables and the env file

Options can also be set as environment variables. Precedence: container environment, then the env file, then the Configuration tab.

| Variable | Option |
|---|---|
| `OLLAMA_API_KEY` | `ollama_api_key` |
| `OLLAMA_KEY_URL` | `ollama_key_url` |
| `LOCAL_OLLAMA_URL` | `local_ollama_url` |
| `THIRD_PARTY_BASE_URL`, `THIRD_PARTY_API_KEY` | `third_party_base_url`, `third_party_api_key` |
| `DISTI_TOKEN` | `disti_token` |
| `CRUSH_LARGE_MODEL`, `CRUSH_SMALL_MODEL`, `CRUSH_DEEP_MODEL` | the three model slots |
| `CRUSH_REASONING_EFFORT` | `crush_reasoning_effort` |
| `CRUSH_DISCOVER_MODELS` | `crush_discover_models` |
| `CRUSH_OSC52_AUTOCOPY` | `osc52_autocopy` |
| `CRUSH_CONFIG_URL`, `CRUSH_CONFIG_SHA256`, `CRUSH_CONFIG_ALLOW_HTTP` | `crush_config_url`, `crush_config_sha256`, `crush_config_allow_http` |
| `CRUSH_UPDATE_VERSION`, `CRUSH_UPDATE_SHA256` | `crush_update_version`, `crush_update_sha256` |
| `MCP_SERVERS` | `mcp_servers` |

The env file is `/config/crushdata/env`, one `NAME=value` per line, read at every start.

- Accepted names: those in the table above, `MCP_TOKEN_*`, `THIRD_PARTY_*` and `CRUSH_*`. Other names (for example `PATH`) are skipped with a warning.
- Values may contain letters, digits and `_ . / : @ + % = , ~ ? -`. Wrap a value with spaces in double quotes. Wrap JSON (such as `MCP_SERVERS`) in single quotes, with no `'` inside.
- Invalid lines are skipped and logged without their value. Nothing in the file is run as a command.

### Home Assistant access

`HA_URL` and `HA_TOKEN` are set in the terminal, and the `ha` command uses them. Ask Crush, or run:

```bash
ha core logs 2>&1 | tail -50
ha core stats
curl -s -H "Authorization: Bearer $HA_TOKEN" "$HA_URL/api/states/<entity_id>" | jq '.state'
```

`HA_URL` is `http://supervisor/core`, which works only inside add-ons. Long-lived tokens from your profile page do not work there.

The add-on has the Supervisor **manager** role. These calls are refused:

| Call | Result |
|---|---|
| `/hassio/...` or `/api/hassio/...` | 403 |
| `supervisor.*` or `hassio.*` WebSocket commands | `unauthorized`; use the `ha` command or REST instead |
| Admin-only endpoints | 403 |
| Docker socket | not available |

At each start the log prints `OK` or `DENIED <code>` for the Supervisor and Core checks. The add-on writes `/config/crushdata/CRUSH.md` with these limits for Crush. The block between the `hasscrush-limits` markers is rewritten on every start; text you add outside it is kept.

### Copy and paste

- **Select text:** hold **Shift** (Option on a Mac) while dragging; the selection is copied on release. Or set `terminal_mouse` to `false`.
- **Copy from Crush or tmux:** text copied inside Crush, or in tmux copy mode (scroll with the wheel; `Enter` or `y` copies), goes to your browser clipboard. By default a notice with a **Copy** button appears first. Set `osc52_autocopy` to `true` to copy silently; note that any program that prints the right escape sequence (for example a file you `cat`) can then replace your clipboard.
- **Touch bar Copy:** copies the selection, or opens a box with the visible screen if nothing is selected.
- **Paste:** Ctrl+V or Cmd+V, or the bar's **Paste**. Over plain `http://`, the bar opens a paste box instead.
- **Older output:** scroll with the mouse wheel to enter tmux copy mode.

Silent copying requires the page to be served over HTTPS or from `localhost`.

### Files

| Path | Contents |
|---|---|
| `/config/crushdata/config/crush/crushrc` | Crush config. |
| `/config/crushdata/config/crush/ollama.env` | Saved Ollama key. |
| `/config/crushdata/CRUSH.md` | Standing instructions for Crush. |
| `/config/crushdata/data/` | Crush session data. |
| `/config/crushdata/env` | Optional env file. |
| `/config/crushdata/tmux.conf` | Your own tmux settings, loaded last. |

`/config` is the add-on's private folder. Home Assistant shows it as `/addon_configs/<id>_charm-crush` (for example in the File editor or Samba add-ons). It is included in Home Assistant backups.

## Security

- The terminal is a root shell inside the add-on, reachable only through Home Assistant ingress. Your Home Assistant login is what protects it. Do not expose the add-on's port by other means.
- Crush has a manager-level Home Assistant token and any MCP tokens in its environment. Anything Crush runs can read them. Only give it prompts, web pages and files you trust.
- The add-on can read and write your Home Assistant config folder, `/share` and `/media`, and read `/ssl` and `/backup`, including secrets and backups.
- Always set `crush_config_sha256` and `crush_update_sha256` to hashes you have checked yourself.
- Keys are stored under `/config/crushdata/`, so they are in Home Assistant backups. Protect your backups and rotate any key that leaks.
- Prefer `token_url` over `token` in `mcp_servers`, since `mcp_servers` is visible in the Configuration tab.
- The add-on runs with an AppArmor profile, without full access, Docker access or host networking. Crush's own permission modes (`-y`, `-yy`, or the mode switch in the app) do not change this. If a task needs more access, turn off **Protection mode** for this add-on.

## Updating

- **Add-on:** when a new version appears in **Settings → Add-ons → HASSCrush**, click **Update**. Your settings and files under `/config/crushdata/` are kept.
- **Crush only:** see [Crush updates](#crush-updates).
- **Model list:** restart the add-on.

Release notes are in the add-on's **Changelog** tab.

## Troubleshooting

| Symptom | Fix |
|---|---|
| "Choose a model" screen | No key was found. Set `ollama_api_key` (or the third-party options), or check `crush_config_url`. Check the log for `[addon]` lines. |
| `Unauthorized` in Crush | The key is wrong or expired. Update it and restart. |
| Model chosen in the Configuration tab is not used | A `CRUSH_*_MODEL` line in `/config/crushdata/env` overrides it. Delete the line and restart. |
| `local_ollama_url` set, but no local models | Use the form `http://<ollama-host>:11434/v1` and check the server is reachable. With `crush_config_url`, add the `provider add ollama-local` line to that file. |
| A model is missing from the picker | Turn on `crush_discover_models` (or add `--discover-models true` to a central config's provider lines) and restart. |
| Log: `has lines that were SKIPPED` | A line in the env file has a name or value that is not accepted. See [the env file rules](#environment-variables-and-the-env-file). |
| Log: `central config NOT fetched` or `HASH MISMATCH` | Use an `https://` URL, set `crush_config_sha256`, or update it to the file's new hash. |
| Log: `could not be remapped safely` | Fix the `provider add ollama-cloud` line in the config so it has exactly one `--base-url`. |
| Log: `auto_update_crush is on but ... missing` | Set `crush_update_version` and `crush_update_sha256`, or turn `auto_update_crush` off. |
| Log: `data migrated` | Files from `/homeassistant/.crushdata/` were copied to `/config/crushdata/`. Check them, then delete the old folder. |
| Log: `mcp_servers ... skipped` | Fix the entry named in the log. |
| `401` from an MCP tool | Fix that entry's `token` or `token_url`. |
| `ha` command fails | Run `curl -s $HA_URL/api/ -H "Authorization: Bearer $HA_TOKEN"`. If the start-up log says `token DENIED` or `SUPERVISOR_TOKEN missing`, update or reinstall the add-on. |
| Cannot select text | Hold Shift (Option on a Mac) while dragging, or set `terminal_mouse` to `false`. |
| `Clipboard initialization failed` in Crush's log | Expected; the web terminal handles copy and paste. |
| Slow answers | Models run on your provider or Ollama server, not in the add-on. Check that host. |

## A note on AI assistance

Parts of this project — code, configuration, and documentation — were written with the help of generative AI. Everything in here was reviewed, tested, and corrected by a human before being committed; nothing was accepted on the model's say-so.

## License

BSD 2-Clause — see [LICENSE](LICENSE).
