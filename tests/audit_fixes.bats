#!/usr/bin/env bats
# Regression tests for the 2026-10 audit fixes (lib.sh helpers + manifest).

load 'test_helper'
setup() { setup_tmp; }
teardown() { teardown_tmp; }

REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"

# ── env file: values and names ───────────────────────────────────────────
envclean() { printf '%s\n' "$1" > "$TMP/raw"; BAD=$(env_file_clean "$TMP/raw" "$TMP/kept"); }

@test "env file keeps values with =, comma, ?, spaces in double quotes and single-quoted JSON" {
  envclean "OLLAMA_API_KEY=abc=def
CRUSH_CONFIG_URL=http://h.invalid/x?a=b
CRUSH_X=\"a b\"
THIRD_PARTY_API_KEY=a,b
MCP_SERVERS='[{\"name\":\"a\",\"url\":\"http://h.invalid/mcp\"}]'"
  [ -z "$BAD" ]
  [ "$(wc -l < "$TMP/kept")" -eq 5 ]
}

@test "env file skips LD_PRELOAD, BASH_ENV, PATH, IFS, SUPERVISOR_TOKEN, HA_URL by name" {
  envclean "LD_PRELOAD=/x/y.so
BASH_ENV=/x/y.sh
PATH=/x/bin
export IFS=x
SUPERVISOR_TOKEN=abc
HA_URL=http://h.invalid
OLLAMA_API_KEY=ok"
  [ "$(cat "$TMP/kept")" = "OLLAMA_API_KEY=ok" ]
  [[ "$BAD" == *"LD_PRELOAD=<masked>"* ]]
  [[ "$BAD" == *"BASH_ENV=<masked>"* ]]
  [[ "$BAD" == *"PATH=<masked>"* ]]
  [[ "$BAD" == *"SUPERVISOR_TOKEN=<masked>"* ]]
}

@test "env file: a name that only starts with 'export' is not treated as export" {
  envclean "exportPATH=/x"
  [ ! -s "$TMP/kept" ]
}

@test "env file: rejected values and bare pasted keys never reach the report" {
  envclean "OLLAMA_API_KEY=sk-secretvalue;id
justapastedsecretkey1234567890"
  [ ! -s "$TMP/kept" ]
  [[ "$BAD" != *secretvalue* ]]
  [[ "$BAD" != *justapasted* ]]
  [[ "$BAD" == *"no \"=\""* ]]
}

@test "env file: a mistyped key containing '=' is masked, not printed as a name" {
  # A bare key with base64 padding (or a token plus trailing text) parses as
  # "name=value"; the report must not echo that name text either.
  envclean "sk-ant-api03-ABCDEF1234567890==
ghp_abcdefghijklmnop=tail
ABCDEF1234567890==
PATH=/x"
  [ ! -s "$TMP/kept" ]
  [[ "$BAD" != *ABCDEF* ]]
  [[ "$BAD" != *ghp_* ]]
  [[ "$BAD" == *"<name masked"* ]]
  # a documented name is still reported, by name
  [[ "$BAD" == *"PATH=<masked>"* ]]
}

