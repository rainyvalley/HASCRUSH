# Changelog

All notable changes to the HASSCrush (Charm Crush) Home Assistant add-on will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.120] - 2026-12-31

### Build

- Automatic version bump for build `439e03d`.

## [1.0.119] - 2026-12-28

### Build

- Automatic version bump for build `7b14eb9`.
- crush 1.1.0 -> 1.2.1

## [1.0.118] - 2026-12-21

### Build

- Automatic version bump for build `bcb0bb0`.
- crush 1.0.0 -> 1.1.0;ha CLI 6.1.1 -> 6.2.0

## [1.0.117] - 2026-12-16

### Changed
- **Default model is now `ollama-cloud/deepseek-v4.1-flash:1214`** for the
  Daily, Helper and Deep slots on new installs. Existing installs keep the slot
  saved in their Configuration tab; select `:1214` there to switch. The `:1017`
  build stays on the picklists, so a slot saved by an earlier version keeps
  resolving.

## [1.0.116] - 2026-12-14

### Build

- Automatic version bump for build `d219362`.
- crush 0.105.0 -> 1.0.0

## [1.0.115] - 2026-12-08

### Changed
- **Model settings are no longer written on first start.** Earlier versions
  appended `CRUSH_LARGE_MODEL`, `CRUSH_SMALL_MODEL` and `CRUSH_DEEP_MODEL` to
  `/config/crushdata/env`, and those values then overrode the Configuration
  tab on every later start. The add-on now uses the Configuration tab. Set
  those variables in the env file or the environment only when you want them
  to take precedence. If an earlier version wrote the lines, delete them to
  return to the Configuration tab.

## [1.0.114] - 2026-12-07

### Build

- Automatic version bump for build `7426204`.
- crush 0.104.0 -> 0.105.0;ha CLI 6.0.0 -> 6.1.1

## [1.0.113] - 2026-12-06

### Security
- **An `@` in a query or fragment can no longer reach the start-up log.** URL
  redaction took the last `@` anywhere in the URL as the user-info separator,
  so `?to=a@b` printed `b` as the host and `?redirect=x@y` printed `y` - query
  content (often a token or an address) was logged. An `@` after the first
  `?`/`#` now hides the whole authority, keeping only the `?<hidden>` marker.
- **An incomplete one-time import no longer leaves the shared folder as a live
  import source.** A shadowed or failed migration used to write no marker, so
  the next start re-read `/homeassistant/.crushdata`; another add-on (which can
  write that shared folder) could plant an `env` or `crushrc` there between
  starts and have it sourced or executed as root. The attempt is now recorded
  as spent, so only a deliberate operator re-run (delete the marker) reads the
  legacy tree again.

### Fixed
- **A token URL that returns an error page is no longer used as the MCP
  token.** The fetch accepted any body - including a `301`/`302` page or an
  HTML error - as the bearer because the pipeline reported `head`'s status.
  It now checks curl's exit code and the HTTP status (2xx only), logs one
  warning with the redacted URL and the failure class, and adds the server
  without a token. A prefetch failure is marked separately, so it cannot turn
  into an authoritative empty token either.
- **A failed Ollama key refresh is reported as a failure.** A fetch error or a
  response without a key line used to be logged as "using existing persisted
  ollama key". The log now names the redacted URL, the failure class (curl
  exit code or missing key line) and whether the persisted key is still in
  use; the response body is never printed.
- **`working_directory` no longer accepts the read-only `/ssl` and `/backup`
  mounts.** Crush creates its database under the start folder, which fails
  there; the start folder falls back to `/homeassistant`. Reading those mounts
  from the terminal still works.
- **A local Ollama URL set with a central config no longer fails silently.**
  A central `crush_config_url` template receives the URL as
  `$LOCAL_OLLAMA_URL` but not the add-on's own `ollama-local` provider line.
  The log now warns when the applied config has no such line, and the docs
  show the line to add.
- **A config host that black-holes connections no longer stalls every start.**
  The central crushrc fetch is now a single attempt bounded by
  `--connect-timeout 3 --max-time 10`. `--max-time` is per attempt and a
  timeout is retried, so `--retry 2` kept the boot waiting about 24 s more
  before the last-good branch kept the existing crushrc anyway.
- **The one-time data import refuses symlinks, FIFOs and device nodes.** The
  copy verification only looked at regular files, so `cp -a` could import a
  symlinked crushrc/env (later read or executed as root) or a FIFO (which
  blocks start-up) and still write the "migrated" marker. Any such entry now
  makes the import incomplete: the copy is removed, the attempt is recorded as
  spent (so a path planted in the shared folder later is never imported), and
  the log names the entry and how to retry deliberately. A symlink to a
  directory is detected too (`-L` is tested before `-d`).
- **A symlink or FIFO already sitting in the persisted folder is removed
  before it is used.** This covers installs migrated by an older build and a
  `/config` written by another add-on; plain files and directories are kept.
- **An `OLLAMA_API_KEY` served with a trailing CR is stored and exported
  cleanly.** A key endpoint behind a CRLF proxy put the CR into the persisted
  value, which Go's `net/http` rejects as a header value - and the
  equality check did not notice, so it was never repaired.
- **A malformed provider line no longer aborts start-up with no log line.**
  The `provider_reset` call at start-up runs in a condition context now, so a
  bad line leaves the crushrc unchanged, logs an explicit error, and the rest
  of the start-up (ttyd, socat) still runs.