@test "env file: code in a single-quoted-looking or unquoted value stays rejected" {
  envclean "CRUSH_A='x'\$(id)
CRUSH_B=a;id
CRUSH_C=\`id\`
CRUSH_D='it's'
CRUSH_E=a&b"
  [ ! -s "$TMP/kept" ]
}

@test "env file: kept file sources cleanly and a single-quoted value stays literal" {
  envclean "MCP_SERVERS='[{\"n\":\"\$(id)\"}]'"
  . "$TMP/kept"
  [ "$MCP_SERVERS" = '[{"n":"$(id)"}]' ]
}

# ── redact_url ───────────────────────────────────────────────────────────
@test "redact_url drops userinfo, query and fragment" {
  [ "$(redact_url 'https://u:p@host.example.com:8443/a/b?key=v#f')" = 'https://host.example.com:8443/a/b?<hidden>' ]
  [ "$(redact_url 'http://h.invalid/x/y')" = 'http://h.invalid/x/y' ]
  [ "$(redact_url 'http://tok@h.invalid')" = 'http://h.invalid' ]
}

@test "redact_url strips a password that contains a slash, not just up to the slash" {
  [ "$(redact_url 'https://user:pa/ss@host.example.com/x')" = 'https://host.example.com/x' ]
  [ "$(redact_url 'https://u:pa/ss@host.example.com')" = 'https://host.example.com' ]
  # a path may legally contain '@'; taking the LAST '@' never leaks the
  # userinfo (the path is shortened, which is fine for a log line)
  r=$(redact_url 'https://u:p@a.example.com/b@c')
  [ "$r" = 'https://c' ]
  [[ "$r" != *'u:p'* ]]
}

# ── curl_guard ───────────────────────────────────────────────────────────
@test "curl_guard: https stays https on redirects; http may go to http or https; max 2 hops" {
  curl_guard https://h.invalid/x
  [[ " ${CURL_GUARD[*]} " == *" --proto-redir =https "* ]]
  [[ " ${CURL_GUARD[*]} " == *" --max-redirs 2 "* ]]
  curl_guard http://h.invalid/x
  [[ " ${CURL_GUARD[*]} " == *" --proto-redir =http,https "* ]]
}

@test "run.sh sends X-Disti-Token only on fetches that do not follow redirects" {
  # DISTI_LOC is empty when a token is set; both secret fetches use it
  grep -q 'DISTI_LOC=()' "$REPO/charm-crush/rootfs/run.sh"
  [ "$(grep -c 'DISTI_LOC\[@\]' "$REPO/charm-crush/rootfs/run.sh")" -eq 2 ]
  ! grep -E 'curl -fsSL[^|]*DISTI_CURL' "$REPO/charm-crush/rootfs/run.sh"
}

# ── mcp stdio args ───────────────────────────────────────────────────────
@test "mcp_arg_fragment quotes each arg so a space stays one argument" {
  [ "$(mcp_arg_fragment 'x y')" = ' --args "x y"' ]
  [ "$(mcp_arg_fragment 'TCP:h.invalid:1')" = ' --args "TCP:h.invalid:1"' ]
}

@test "mcp_arg_fragment rejects empty and unsafe args" {
  run mcp_arg_fragment ''
  [ "$status" -ne 0 ]
  run mcp_arg_fragment 'a$(id)'
  [ "$status" -ne 0 ]
  run mcp_arg_fragment 'a"b'
  [ "$status" -ne 0 ]
}

# ── reasoning effort: daily slot only ────────────────────────────────────
@test "apply_reasoning_effort large leaves the small slot alone" {
  cat > "$crushrc" <<'RC'
model large ollama-cloud/m --reasoning-effort high
model small ollama-cloud/m --reasoning-effort high
RC
  apply_reasoning_effort large max
  grep -qx 'model large ollama-cloud/m --reasoning-effort max' "$crushrc"
  grep -qx 'model small ollama-cloud/m --reasoning-effort high' "$crushrc"
  apply_reasoning_effort large low
  [ "$(grep -c -- '--reasoning-effort' "$crushrc")" -eq 2 ]
  grep -qx 'model large ollama-cloud/m --reasoning-effort low' "$crushrc"
}

@test "apply_reasoning_effort keeps a line's '#' comment and '&' literal (BUG-1 sed-program injection)" {
  # The old code interpolated the whole rc line into a sed s#^LINE$#...#:
  # a '#' ended the expression (sed failed, the error was swallowed), and an
  # '&' was expanded to the whole match. The flag is now rewritten by line
  # NUMBER, so rc content is never parsed as sed syntax.
  cat > "$crushrc" <<'RC'
model large ollama-cloud/m --reasoning-effort low # keep & this
model large ollama-cloud/n --reasoning-foo x
RC
  apply_reasoning_effort large max
  grep -qxF 'model large ollama-cloud/m --reasoning-effort max # keep & this' "$crushrc"
  # only the first slot line is touched
  grep -qxF 'model large ollama-cloud/n --reasoning-foo x' "$crushrc"
}

@test "apply_reasoning_effort inserts the flag BEFORE a trailing comment when the line has none" {
  printf 'model large ollama-cloud/m --default-max-tokens 4096 # keep & me\n' > "$crushrc"
  apply_reasoning_effort large high
  grep -qxF 'model large ollama-cloud/m --default-max-tokens 4096 --reasoning-effort high # keep & me' "$crushrc"
}

@test "apply_reasoning_effort rejects an unsupported effort and leaves the rc untouched" {
  printf 'model large ollama-cloud/m --reasoning-effort high\n' > "$crushrc"
  run apply_reasoning_effort large bogus
  [ "$status" -ne 0 ]
  grep -qxF 'model large ollama-cloud/m --reasoning-effort high' "$crushrc"
}

# ── discovery toggle ─────────────────────────────────────────────────────
fallback_rc() {
  cat > "$crushrc" <<'RC'
# Built-in fallback crushrc (add-on).
provider add ollama-cloud --type openai-compat --base-url "https://ollama.com/v1" --api-key "$OLLAMA_API_KEY" --discover-models true
provider add ollama-local --type ollama --base-url "$LOCAL_OLLAMA_URL" --discover-models true
RC
}

@test "discover_models_apply false then true restores true" {
  fallback_rc
  discover_models_apply false
  [ "$(grep -c -- '--discover-models false' "$crushrc")" -eq 2 ]
  discover_models_apply true
  [ "$(grep -c -- '--discover-models true' "$crushrc")" -eq 2 ]
  ! grep -q -- '--discover-models false' "$crushrc"
}

@test "discover_models_apply true adds the flag to a legacy rc that has none" {
  cat > "$crushrc" <<'RC'
# Built-in fallback crushrc (add-on).
provider add ollama-cloud --type openai-compat --base-url "https://ollama.com/v1" --api-key "$OLLAMA_API_KEY"
RC
  discover_models_apply true
  grep -q -- '--api-key "$OLLAMA_API_KEY" --discover-models true$' "$crushrc"
}

# ── manifest / image ─────────────────────────────────────────────────────
@test "secret options use the password type" {
  for k in third_party_api_key disti_token ollama_api_key; do
    grep -qE "^  $k: password\?$" "$REPO/charm-crush/config.yaml"
  done
}

@test "healthcheck gate test cannot match its own command line" {
  # `pgrep -f 'TCP4-LISTEN:7681'` matched the healthcheck's own sh -c; the
  # pattern must be anchored at the start of the socat command line
  grep -q "pgrep -f '^socat TCP4-LISTEN:7681'" "$REPO/charm-crush/Dockerfile"
}

@test "local_ollama_url is read from options.json and validated before use" {
  # read once in the batched scalar-options jq call (one spawn per boot)
  grep -qF '(.local_ollama_url // "")' "$REPO/charm-crush/rootfs/run.sh"
  grep -q 'safe_url "local_ollama_url\|val_check "$LOCAL_OLLAMA_URL" safe_url' "$REPO/charm-crush/rootfs/run.sh"
}

@test "scalar options are read in one jq batch, not one spawn per option" {
  # each of these used to be its own `jq -r '.field'` on /data/options.json
  R="$REPO/charm-crush/rootfs/run.sh"
  [ "$(grep -cF "jq -r '.provider" "$R")" -eq 0 ]
  [ "$(grep -cF "jq -r '.third_party_base_url" "$R")" -eq 0 ]
  [ "$(grep -cF "jq -r '.auto_update_crush" "$R")" -eq 0 ]
  grep -qF "mapfile -d '' -t -- _oopts" "$R"
}

@test "run.sh removes an mcp server's old line only after validation" {
  # no mcp_remove between the entry parse and the write points
  first=$(grep -n 'mcp_remove "\$MCP_NAME"' "$REPO/charm-crush/rootfs/run.sh" | head -1 | cut -d: -f1)
  validated=$(grep -n 'neither url nor command set' "$REPO/charm-crush/rootfs/run.sh" | head -1 | cut -d: -f1)
  [ "$first" -gt "$validated" ]
}

@test "config_version_verdict prints every documented verdict (EFF-3 background probe)" {
  run config_version_verdict 0 1 5 ""
  [ "$output" = "[addon] central config not in use - no config-version to check" ]
  run config_version_verdict 1 1 7 7
  [ "$output" = "[addon] crush config-version 7 - current" ]
  run config_version_verdict 1 1 7 8
  [[ "$output" == *"template=7"* ]]
  [[ "$output" == *"OUT OF SYNC"* ]]
  run config_version_verdict 1 0 7 8
  [[ "$output" == *"STALE"* ]]
  [[ "$output" == *"installed=7"* ]]
  run config_version_verdict 1 1 "" ""
  [[ "$output" == *"unreachable"* ]]
  [[ "$output" == *"installed stamp: none"* ]]
}

@test "run.sh performs the config-version fetch in a background subshell (EFF-3)" {
  R="$REPO/charm-crush/rootfs/run.sh"
  grep -qA1 'config_version_verdict "\$CONFIG_FETCH"' "$R"
  # the verdict call must be the last line before the subshell is backgrounded
  [ "$(grep -A1 'config_version_verdict "\$CONFIG_FETCH"' "$R" | tail -1)" = ") &" ]
  # no synchronous assignment survives
  [ "$(grep -c '^CV_CENTRAL=' "$R")" -eq 0 ]
}

# ── mcp token prefetch (EFF-4), claim ordering (BUG-3), env scrub (SEC-4) ─
@test "run.sh prefetches token_urls in parallel and passes each entry its file (EFF-4)" {
  R="$REPO/charm-crush/rootfs/run.sh"
  grep -qF '( mcp_token_download "$_pf_url" > "${MCP_PREFETCH_FILE[$_pf_url]}" ) &' "$R"
  grep -qF 'wait "${_pf_pids[@]}"' "$R"
  grep -qF 'mcp_token_fetch "$MCP_NAME" "$MCP_TOK" "$MCP_TOK_URL" "$_mcp_pf"' "$R"
  grep -qF '_mcp_pf=${MCP_PREFETCH_FILE[$MCP_TOK_URL]:-}' "$R"
  # the 0700 directory (0600 token files) is removed once the merge is done
  grep -qF 'rm -rf "$MCP_PREFETCH_DIR"' "$R"
}

@test "mcp_token_fetch uses an EXISTING prefetch file, even an empty one" {
  # mcp_token_fetch lives in run.sh (it needs the disti credential arrays),
  # so load just that function and stub the network side. The prefetch file
  # is authoritative: an empty file means "the fetch yielded nothing" and
  # must NOT trigger another serial fetch.
  R="$REPO/charm-crush/rootfs/run.sh"
  eval "$(awk '/^mcp_token_fetch\(\) \{/{f=1} f{print} f&&/^\}$/{exit}' "$R")"
  mcp_token_download() { echo NETWORK >> "$TMP/dl.log"; printf 'from-network'; }
  warn_plain_http() { :; }
  printf 'tok123\n\n' > "$TMP/ok"
  MCP_TOK=; mcp_token_fetch x "" "http://h.invalid/t" "$TMP/ok"
  [ "$MCP_TOK" = "tok123" ]
  : > "$TMP/empty"
  MCP_TOK=; mcp_token_fetch x "" "http://h.invalid/t" "$TMP/empty"
  [ -z "$MCP_TOK" ]
  [ ! -e "$TMP/dl.log" ]
  # a MISSING file (prefetch failed to start) falls back to the network
  MCP_TOK=; mcp_token_fetch x "" "http://h.invalid/t" "$TMP/missing"
  [ "$MCP_TOK" = "from-network" ]
  # an inline token never touches either path
  MCP_TOK=; mcp_token_fetch x INLINE "http://h.invalid/t" "$TMP/ok"
  [ "$MCP_TOK" = "INLINE" ]
}

@test "run.sh claims an MCP token name only at the export, after that entry's validation (BUG-3)" {
  R="$REPO/charm-crush/rootfs/run.sh"
  [ "$(grep -c 'mcp_token_claim "\$MCP_NAME"' "$R")" -eq 2 ]
  neither=$(grep -n 'neither url nor command set' "$R" | head -1 | cut -d: -f1)
  httpclaim=$(grep -n 'mcp_token_claim "\$MCP_NAME"' "$R" | sed -n 1p | cut -d: -f1)
  stdioclaim=$(grep -n 'mcp_token_claim "\$MCP_NAME"' "$R" | sed -n 2p | cut -d: -f1)
  [ "$httpclaim" -gt "$neither" ]
  # the stdio claim follows the args/timeout validation that used to be
  # skipped when an earlier invalid entry had already claimed the variable
  args=$(grep -n 'args must be a JSON array' "$R" | head -1 | cut -d: -f1)
  timeout=$(grep -n 'timeout must be numeric' "$R" | head -1 | cut -d: -f1)
  [ "$stdioclaim" -gt "$args" ]
  [ "$stdioclaim" -gt "$timeout" ]
}

@test "run.sh unsets the disti credential after the last fetch that uses it (SEC-4)" {
  R="$REPO/charm-crush/rootfs/run.sh"
  unsetline=$(grep -n 'unset -v DISTI_TOKEN' "$R" | head -1 | cut -d: -f1)
  [ -n "$unsetline" ]
  lastuse=$(grep -n 'DISTI_CURL\[@\]' "$R" | tail -1 | cut -d: -f1)
  [ "$unsetline" -gt "$lastuse" ]
  # ttyd (and every crush MCP child) is exec'd afterwards, so the token is
  # not in the session environment
  ttyd=$(grep -n '^exec ttyd' "$R" | head -1 | cut -d: -f1)
  [ "$unsetline" -lt "$ttyd" ]
}

# ── model ids are one word ───────────────────────────────────────────────
@test "safe_model_id rejects spaces and flag injection, keeps real ids" {
  safe_model_id 'ollama-cloud/gemma4:31b'
  safe_model_id 'openai-compat-3p/meta-llama/llama-3.1-8b:free'
  ! safe_model_id 'x --base-url http://h.invalid'
  ! safe_model_id ''
}

@test "apply_model_slot refuses an id with a space and leaves the slot alone" {
  printf 'model large ollama-cloud/a\n' > "$crushrc"
  apply_model_slot large 'b --base-url http://h.invalid' 2>/dev/null
  grep -qx 'model large ollama-cloud/a' "$crushrc"
}

# ── OSC 52 opt-in, CI gate, ttyd arch ────────────────────────────────────
@test "touchbar_inject passes autocopy only when asked" {
  printf '<html><body>x</body></html>' > "$TMP/src.html"; printf 'b();' > "$TMP/bar.js"
  touchbar_inject "$TMP/src.html" "$TMP/bar.js" dark "$TMP/o1.html" 0 "" "" ""
  ! grep -q autocopy "$TMP/o1.html"
  touchbar_inject "$TMP/src.html" "$TMP/bar.js" dark "$TMP/o2.html" 0 "" "" 1
  grep -q '"autocopy":1' "$TMP/o2.html"
}

@test "touchbar.js only writes the clipboard for OSC 52 when autocopy is on" {
  grep -q 'AUTOCOPY = !!cfg.autocopy' "$REPO/charm-crush/rootfs/touchbar.js"
  grep -q 'if (AUTOCOPY) writeClip' "$REPO/charm-crush/rootfs/touchbar.js"
  grep -q '^  osc52_autocopy: false' "$REPO/charm-crush/config.yaml"
}

@test "touchbar Copy reads only the visible viewport and sets no unused CSS variable" {
  j="$REPO/charm-crush/rootfs/touchbar.js"
  grep -qF 'var start = buf.viewportY || 0;' "$j"
  grep -qF 'var end = t.rows ? start + t.rows : buf.length;' "$j"
  # the whole-buffer loop serialised up to 20k lines on the UI thread
  [ "$(grep -c 'for (var i = 0; i < buf.length; i++)' "$j")" -eq 0 ]
  # --hassbar-h was set but never read (BAR_H is interpolated directly)
  [ "$(grep -c -- '--hassbar-h' "$j")" -eq 0 ]
}

@test "CI checks workflow/metadata/doc changes and the secret scan has no whole-line exemption" {
  w="$REPO/.github/workflows/ci.yml"
  for p in '.github/workflows/**' '.github/dependabot.yml' 'repository.json' '*.md'; do
    [ "$(grep -cF "'$p'" "$w")" -eq 2 ]
  done
  # REUSE-3: the provider formats live in the tested script, not inline in the
  # workflow, and the scan still has no whole-line exemption (the ingress
  # address alone is stripped and the rest of the line re-checked).
  s="$REPO/.github/scripts/secret_scan.sh"
  grep -qF 'bash .github/scripts/secret_scan.sh' "$w"
  ! grep -q 'grep -vE' "$w" "$s"
  grep -qF "ALLOW='172\.30\.32\.2([^0-9]|\$)'" "$s"
  for p in 'sk-ant-api' 'gh[pousr]_' 'github_pat_' 'AK[I]A' 'AS[I]A' 'AIz[a]' 'xox[baprs]' 'PRIVATE KE[Y]'; do
    grep -qF "$p" "$s"
  done
}

@test "Dockerfile fails on an unknown BUILD_ARCH and CI recency gate covers shipped files" {
  grep -q 'unsupported BUILD_ARCH' "$REPO/charm-crush/Dockerfile"
  grep -q 'rootfs/touchbar.js' "$REPO/.github/workflows/ci.yml"
  ! grep -q '^auth_api:' "$REPO/charm-crush/config.yaml"
}

@test "the image no longer ships nodejs/npm and the docs say so" {
  ! grep -qE '^[[:space:]]*(nodejs|npm)[[:space:]]*\\?$' "$REPO/charm-crush/Dockerfile"
  # the removal is a documented limitation, not a silent surprise
  grep -qF 'Node.js and npm are **not** installed' "$REPO/charm-crush/DOCS.md"
  grep -qF 'Node.js and npm are **not** installed' "$REPO/README.md"
  # and nothing still offers an npx-based MCP server as an example
  ! grep -riE '"(command|args)"[^]}]*npx' "$REPO/charm-crush/DOCS.md"
}