- **An env file saved with CRLF line endings or a UTF-8 BOM is read
  correctly.** Both are common when `/config` is edited over Samba or in a
  Windows editor; the stray bytes used to fail the value grammar and silently
  drop every line (API keys included).
- **The real environment now wins over the env file, as documented.** Sourcing
  every kept line used to overwrite an exported value with the stale file one;
  a file line whose name is already set is skipped and reported on stderr.
- **The one-time default-model block no longer fuses onto the env file's last
  line.** An env file without a final newline had the block's first comment
  joined to the last `KEY=VALUE`, which the grammar then rejected.
- **A data migration that would not overwrite a shadowing file no longer
  reports success.** `cp -n` exits 0 while skipping an existing destination, so
  the "migrated" notice and marker used to be written even though the old copy
  was not imported. The copy is now verified and an incomplete start is logged;
  the one-time import is recorded as spent, and retrying is a deliberate step
  after the operator reconciles the listed files.
- **A same-release restart no longer re-downloads the pinned update.** The
  built-version baseline is rewritten after a successful update, so the next
  boot's version check sees it as current.
- **The theme colours actually reach ttyd.** `-t` values are JSON-parsed and
  the client only merges an Object; the old `background=#...` string was
  dropped, so the terminal kept ttyd's default palette.
- **Both fallback model registrations set an output limit.** Without
  `--default-max-tokens` a selected slot failed session title generation with
  "max_tokens must be positive, got: 0".

### Changed
- **The central-config docs list exactly what the template receives.**
  `LOCAL_OLLAMA_URL`, `MCP_TOKEN_<name>` and the `HA_*` variables are
  exported; `OLLAMA_API_KEY` is exported only in `third_party` mode. A
  template that needs the cloud key must resolve it from `/data/options.json`
  or `$HOME/.config/crush/ollama.env`, as the built-in config does.
- **The `CRUSH.md` docs no longer say your edits are kept verbatim.** The
  guarded block between the limit markers is regenerated every start; text
  outside it is yours and is kept.
- **The automatic version-bump workflow now re-runs CI after its push.** A
  commit pushed with the workflow token starts no workflow, so the bump is
  validated explicitly instead of shipping untested.

## [1.0.112] - 2026-12-05

### Security
- **A `?` or `#` in a password can no longer reach the start-up log.** URL
  redaction now removes the `user:password@` part before cutting the query
  string, so credentials are hidden whatever characters they contain.

### Fixed
- **A token-gated stdio MCP server now receives its token.** The generated
  `sh -c` wrapper writes the token to the relay's input as the first line and
  then relays Crush's requests through it; it used to print the token into
  Crush's response stream instead, so the gated relay started without its
  token and the first response frame was corrupted.

## [1.0.111] - 2026-11-30

### Security
- **A password containing `/` in a config or key URL can no longer reach the
  start-up log.** The log redaction used to cut the user info at the first
  slash, printing the rest of the password; it now removes everything up to
  the last `@` of the URL.
- **The one-time import of a pre-1.0.51 `/homeassistant/.crushdata/` is
  decided on the first start only.** If that folder did not exist then, a
  copy created later is never imported - that shared folder is writable by
  other add-ons. Users who still have the old folder get the same copy on
  their next start, then it is no longer read.
- **A third-party key is only activated after the Crush config has been
  rewritten and verified.** The provider remap now replaces the `--base-url`
  value structurally (whatever its quoting) and checks that the resulting
  line names exactly your configured URL. If that cannot be done safely, it
  logs an ERROR, leaves the file untouched and does not export the key, so a
  malformed or hand-edited config can no longer send it to the old host.
- **`disti_token` is removed from the environment after the token fetches.**
  The ttyd session used to inherit it for its whole lifetime.
- **The guardrails block in `CRUSH.md` is rewritten on every start.** A file
  that still had the two limit comments around an empty or edited block was
  treated as already protected; the fixed text is now written unconditionally
  between the markers.
- **The reasoning-effort flag is applied by line**, so a `#` comment or an
  `&` on the affected `model large` line no longer stops the rewrite or mangles
  the line.

### Changed
- **The model picklists now match what the built-in config registers.** The
  single list in `.github/model-picklist.txt` is checked against the schema,
  the defaults, the third-party warning and the fallback Crush config; the
  missing `ollama-cloud/kimi-k3` entry is now registered, so selecting it
  works with model discovery off.
- **`nodejs` and `npm` are no longer installed.** Nothing in the add-on or
  the documentation used them. A `stdio` MCP entry that starts with `npx` will
  not run; command entries using `socat`, `bash` or `curl` are unaffected.
- **MCP token URLs are fetched in parallel, with one 10-second budget for all
  of them.** Starts with several token servers no longer wait ten seconds per
  URL.
- **The central config-version check runs in the background.** It no longer
  delays start-up by up to five seconds; its log line can appear just after
  the start-up banner.
- **`README.md` is generated from `charm-crush/DOCS.md`** and CI fails when it
  is stale. The version-line parser is shared by the bump script and the
  changelog gate (quotes are optional in both). CI also verifies hadolint and
  actionlint against hashes committed in `.github/checksums.txt` instead of a
  checksum file from the same release, parses `build.yaml` with a YAML parser
  that fails instead of falling back, scans for common provider key formats,
  and opens a real connection to the ingress gate from a helper container.

### Fixed
- **A failed rewrite of the Crush config can no longer leave it empty or
  partial.** The rewritten file is staged next to the real one and renamed
  into place; on failure the original is kept and a warning is logged.
  Temporary files are always removed.
- **An MCP entry whose continuation line ends in a backslash followed by
  spaces is now removed in full** instead of leaving orphaned lines.
- **A central config file is only accepted when it actually defines
  providers or models** - merely mentioning `crushrc` used to be enough.
- **The third-party provider warning now also covers the deep model slot**
  and names all three `*_model_custom` options.
- **Copy on the touch bar reads only the visible screen** instead of the
  whole scrollback, so it stays responsive in long sessions.
- **A token name is claimed only after a stdio entry passes validation.** An
  invalid entry used to reserve its token variable, so a later valid entry
  with the same name was silently skipped.

## [1.0.110] - 2026-11-30

### Build

- Automatic version bump for build `3edb325`.
- crush 0.102.0 -> 0.104.0

## [1.0.109] - 2026-11-23

### Build

- Automatic version bump for build `d94d245`.
- crush 0.101.0 -> 0.102.0

## [1.0.108] - 2026-11-16

### Build

- Automatic version bump for build `bbfe41c`.
- crush 0.100.0 -> 0.101.0;ha CLI 5.6.0 -> 6.0.0

## [1.0.107] - 2026-11-12

### Security
- **A mistyped key in the env file can no longer appear in the start-up log.**
  A line that is not a normal `NAME=value` used to be reported with everything
  before its first `=`, so a key pasted on its own with base64 padding (or a
  token with trailing text) put most of that key in the add-on log as if it
  were a variable name. Such a line is now reported by length only unless its
  name is one this add-on documents (`CRUSH_*`, `MCP_TOKEN_*`, ...) or a shell
  name the warning exists to catch (`PATH`, `LD_PRELOAD`, ...); a pasted key is
  never one of those. Nothing from the env file is executed in either case.

## [1.0.106] - 2026-11-09

### Fixed
- **Shift+Tab (and Esc/Del) did nothing on the touch bar.** The bar hands
  xterm.js synthetic key events, and xterm 5.x reads `event.keyCode`; a
  synthetic event without one has keyCode 0 and is silently ignored. The bar
  now sets keyCode (and defines it on the event too, for browsers that ignore
  the non-standard init field), so Esc, Del and Shift+Tab reach the terminal
  again.
- **Shift+Tab fires on the first Tab tap.** A latched Tab used to need a
  second tap to send; with Shift latched, the first Tab tap now sends
  Shift+Tab straight away - the key Crush listens for to cycle its modes
  (normal / YOLO / sysadmin).

## [1.0.105] - 2026-11-09

### Added
- **Shift key on the touch bar.** It latches like Ctrl/Alt/Tab: the next
  plain key is upper-cased (or shifted to its symbol), arrow/function/tilde
  keys get the Shift modifier (`CSI 1;2…`), and Shift plus the Tab key sends
  Shift+Tab. Tap it again to clear it.

### Changed
- **The touch bar stays on one row and scrolls sideways.** With Shift added
  the keys can be wider than a phone screen; the whole bar now swipes left
  and right instead of wrapping onto a second row, so that row stays with the
  terminal. The scrollbar is hidden, the keys stay centred while they fit,
  and the row starts at the first key once it overflows.

## [1.0.104] - 2026-11-08

### Changed
- **The model picklists no longer offer a local model.** `ollama-local/...`
  entries depended on whatever a particular LAN Ollama server happened to
  serve, so a fresh install was shown a model it could not use. The Daily,
  Helper and Deep picklists now list Ollama Cloud models only, and
  `local_ollama_url` stays empty by default. To use a LAN model, set it in the
  matching **Custom** field (for example `ollama-local/qwen3-vl:4b-instruct`);
  the Custom fields are blank by default and still win over the picklists.
  A configured LAN server's whole catalog still appears in the in-terminal
  picker (Ctrl+L) through model discovery.
- **Upgrading:** if a saved Daily/Helper/Deep option was
  `ollama-local/qwen3-vl:4b-instruct`, move that value to the matching Custom
  field (or pick a cloud model) — the saved value is no longer one of the
  add-on's known options.

## [1.0.103] - 2026-11-07

### Changed
- **Bundled Crush is now 0.100.0** (up from 0.99.0). It can run a team of
  background subagents (message them, or move one to another model mid-run),
  adds a Sysadmin mode, lets you make the dangerous-command list your own with
  `permissions safe` / `permissions block`, and asks for PGP and SSH
  passphrases inside Crush. The generated config was re-checked against
  0.100.0: `provider add --type openai-compat`, `--can-reason`,
  `--reasoning-effort`, `--discover-models` and `mcp add` all still load.
  The docs now state what its Yolo/Sysadmin modes do and do not relax: they
  skip Crush's own prompts and block list, not the container boundary.
- ttyd **1.7.7**, the Home Assistant CLI **5.6.0** and the Alpine **3.21** base
  images were re-checked upstream and are still the current releases, so no
  other pinned version moved.

### Fixed
- The documentation had the option precedence backwards (the real container
  environment wins over the env file, not the other way round).
- The `crush_update_version` examples named `0.98.0`, which is older than the
  Crush built into this release and would therefore be ignored.
- A `crush_large_model_custom` example named `ollama-local/qwen3:14b`, a LAN
  model tag that no longer exists; it now points at
  `ollama-local/qwen3-vl:4b-instruct`.

## [1.0.102] - 2026-11-04

### Build

- Automatic version bump for build `99f2d25`.
- Comments corrected against the code.

## [1.0.101] - 2026-11-03

### Changed
- **Every pinned download is refreshed automatically.** A weekly job
  (`update-pins.yml`) moves Crush, ttyd, the Home Assistant CLI (with the
  checksums the build verifies) and the Alpine base images to the latest
  releases, bumps the add-on version in the same commit and re-runs CI.
  Dependabot keeps the GitHub Actions SHAs current.
- The bundled Home Assistant CLI is now **5.6.0** (from 5.2.0), with that
  release's asset digests.

## [1.0.100] - 2026-11-03

### Changed
- **Bundled Crush is now 0.99.0** (up from 0.97.1). Hooks can act on a whole
  run (turns, sessions, permissions) and after a tool returns; provider and
  model config moved to Catwalk v3, which migrates existing entries
  automatically — the generated crushrc was re-checked against 0.99.0, where
  `--type openai-compat`, `--can-reason` and `--reasoning-effort` still load.

## [1.0.99] - 2026-11-03

### Changed
- **New builds bump the add-on version automatically**, so Home Assistant
  offers the update without anyone editing `config.yaml` by hand.
- The `ollama-cloud/deepseek-v4.1-flash:1017` entry is in the Daily, Helper and
  Deep picklists (it has been the default since 1.0.52); install this version
  and it appears in the Configuration tab.

## [1.0.53] - 2026-11-03

### Changed
- **The one-time move to `ollama-cloud/deepseek-v4.1-flash:1017` is now saved in
  the add-on's env file.** On the first start after updating, the add-on writes
  `CRUSH_LARGE_MODEL`, `CRUSH_SMALL_MODEL` and `CRUSH_DEEP_MODEL` to
  `/config/crushdata/env` (once, then never again). Those defaults outrank the
  Configuration tab, so the new model stays across restarts instead of
  reverting to the saved option. Edit or remove those three lines to choose
  something else; a `CRUSH_*` value you already set is never touched. This
  replaces the 1.0.52 release-on-change logic, which relied on the Supervisor's
  rewritten `options.json` snapshot.

## [1.0.52] - 2026-11-03

### Changed
- **Default model is now `ollama-cloud/deepseek-v4.1-flash:1017`** for the
  Daily, Helper and Deep slots. The untagged `deepseek-v4.1-flash` stays on the
  picklists as an alternative.
- **Existing installs are moved to the new default once, even when a different
  model was saved in the add-on options.** The add-on records what the saved
  slots said when the override was applied and keeps forcing the new default
  while they still say that; changing a slot in the Home Assistant UI
  afterwards releases the override for that slot, so a later choice sticks.
  Slots supplied through `CRUSH_*` environment variables are never overridden,
  and `provider: third_party` is left alone (the add-on already warns there).

## [1.0.51] - 2026-10-23

### Fixed
- **`local_ollama_url` now works.** The option was never read, so the `ollama-local` provider and the local vision model were never added. It is read, checked and used. An invalid URL is ignored with a log line.
- **Turning `crush_discover_models` back on now works** after it was turned off (the saved config kept `false`).
- **Command (stdio) MCP arguments with a space or an empty value** no longer break the generated config line. Each argument is quoted; an empty argument skips the entry with a warning.
- **A bad `mcp_servers` entry no longer deletes the server's existing line.** The old line is replaced only when the new entry is valid.
- **`crush_reasoning_effort` now changes only the main model.** It used to change the helper model too.
- The container health check could not notice a dead terminal gate (it matched its own command line). It now checks the gate process.
- A warning is logged when `provider` is `third_party` and a model slot still names a default Ollama model.
- `auth_api` was removed (not used). The build now fails on an unknown CPU architecture instead of fetching an x86 ttyd.
- Model ids from the options must be one word (letters, digits and `. _ : / @ + -`). An id containing a space is ignored with a warning.

### Security
- **Your data moved to the add-on's private folder.** The Crush config, env file, tmux.conf, keys, CRUSH.md and session data now live in `/config/crushdata/` instead of `/homeassistant/.crushdata/`, which other add-ons can write. The first start copies the old folder over, leaves the old copy in place, and logs `data migrated`. Delete the old copy when you are happy.
- **`crush_config_url` now needs `crush_config_sha256`.** The fetched config is a script that runs as root, so it is used only if its SHA-256 matches. `http://` URLs are refused unless you turn on `crush_config_allow_http`. On any failure the last good config is kept. **If you use a central config, set the hash after updating** or the add-on keeps using its saved config.
- **Auto-update is pinned.** `auto_update_crush` installs only the release in `crush_update_version` whose download matches `crush_update_sha256`, and never a version that is not newer than the built-in one. It no longer asks GitHub for the latest release.
- **`osc52_autocopy` (default off).** Copying from Crush or tmux now shows a notice with a Copy button instead of changing your clipboard silently. Turn the option on for the old behaviour.
- **The env file only reads known names.** `PATH`, `LD_PRELOAD`, `BASH_ENV` and other names are skipped and logged by name. Values may now contain `= , ~ ?`, spaces inside double quotes, and single-quoted JSON (for `MCP_SERVERS`). A rejected line without `=` is no longer printed.
- Downloads can no longer be redirected from `https://` to `http://`, and follow at most 2 redirects. Fetches that send `disti_token` do not follow redirects, so the token cannot be sent to another host.
- Log lines no longer show a URL's `user:password@` or `?query` part.
- `third_party_base_url` over plain `http://` now logs a warning.
- `ollama_api_key`, `third_party_api_key` and `disti_token` are hidden in the Configuration form.

### Changed
- The documentation was rewritten, and statements that did not match the add-on were corrected (the deep model is a picker entry, not a slot; `/config` is the add-on's own folder; the Docker command is installed but has no socket).
- The add-on description no longer uses marketing wording.

## [1.0.50] - 2026-10-19

### Fixed
- **Copying text out of the web terminal now works.** ttyd's browser client ignores the OSC 52 clipboard sequence that tmux and Crush send when you copy, so the text was silently dropped. The add-on's page now turns OSC 52 into a real clipboard write, copies a Shift+drag (Option+drag on a Mac) selection on mouse release, and, when the browser refuses a write (plain `http://`, no permission), shows a small "Copy" notice or a selectable text box instead.
- Option+drag now forces text selection on macOS (it was Shift-only, which does nothing on a Mac).
- tmux is told explicitly to forward clipboard sequences (`set-clipboard on`, OSC 52 terminal feature).

### Added
- **`terminal_mouse` option** (default `true`). Set to `false` to make a plain mouse drag select text; the wheel and clicks then stop acting inside Crush.
- **Copy button** on the touch bar: copies the selection, or opens a selectable box with the visible screen.
- A "Copy and paste" section in the documentation.

### Changed
- The clipboard helpers load even when `touch_bar` is off (the page is always served through the add-on's client; the bar itself still follows `touch_bar`).

## [1.0.49] - 2026-10-19

### Fixed
- **`ha core check`, `ha core logs`, `ha core stats` and `ha supervisor logs` work again.** Since 1.0.45 the add-on ran with the default Supervisor role, which refuses those commands with 403 even though the docs and the agent's `CRUSH.md` tell Crush to use them. The add-on now declares `hassio_role: manager` (not admin). Reinstall or update the add-on so the Supervisor applies the new role.

### Changed
- Documentation rewritten to describe what the add-on does today and how to set it up; the store-rating and Supervisor-token sections were removed.
- Startup self-check no longer mentions the role in its OK line.

## [1.0.48] - 2026-10-19

### Fixed
- **AppArmor signal/ptrace peer rules match the real profile name.** The
  Supervisor renames the profile to the add-on slug (repository-hash prefix,
  e.g. `a1b2c3d4_charm-crush`), so `peer=charm-crush*` never matched; now
  `peer=*charm-crush`.
- **Central crushrc install is truly atomic:** staged in the destination
  directory before the rename (the old `/tmp` move was a cross-filesystem
  copy).
- Supervisor self-check log said "manager role"; the add-on uses the default
  role, so it now says so.
- shellcheck SC1007 in the lib.sh sourcing line.

## [1.0.47] - 2026-10-19

### Fixed
- **Third-party provider no longer overwrites the saved Ollama key.** With
  `provider: third_party`, the third-party API key was written into the
  persisted `ollama.env` as `OLLAMA_API_KEY`, so switching back to Ollama used
  the wrong key. The persisted Ollama key is now left alone.
- **The built-in crushrc keeps `=` characters** when reading a key from
  `ollama.env` (new installs).

### Changed
- **Faster start when the Supervisor is slow.** The two startup API
  self-check probes now run side by side instead of one after the other
  (worst case 5 s instead of 10 s); the log output is unchanged.
- Image build polls for ttyd's client page every 0.2 s instead of every
  second, shaving up to a second off the build.
- Housekeeping only, no behaviour change: the Model Options-tab text no
  longer mentions the touch bar's removed `Model` key, and stale source
  comments were dropped.

## [1.0.46] - 2026-10-18

### Changed
- **The touch bar only appears on touch devices.** A desktop browser (fine
  primary pointer) no longer gets the key row at all: no bar, no space
  reserved, the terminal uses the full window.
- **The `Model` key was removed** from the touch bar (crush's model picker
  did not open reliably from it). Use `/` → *models* in the TUI, or the
  `Ctrl+L` binding.

## [1.0.45] - 2026-10-18

### Security
- **Store security rating raised to 8/8.** Two changes: the add-on no longer
  asks for the Supervisor `manager` role (default role only, so it can call
  the Core API and `/supervisor/info` but cannot manage add-ons, backups, the
  host or the OS), and it now ships its own AppArmor profile (`apparmor.txt`)
  that confines kernel-facing surfaces while leaving the terminal workload
  inside the container free. `full_access`/Docker access/host networking stay
  off as before.
- **The agent's guardrails were updated to match**: the "Hard Limits" block it
  reads at startup now lists Supervisor-side management as denied by design and
  points at Core-only `ha` commands as the alternative.

## [1.0.44] - 2026-10-18

### Changed
- **The touch-bar offset is chosen per platform automatically.** Left at `0`,
  the bar now trims 40px on iOS/iPadOS (where the browser over-reports the
  keyboard height) and nothing on Android/desktop. Entering any non-zero
  value still overrides that outright, so quirky devices can be corrected the
  same way as before. Existing installs keep their saved value.
- README and DOCS are now the same document again (the Documentation tab had
  drifted: model picklists, custom model overrides, touch bar, debug option).

## [1.0.43] - 2026-10-18

### Changed
- **`Touch Bar Offset` now defaults to -40**, a value tuned on iOS/iPadOS
  where the browser over-reports the keyboard height by a small amount.
  Android and desktop setups usually want 0; existing installs keep whatever
  value they have already saved.

## [1.0.42] - 2026-10-18

### Fixed
- **No more dark strip under the keys.** The bar reserved the browser's
  safe-area inset below the key row; on phones where that inset is large it
  showed as a black band between the keys and the on-screen keyboard. The
  keys now sit directly on the keyboard, and `Touch Bar Offset` can go back
  to 0.

## [1.0.41] - 2026-10-18

### Added
- **`Touch Bar Debug` option.** Draws a one-line diagnostic above the touch
  bar with the raw numbers behind its keyboard lift (window height, visual
  viewport, own/ancestor coverage, resting baseline, offset, final shift), so
  a phone that reports its keyboard inset incorrectly can be diagnosed from a
  screenshot. Off by default.

## [1.0.40] - 2026-10-18

### Changed
- **Model options are picklists instead of text fields.** The daily, helper
  and deep slots now offer a dropdown of the models this release knows
  (DeepSeek V4.1 Flash, GLM 5.3 / 5.3 Flash, Kimi K3, Gemma 4 31B, the local
  Qwen3-VL vision model). For anything else - LAN Ollama tags or other
  catalog ids - use the new `Custom ... Model` field, which wins when set.
  **Upgrading with a hand-typed model id:** move it into the matching custom
  field, otherwise the slot falls back to the dropdown default.

### Added
- **Model key on the touch bar.** It opens crush's own model picker (Ctrl+L),
  which lists every model discovered from your providers - the live list,
  refreshed whenever the add-on restarts.

## [1.0.39] - 2026-10-18

### Fixed
- **The touch bar sits on the keyboard again.** The keyboard lift combined
  the page's own viewport change and the panel frame's measurement, which
  double-counted on phones where both move, leaving a dead band below the
  keys. It now takes the larger single measurement and subtracts whatever is
  already covered at rest.

### Added
- **`Touch Bar Offset` option (pixels, -400..400).** For phones/browsers that
  report the keyboard height imprecisely: set a negative value (e.g. -260) to
  lower the bar when a dark band stays under the keys, positive to lift it
  when the keys hide behind the keyboard. Applies on add-on restart.

## [1.0.38] - 2026-10-18

### Changed
- **The touch bar no longer draws a bar.** The full-width dark strip is gone:
  the six keys are now compact floating pills (frosted, rounded, theme-aware)
  and the space around them is click-through, so the terminal stays visible
  right up to the keys. The bar's footprint shrank accordingly.

## [1.0.37] - 2026-10-18

### Fixed
- **The touch bar also follows the keyboard inside the Home Assistant panel.**
  The add-on page runs in a same-origin iframe there, and the keyboard
  shrinks the panel's (parent) viewport rather than the page's own, so the
  bar still stayed behind it in 1.0.36. The bar now measures the parent
  frame chain too (with a light poll for browsers that skip resize events),
  and lifts above the keyboard in the sidebar panel and in a full browser
  tab alike.

## [1.0.36] - 2026-10-18

### Fixed
- **The touch bar now floats above the on-screen keyboard.** The software
  keyboard does not shrink the page, so the bar used to stay behind it; it
  now follows the visible area (and the terminal shrinks to match), keeping
  Ctrl/Alt/Tab/Esc/Del/Paste reachable while typing, and returns to the
  bottom when the keyboard closes.

## [1.0.35] - 2026-10-18

### Added
- **Touch bar for the web terminal**, on by default and toggleable in the
  Options tab (`Touch Bar`). A small bar at the bottom of the terminal page,
  made for phones/tablets: `Ctrl`, `Alt` and `Tab` latch like held keys (the
  next key tapped or typed is composed with them and they then release; tap
  the same key again to release early), while `Esc`, `Del` and `Paste` fire
  immediately. Paste reads the browser clipboard; on a plain-HTTP connection
  it falls back to a paste-into-box dialog. The bar is served by ttyd itself
  (its custom-index feature) over the same connection and ports as before -
  no change to the transport or the ingress gate - and any missing piece
  degrades to the plain terminal with a log line.

## [1.0.34] - 2026-10-13

### Changed
- **DeepSeek V4.1 Flash is the new default model** for the daily, helper and
  deep tiers. The daily and helper slots run it at reasoning effort `high`;
  the deep tier runs the same model at `max` (`crush_reasoning_effort`).
  GLM 5.3 Flash and GLM 5.3 stay registered and selectable in the picker.
- Existing installs keep any model options they have already saved; only
  unset slots pick up the new defaults.

## [1.0.33] - 2026-10-13

### Changed
- **`auto_update_crush` now defaults to off** for new installs. Existing
  installs keep their saved value.

### Security
- **The web terminal is reachable only from the Home Assistant ingress
  address.** ttyd now listens on loopback only, behind a small socat gate that
  accepts just the Supervisor ingress source address. The `X-Hass-Source`
  header check stays as a second layer.

## [1.0.32] - 2026-10-13

### Security
- **The `ha` CLI download is checksum-verified** per architecture when the
  image is built.
- **MCP token collisions are rejected.** Server names such as `a-b` and `a_b`
  map to the same token variable; such entries are now refused instead of
  silently sharing a token.
- **Switching provider no longer risks the wrong host.** The original base URL
  is recorded and restored when the third-party remap is undone, instead of
  assuming ollama.com.

### Changed
- `mcp_servers` entries are parsed in a single pass, with test coverage.

## [1.0.31] - 2026-10-12

### Fixed
- **Hyphenated MCP server names** (for example `home-assistant`) no longer
  abort the boot; their token variable now uses `_` in place of `-`.
- **The deep model is no longer re-appended to the crushrc on every start.**
  Lines already appended by earlier boots stay but stop growing.
- **Third-party provider:** the model slot options (large/small/deep) are now
  remapped along with the config, and the remap is undone on every start. A
  stale third-party host no longer receives the new key after you switch
  provider or change the base URL.
- A third-party boot no longer leaves a stray `crushrcE` backup file in the
  persisted config directory.

### Changed
- Faster boot on small ARM boards: each `mcp_servers` entry is read with one
  `jq` call instead of one per field.

### Removed
- A dead 7681/tcp label in the Network translations (the add-on is
  ingress-only and never declared that port).

## [1.0.30] - 2026-10-10

### Changed
- Internal: pure helper functions moved from `run.sh` into `rootfs/lib.sh`,
  with a bats test suite and extra lint steps in CI. No behaviour change
  intended.

## [1.0.29] - 2026-10-09

### Fixed
- **`crush_discover_models: false` is honoured.** It was previously ignored,
  so model discovery could not be switched off from the Options tab.
- **No spurious warning on a default install.** The empty default of
  `mcp_servers` was parsed as invalid JSON and logged a warning.
- Model-slot and terminal options are read in one pass, so values containing
  newlines or quotes stay intact.
- Delivers the fixes made after 1.0.28 (that version number had already
  shipped without them).

### Changed
- Smaller image: unused packages (`gnupg`, an empty PATH layer) removed.

## [1.0.28] - 2026-10-09

### Fixed
- **A crushrc whose last line has no trailing newline** (as the central
  template does) no longer loses that line when MCP entries are removed or
  repaired, which previously left a dangling `if` and broke Crush at start.
- Indented `mcp add` entries inside `if` blocks are handled correctly, so the
  `ollama` MCP registration is no longer eaten as an orphaned fragment.

## [1.0.27] - 2026-10-09

### Security
- **Stricter file permissions.** Everything under the persisted data
  directory (keys, fetched tokens) is created owner-only (`umask 077`).
- **Safer env file.** Lines with unbalanced trailing quotes or
  comment-substitution payloads (such as `KEY=v#$(cmd)`) are rejected instead
  of being sourced as code.
- MCP token fetches are capped at 64 KB and 10 seconds.
- **Direct access to the terminal port is header-gated.** ttyd requires the
  `X-Hass-Source` header that Home Assistant ingress stamps. This is an origin
  check, not user authentication (see the Documentation tab).

### Changed
- Smaller image (fewer COPY layers); the container healthcheck sends the
  required ingress header.
- MCP and memory docs no longer carry other projects' branding outside
  examples.

## [1.0.26] - 2026-10-06

### Added
- **Model auto-discovery.** New `crush_discover_models` option (default on)
  makes the model picker list every model your configured providers serve
  (ollama.com, a LAN Ollama, a third-party endpoint), not only the
  hand-registered set. Explicitly registered models keep their metadata.
  `CRUSH_DISCOVER_MODELS` overrides it from the environment.

### Changed
- The store listing and headings use the name HASSCrush.
- Documentation cleanups (MCP token wording, translations synced with the
  stdio token gate).

## [1.0.25] - 2026-10-06

### Added
- **Token-gated stdio MCP entries.** `stdio` entries in `mcp_servers`
  (command/args, for example socat relays to an MCP bridge) now accept `token`
  or `token_url`. The token is passed to the command as its first stdin line
  and is referenced via an environment variable, never written into the
  crushrc. A failed token fetch warns and adds the entry ungated.

## [1.0.24] - 2026-10-06

### Added
- **Central config version check.** On every start the add-on compares the
  `# config-version` stamp in the resolved crushrc with the one published by
  the central config source and logs whether it is current, out of sync or
  stale. Informational only; the config is still fetched and applied as
  before.

## [1.0.23] - 2026-10-06

### Added
- **`disti_token` option.** When set, `ollama_key_url` and `mcp_servers`
  `token_url` fetches send it as an `X-Disti-Token` header, for token-gated
  distribution points. It is a download credential only (never an MCP bearer
  token) and is never stored.

## [1.0.22] - 2026-10-06

### Security
- **URL validation.** Config, key and token URLs must be http(s) with a
  strict character set; fetched crushrc content is sanity-checked and capped
  at 1 MB; plain-HTTP fetches log a warning.
- **The env file can no longer run commands.** Only strict `KEY=VALUE` lines
  are loaded.
- **Pinned downloads.** crush and ttyd are verified by sha256 at build time.
- CI now fails on key-looking strings and private IP addresses in tracked
  files.

## [1.0.21] - 2026-10-05

### Changed
- Store and image descriptions are model-agnostic (any Ollama or third-party
  model, optional MCP tie-ins).

## [1.0.20] - 2026-10-05

### Fixed
- **The Supervisor token now reaches startup, the `ha` CLI and Crush
  sessions.** `S6_KEEP_ENV=1` is set so s6 no longer strips the environment,
  and the token is also recovered from its legacy alias and the s6 env dumps.
  The startup log now distinguishes a missing token from a denied one.

## [1.0.19] - 2026-10-04

### Fixed
- **Pasted or editor-wrapped `mcp_servers` values** no longer produce a
  broken crushrc ("unknown flag ..." on every start). All extracted values are
  stripped of CR/LF and the crushrc is re-sanitized after the merge.

## [1.0.18] - 2026-10-04

### Fixed
- The startup repair pass now rejoins tokens that were split mid-word in the
  persisted crushrc and drops orphaned fragments; non-MCP continuations are
  untouched. Rendered `--args` values have CR/LF stripped.

## [1.0.17] - 2026-10-04

### Fixed
- **Self-healing crushrc.** Installs damaged by the pre-1.0.14 delete logic
  (orphaned `--args`/`--timeout` fragments causing "mcp add: unknown flag"
  errors) are repaired automatically on the next start.

## [1.0.16] - 2026-10-03

### Changed
- **`mcp_servers` is the single place to configure MCP servers.** The
  `mem0_mcp_token` and `mem0_mcp_token_url` options are retired; each entry
  carries its own `token` or `token_url`. The documentation gains a complete
  example covering every entry form.

## [1.0.15] - 2026-10-03

### Changed
- **The memory (mem0) MCP server moves into `mcp_servers`.** `mem0_mcp_url`
  is retired and a notice in the add-on log points to the new entry form.
  `mem0_mcp_token` / `mem0_mcp_token_url` keep working as token sources for a
  mem0 entry that sets none of its own.

### Fixed
- More robust MCP entry removal when continuation lines are involved.

## [1.0.14] - 2026-10-03

### Fixed
- **Removing an `mcp_servers` entry deletes all its lines.** Only the first
  line of multi-line entries used to be removed, leaving fragments that broke
  Crush ("mcp add: unknown flag network").
- **stdio `--args`** are rendered in the space form that Crush accepts.

## [1.0.13] - 2026-10-03

### Added
- **`mcp_servers` option.** One JSON array in the Options tab wires any MCP
  server (http entries with `url`/`token`/`token_url`, or stdio entries with
  `command`/`args`/`timeout`) without editing the central template or the
  persisted file. Entries merge by name, are idempotent across restarts, and
  tokens are passed through environment variables rather than stored in
  files. The `MCP_SERVERS` environment variable takes precedence over the
  option.

## [1.0.12] - 2026-10-02

### Added
- **Agent guardrails in CRUSH.md.** A "Hard Limits" block tells the agent that
  keys are pre-wired (never ask the user for one) and lists the expected
  Supervisor denials with safe alternatives. Existing installs get the block
  on next restart without losing their own CRUSH.md edits.

## [1.0.11] - 2026-10-02

### Added
- **Supervisor API self-check.** Each start logs an OK or DENIED line for the
  Supervisor and Core API with the likely cause.
- A "Where the Supervisor API key comes from" section and a denial table in
  the documentation.

## [1.0.10] - 2026-10-01

### Changed
- Bolder boxed "C" sidebar icon.

## [1.0.9] - 2026-10-01

### Changed
- Sidebar icon is now the "C" (`mdi:alpha-c`) instead of a heart.

## [1.0.8] - 2026-10-01

### Fixed
- **Crush failed with "$HOME is not defined".** `HOME`, `USER` and `SHELL` are
  pinned and `S6_KEEP_ENV=1` is set so tmux, bash and crush see a proper
  environment.

## [1.0.7] - 2026-10-01

### Fixed
- **Fallback crushrc never received a key that existed only in the persisted
  `ollama.env`**, which surfaced as a confusing "home is not defined" error.
  Existing fallback configs are migrated on boot.

## [1.0.6] - 2026-10-01

### Changed
- Dropped the custom AppArmor profile; Home Assistant's default profile
  covers the s6 boot correctly.

## [1.0.5] - 2026-10-01

### Fixed
- Startup blocked by AppArmor on files s6 creates under `/run/s6` at boot
  (superseded by 1.0.6).

## [1.0.4] - 2026-10-01

### Fixed
- Startup blocked by AppArmor on s6 binaries copied into `/run/s6` (superseded
  by 1.0.6).

## [1.0.3] - 2026-10-01

### Fixed
- **"can only run as pid 1" / permission-denied at start.** `init: false` so
  s6-overlay runs as pid 1.

## [1.0.2] - 2026-10-01

### Fixed
- AppArmor grants for the s6 symlink chain used at container start
  (superseded by 1.0.6).

## [1.0.1] - 2026-10-01

### Added
- **Provider choice.** New `provider` option: Ollama (default) or a
  third-party OpenAI-compatible API (base URL and key required), which remaps
  the default models onto that endpoint. A LAN Ollama URL can also be set.
- **Model options.** `crush_large_model`, `crush_small_model`,
  `crush_deep_model` and `crush_reasoning_effort` pick the models and effort
  from the Options tab; effort applies to the daily slots only.
- **Env file and env-first precedence.** An optional
  `/homeassistant/.crushdata/env` file (strict `KEY=VALUE` lines); every
  setting resolves real env, then env file, then Options tab, then central
  URL, then the persisted key file.
- A **Documentation tab** (`DOCS.md`), a full README, and new icons.

### Changed
- Renamed to HASSCrush in the store and sidebar.
- Not granting `full_access` / `docker_api`, so the security rating is
  better; Protection mode can be switched off if you truly need host access.
- Builds on the plain Alpine 3.21 base image for both architectures.

### Fixed
- Startup hardening: weird characters in third-party keys, optional LAN
  Ollama lines only written when a URL is set, mem0 line skipped with a
  warning when its token is missing, a missing `/root/.local/share` no longer
  kills startup, and a missing Supervisor token no longer aborts boot.
- The third-party remap only renames the cloud provider (it also renamed the
  local one, orphaning the vision model); `CRUSH.md` is written once so your
  edits survive restarts.

## [1.0.0] - 2026-10-01

Initial release.

### Added
- Charm Crush AI agent in the Home Assistant sidebar: ttyd web terminal over
  ingress with a persistent tmux session.
- Crush config and API key persisted under `/homeassistant/.crushdata`;
  central-config fetch with a built-in fallback.
- mem0 MCP wiring and the `ha` CLI preinstalled.
