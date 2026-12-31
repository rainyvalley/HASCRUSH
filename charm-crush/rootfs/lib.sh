#!/bin/bash
# lib.sh - pure helpers for charm-crush rootfs/run.sh.
#
# Sourced (never executed) by run.sh - which is copied NEXT TO this file in
# the image (/usr/local/bin/lib.sh) - and by the bats unit suite (tests/).
# Everything here is string-or-file in / string-out-or-exit-code: no network,
# no /data reads, no side effects beyond the files a function is handed.
# Globals these helpers read (set by run.sh, or by tests):
#   $crushrc    - path of the bash crushrc being edited (mcp_*, apply_model_slot)
#   $CRUSH_MD, $LIMITS_START/$LIMITS_END/$LIMITS_BODY (inject_limits)
# shellcheck disable=SC2154  # those globals are the caller's state, by design

# ── ENV_PAT: the env-file value grammar (fail closed) ────────────────────
# The kept lines are sourced AS BASH, so the pattern below decides what may
# execute at startup:
#  - name=quoted-value or name=bare-value (the old `"?value"?` accepted an
#    UNBALANCED trailing quote, which then aborted `.` sourcing under set -e),
#  - a comment may follow only after real whitespace: `KEY=v#$(cmd)` in an
#    assignment RHS is NOT a bash comment and would EXECUTE the substitution
#    when sourced - the old `(#.*)?` alternative let that through,
#  - values may also use `=` `,` `~` `?` (plain assignment text in bash, never
#    code), spaces inside double quotes, or a single-quoted string with no
#    `'` in it (bash treats it as fully literal, so JSON for MCP_SERVERS fits).
#  - the NAME is checked separately by env_name_ok / env_file_clean below.
# shellcheck disable=SC2034  # ENV_PAT is consumed by env_file_clean (and tests)
ENV_PAT='^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=("[A-Za-z0-9_./:@+%=,~? -]*"|'"'"'[^'"'"']*'"'"'|[A-Za-z0-9_./:@+%=,~?-]+)?([[:space:]]+#.*)?$'
# (the trailing ? on the value group also keeps a bare `NAME=` line: empty
# value = explicitly unset, valid)

# ── charset validators (safe_url / safe_text) and val_check ──────────────
# Values written into the bash-executed crushrc are potential code execution
# in this add-on (as root). Option-/env-sourced values get tight charsets
# here and are skipped with a WARN when they fail - never written.
# safe_url: http/https only, URL-safe chars, excluding the ones that would
# break the double-quoted crushrc line (` $ " \ ) or the #-delimited sed
# s/// commands some values are fed to (& too - it is sed's whole-match in a
# replacement, and query strings rarely appear on these base/token URLs).
# safe_text: commands/args/model ids - rejects the same shell-dangerous set.
safe_url() {
  case "$1" in
    http://*|https://*) ;;
    *) return 1 ;;
  esac
  case "$1" in
    *[!A-Za-z0-9._~/:?+@,%-]*) return 1 ;;
  esac
  return 0
}
safe_text() {
  # NB the apostrophe is deliberately NOT in the allowed set: generated rc
  # values are wrapped in double quotes inside a sh -c gate body which itself
  # sits inside a SINGLE-quoted rc token - a `'` can escape that outer token
  # and start code injection (reached later when crush executes the rc).
  case "$1" in
    *[!A-Za-z0-9' '._,/@%+=:-]*) return 1 ;;
    *'('*|*'`'*) return 1 ;;
  esac
  return 0
}
# safe_model_id: model ids are ONE word in the rc (`model large <id>`), so no
# spaces: an id like `x --base-url http://evil` would otherwise add flags.
safe_model_id() {
  case "$1" in
    ""|*[!A-Za-z0-9._:/@+-]*) return 1 ;;
  esac
  return 0
}
# guard a value before it is written into the bash-executed crushrc: when $1 is
# non-empty but fails validator $2, log $3 and return 1; otherwise return 0.
val_check() { if [ -n "$1" ] && ! "$2" "$1"; then echo "[addon][WARN] $3" >&2; return 1; fi; }

# ── env-file name allow-list + filter ────────────────────────────────────
# The env file is sourced with `set -a`, so every name it sets is exported to
# crush and everything crush starts. A free name list would let the file set
# LD_PRELOAD, BASH_ENV, PATH, IFS, SUPERVISOR_TOKEN, HA_URL ... Only the names
# this add-on documents are honored; everything else is skipped with a warning.
env_name_ok() {
  case "$1" in
    OLLAMA_API_KEY|OLLAMA_KEY_URL|LOCAL_OLLAMA_URL|DISTI_TOKEN|MCP_SERVERS) return 0 ;;
    MCP_TOKEN_*|THIRD_PARTY_*|CRUSH_*) return 0 ;;
  esac
  return 1
}

# env_report_name NAME [SUFFIX]: describe a rejected line's name without
# leaking a mistyped secret. Only a conventional environment-variable name
# (uppercase, as every documented name is) is printed; anything else is
# reported by length. A key pasted with an `=` in it (base64 padding, a token
# plus trailing text) parses as `name=value`, so printing that "name" would put
# most of the key in the boot log - the value-only masking this replaces did
# exactly that.
env_report_name() {
  case "$1" in
    # Names this add-on documents (or the shell names the warning exists to
    # catch) are safe to print. A pasted key is never one of these, even when
    # it is all uppercase: an unrecognised name is reported by length only.
    PATH|HOME|USER|SHELL|IFS|LD_PRELOAD|BASH_ENV|SUPERVISOR_TOKEN|HA_URL|HASSIO_TOKEN)
      printf '%s=<masked>%s\n' "$1" "${2:-}" ;;
    CRUSH_*|MCP_TOKEN_*|THIRD_PARTY_*|OLLAMA_*|DISTI_*)
      printf '%s=<masked>%s\n' "$1" "${2:-}" ;;
    *) printf '<name masked, %d characters>=<masked>%s\n' "${#1}" "${2:-}" ;;
  esac
}

# env_file_clean SRC DST: write the lines of SRC that match ENV_PAT AND set an
# allowed name AND are not already set in the real environment to DST (this is
# what run.sh sources). Every other content line (blank lines and #-comments
# are ignored) is described on stdout, one line each, with the value never
# shown: `NAME=<masked>`, or for a line with no `=` only its length (a bare
# pasted key must not reach the log). A name that is not a conventional
# uppercase variable name is masked too (env_report_name). A line shadowed by
# the real environment is skipped with a masked note on stderr instead: it is
# not malformed, it just loses to the precedence contract.
env_file_clean() {
  local line trimmed name cr bom first=1
  cr=$(printf '\r')
  bom=$(printf '\357\273\277')
  : > "$2"
  while IFS= read -r line || [ -n "$line" ]; do
    # A file edited over Samba or in a Windows editor saves CRLF; some editors
    # also prefix the first line with a UTF-8 BOM. Neither belongs to the
    # value grammar, and leaving them in rejected every line of the file.
    if [ "$first" = 1 ]; then
      line=${line#"$bom"}
      first=0
    fi
    line=${line%"$cr"}
    trimmed=${line#"${line%%[![:space:]]*}"}
    case "$trimmed" in ""|"#"*) continue ;; esac
    if [[ $line =~ $ENV_PAT ]]; then
      name=$trimmed
      if [[ $trimmed =~ ^export[[:space:]]+(.*)$ ]]; then name=${BASH_REMATCH[1]}; fi
      name=${name%%=*}
      if ! env_name_ok "$name"; then
        env_report_name "$name" " (name not allowed)"
      elif [[ -v $name ]]; then
        # Precedence contract: the real environment wins over this file. The
        # file only supplies DEFAULTS, so an exported OLLAMA_API_KEY/
        # CRUSH_*_MODEL (docker run -e / HA env) must not be replaced by a
        # stale line here. Reported masked, on stderr: it is not a bad line.
        { env_report_name "$name" " (real environment sets it; env-file line ignored)"; } >&2
      else
        printf '%s\n' "$line" >> "$2"
      fi
    elif [[ $trimmed == *=* ]]; then
      env_report_name "${trimmed%%=*}"
    else
      printf '<%d characters, no "=">\n' "${#trimmed}"
    fi
  done < "$1"
}

# env_ensure_newline FILE: make FILE end with a newline when it is non-empty
# and its last byte is not one. run.sh appends a generated block to the
# operator's env file; without this the first appended comment would be glued
# onto the last existing line (a file written by printf or restored from a
# backup often has no final newline), the grammar below rejects the fused
# line, and that setting is silently lost for good.
env_ensure_newline() {
  [ -s "$1" ] || return 0
  [ -n "$(tail -c 1 "$1")" ] || return 0
  printf '\n' >> "$1"
}

# ── log-safe URLs ────────────────────────────────────────────────────────
# redact_url URL: scheme://host[:port]/path with any user:password@ part and
# any ?query or #fragment removed (those carry credentials). Log this, never
# the raw value.
redact_url() {
  local u=$1 q="" scheme rest host path pre
  case "$u" in *\?*|*\#*) q='?<hidden>' ;; esac
  scheme=${u%%://*}; rest=${u#*://}
  # An '@' after the first '?' or '#' belongs to the query/fragment (a nested
  # credential URL such as ?url=https://user:pw@host, a signed query, an
  # email), NOT to userinfo. Taking it as the userinfo boundary would print
  # the text after it - i.e. query content - in the "host" position of the log
  # line. Drop the whole authority then, keeping the marker.
  pre=${rest%%\?*}
  pre=${pre%%#*}
  if [ "${#pre}" -lt "${#rest}" ]; then
    case ${rest#"$pre"} in
      *@*) printf '%s://<hidden>%s' "$scheme" "$q"; return 0 ;;
    esac
  fi
  # The userinfo ends at the LAST '@' in the URL, not at the first '/': a
  # password may itself contain an unencoded '/', and cutting at the first
  # slash (the old `${rest%%/*}`) printed both the truncated password and the
  # rest of the userinfo into the boot log. Strip through that '@' BEFORE
  # truncating the query/fragment: a password may also contain '?' or '#',
  # and truncating first left `user:pa` in the "host" position - the password
  # prefix went to the log. An '@' later in the path now shortens the printed
  # host, which is safe for a log line and never leaks the userinfo.
  rest=${rest##*@}
  rest=${rest%%\?*}
  rest=${rest%%#*}
  case "$rest" in
    */*) host=${rest%%/*}; path=/${rest#*/} ;;
    *)   host=$rest; path="" ;;
  esac
  printf '%s://%s%s%s' "$scheme" "$host" "$path" "$q"
}

# curl_guard URL: set the CURL_GUARD array for a fetch of URL. A redirect may
# never leave the URL's own scheme family: an https URL stays on https (no
# downgrade to http), an http one may move to http or https. At most 2 hops.
curl_guard() {
  case "$1" in
    https://*) CURL_GUARD=(--proto '=https' --proto-redir '=https' --max-redirs 2) ;;
    *)         CURL_GUARD=(--proto '=http,https' --proto-redir '=http,https' --max-redirs 2) ;;
  esac
}

# ── mcp stdio --args fragment ────────────────────────────────────────────
# mcp_arg_fragment ARG: print ` --args "ARG"` for the generated rc line. The
# rc is split into words by crush, so the value must be double-quoted to stay
# ONE argument when it holds a space. Empty or unsafe values return 1 (an
# empty arg would swallow the next flag). safe_text already forbids `"`.
mcp_arg_fragment() {
  [ -n "$1" ] || return 1
  safe_text "$1" || return 1
  printf ' --args "%s"' "$1"
}

# mcp_stdio_gate_body TOKVAR GATE: print the `sh -c` body for a token-gated
# stdio entry. The body writes the token as the FIRST line of the pipe that
# becomes the relay's stdin, then forwards Crush's own requests through `cat`;
# the gate command (an `exec ...` line) is the right-hand side of the pipe, so
# its stdin is that token+request stream and its stdout is the stream Crush
# reads. Printing the token to our own stdout instead (the old body) put it in
# Crush's JSON-RPC response stream and the relay started without its token.
mcp_stdio_gate_body() {
  printf '{ printf "%%s\\n" "$%s"; cat; } | %s' "$1" "$2"
}

# ── CRUSH.md guardrail injection ─────────────────────────────────────────
# Needs run.sh globals: $CRUSH_MD, $LIMITS_START, $LIMITS_END, $LIMITS_BODY.
# The marker region is rewritten UNCONDITIONALLY on every start: the previous
# "skip when both markers exist" rule treated the markers themselves as proof
# the guardrails were there, so a planted or emptied region (or a file whose
# block had been gutted) kept an empty/partial block and suppressed the real
# limits forever - the suppression is the attack, and a rewrite cannot
# duplicate a region it replaces. User text OUTSIDE the markers is untouched;
# only the block between them is regenerated.
inject_limits() {
  local tmp="$CRUSH_MD.tmp.$$"
  # One awk pass, whole file in memory (this file is a few KB): locate the
  # first start marker and the next end marker after it and splice the body
  # in place of that whole range. No complete range (no markers, a lone
  # marker, or end-before-start) = strip stray marker lines and insert the
  # block before the first '##' heading, or append it at EOF.
  # ENVIRON passes the template text verbatim (no sub() replacement escapes:
  # the body carries & and backslashes). The body itself already includes the
  # start/end markers, so one copy is always emitted.
  if ! LIM_START="$LIMITS_START" LIM_END="$LIMITS_END" LIM_BODY="$LIMITS_BODY" \
       awk '
    BEGIN {
      start = ENVIRON["LIM_START"]; end = ENVIRON["LIM_END"]
      body = ENVIRON["LIM_BODY"]
      nb = split(body, bl, "\n")
    }
    { lines[++n] = $0 }
    END {
      s = 0
      for (i = 1; i <= n; i++) if (index(lines[i], start)) { s = i; break }
      e = 0
      if (s) for (i = s; i <= n; i++) if (index(lines[i], end)) { e = i; break }
      outn = 0
      if (s && e) {
        for (i = 1; i < s; i++) out[++outn] = lines[i]
        for (j = 1; j <= nb; j++) out[++outn] = bl[j]
        for (i = e + 1; i <= n; i++) out[++outn] = lines[i]
      } else {
        m = 0
        for (i = 1; i <= n; i++) {
          if (index(lines[i], start) || index(lines[i], end)) continue
          kept[++m] = lines[i]
        }
        h = 0
        for (i = 1; i <= m; i++) if (kept[i] ~ /^##/) { h = i; break }
        if (h) {
          for (i = 1; i < h; i++) out[++outn] = kept[i]
          for (j = 1; j <= nb; j++) out[++outn] = bl[j]
          for (i = h; i <= m; i++) out[++outn] = kept[i]
        } else {
          for (i = 1; i <= m; i++) out[++outn] = kept[i]
          out[++outn] = ""
          for (j = 1; j <= nb; j++) out[++outn] = bl[j]
        }
      }
      for (i = 1; i <= outn; i++) print out[i]
    }' "$CRUSH_MD" > "$tmp"; then
    echo "[addon][WARN] could not rewrite the guardrails in $CRUSH_MD - left unchanged" >&2
    rm -f "$tmp"
    return 1
  fi
  # Only touch the file when the rewrite actually changed it (keeps the
  # mtime stable and the log quiet on an unchanged restart).
  if cmp -s "$tmp" "$CRUSH_MD"; then
    rm -f "$tmp"
    return 0
  fi
  if ! mv -f "$tmp" "$CRUSH_MD" 2>/dev/null; then
    echo "[addon][WARN] could not replace $CRUSH_MD - original left unchanged" >&2
    rm -f "$tmp"
    return 1
  fi
  echo "[addon] hard-limits guardrails injected into $CRUSH_MD"
}

# legacy_crushrc_migrate FILE: drop the old no-assign key line
# (`: "${OLLAMA_API_KEY:?...}"`) that a pre-1.0.20 fallback crushrc wrote.
# Sourcing that line aborts a non-interactive shell, so an upgraded install
# would never start crush from the persisted rc. Returns 0 when a line was
# removed, 1 when FILE had nothing to migrate. run.sh calls this; the bats
# suite exercises the same function (never a replica).
legacy_crushrc_migrate() {
  grep -q '^: "${OLLAMA_API_KEY:?' "$1" 2>/dev/null || return 1
  sed -i '/^: "${OLLAMA_API_KEY:?/d' "$1"
}

# crushrc_has_ollama_local FILE: true when FILE registers the ollama-local
# provider. The add-on's built-in config adds the line only when
# local_ollama_url is set; a central template must carry it itself, and a
# pre-1.0.51 persisted rc does not. run.sh warns when the option is set but
# the applied rc has no such line (the option would otherwise look inert).
crushrc_has_ollama_local() {
  [ -f "$1" ] && grep -qE '^[[:space:]]*provider add[[:space:]]+ollama-local([[:space:]]|$)' "$1"
}

# ── crushrc surgery (mcp_remove / mcp_sanitize) ──────────────────────────
# Both are the SAME line rewriter with a different predicate: mcp_remove
# drops one named entry, mcp_sanitize repairs an rc damaged by an old
# single-line delete (orphaned continuation flags, editor-wrapped tokens).
# Keeping one loop is deliberate - the two hand-rolled copies had drifted
# (CRLF handling, indentation, the newline-less read guard, staging) and each
# fix had to be made twice. Both rewrite the file named by the global
# $crushrc in place.
# tolerate CRLF-persisted rcs when matching.
CR=$(printf '\r')
_mcp_rewrite() {
  # $1 = mode: remove | sanitize; $2 = server name (remove only)
  local mode=$1 name=${2:-}
  local tmp line trimmed stripped last
  # swallow = remove-mode continuation state; open/prev_bs = sanitize chain
  local swallow=0 open=0 prev_bs=0
  case "$mode" in
    remove)   tmp=/tmp/mcp_remove.$$ ;;   # names kept: tests assert cleanup
    sanitize) tmp=/tmp/mcp_sanitize.$$ ;;
    *) return 2 ;;
  esac
  # Fast early exit: do not rescan (and rewrite) the whole rc when there is
  # nothing for this pass to change. Only take it when the full pass would be
  # a byte-for-byte no-op (plain LF-terminated file, no CR, final newline).
  if [ -f "$crushrc" ] && ! grep -q "$CR" "$crushrc" \
     && { [ ! -s "$crushrc" ] || [ -z "$(tail -c 1 "$crushrc")" ]; }; then
    if [ "$mode" = remove ]; then
      grep -qF "mcp add $name" "$crushrc" || return 0
    else
      grep -qE '^[[:space:]]*(--args|--command|--timeout|--header|--url|--env)([[:space:]]|$)|\\[[:space:]]*$' "$crushrc" || return 0
    fi
  fi
  : > "$tmp"
  # the `|| [ -n ... ]` guard: bash read returns nonzero on a final line with
  # no trailing newline and the while body would silently DROP it - a crushrc
  # whose last line is `fi` (the central template ends without \n) would lose
  # it on every pass and leave a dangling `if` ("if' statement must end with
  # fi" at crush config load)
  while IFS= read -r line || [ -n "$line" ]; do
    # tolerate CRLF; detect continuations on a FULLY trimmed copy ("backslash
    # + trailing spaces" is a continuation - stripping ONE whitespace char
    # left "\ " in place and orphaned the continuation), but keep the
    # original trailing whitespace in the lines written back out
    line="${line%$CR}"
    trimmed="${line%"${line##*[![:space:]]}"}"
    # match a leading-whitespace-stripped copy: template entries inside an
    # `if` block are indented, and raw-line [[:space:]] glob arms are
    # unreliable against them (matching on the raw line either missed the
    # entry and left a duplicate, or ate the head as an "orphan fragment")
    stripped="${line#"${line%%[![:space:]]*}"}"
    if [ "$mode" = remove ]; then
      # Drop any existing entry registering MCP server $name so option
      # rewrites never stack duplicates on repeated starts, including ALL of
      # its backslash-continuation lines (deleting only the first line
      # orphaned the continuations as junk bash: "mcp add: unknown flag ...").
      if [ "$swallow" = 1 ]; then
        case "$trimmed" in
          *'\') ;;                 # pure continuation: swallow
          *) swallow=0 ;;          # entry terminator: swallow, done
        esac
        continue
      fi
      case "$stripped" in
        "mcp add $name "*|"mcp add $name")
          case "$trimmed" in *'\') swallow=1 ;; *) swallow=0 ;; esac
          ;;
        *) printf '%s\n' "$line" >> "$tmp" ;;
      esac
    else
      # sanitize: repairs an rc whose HEAD line ("mcp add openscad --type
      # stdio") of a backslash-continued entry is gone, orphaning the
      # continuation lines (failures like "mcp add: unknown flag network" -
      # the token got split mid-word). Also repairs editor-wrapped tokens
      # inside an entry: while an mcp add chain is open, the next line (even
      # a bare value like "168.1.252:3010") JOINS the previous line seamlessly.
      case "$stripped" in
        "mcp add "*)
          open=1
          prev_bs=0
          printf '%s\n' "$line" >> "$tmp"
          ;;
        "--args "*|"--command "*|"--timeout "*|\
"--header "*|"--url "*|"--env "*)
          # mcp-exclusive flag fragment: kept ONLY while an mcp add chain is
          # open (normal multi-line entry); with NO open head it is an orphan
          # from a pre-1.0.14 single-line delete -> drop it
          if [ "$open" = 1 ]; then
            printf '%s\n' "$line" >> "$tmp"
          else
            # log the fact only: an orphaned fragment can be an inlined
            # credential, and add-on logs are readable in the UI
            echo "[addon][INFO] removed an orphaned mcp flag fragment (content redacted)"
          fi ;;
        *)
          if [ "$open" = 1 ] && [ "$prev_bs" = 1 ]; then
            # continuation line: join onto the previous kept line (the
            # previous backslash was a seamless wrap - e.g. a token split
            # mid-word like "TCP:192." / "168.1.252:3010"). Trailing
            # whitespace AFTER the backslash is stripped too: the detector
            # above accepts "\ ", so the join must consume the same form or
            # the joined token keeps a literal backslash and space inside.
            last=$(tail -1 "$tmp" | sed 's/[[:space:]]*\\[[:space:]]*$//')
            sed -i '$d' "$tmp"
            printf '%s%s\n' "$last" "$line" >> "$tmp"
          else
            open=0
            printf '%s\n' "$line" >> "$tmp"
          fi ;;
      esac
      case "$trimmed" in
        *'\') prev_bs=1 ;;
        *) prev_bs=0 ;;
      esac
    fi
  done < "$crushrc"
  # Stage the rewrite NEXT TO the target and rename it into place. The old
  # `cat tmp > "$crushrc"` truncated the live config before the copy, so a
  # failed write (ENOSPC/EIO/interrupted boot) left it empty or partial and
  # the error was discarded: the next boot then kept the truncated file.
  if ! cp "$tmp" "$crushrc.new" 2>/dev/null; then
    echo "[addon][WARN] could not stage the rewritten crushrc - $crushrc left unchanged" >&2
    if [ -f "$crushrc.new" ]; then rm -f "$crushrc.new"; fi
    rm -f "$tmp"
    return 1
  fi
  if ! mv -f "$crushrc.new" "$crushrc" 2>/dev/null; then
    echo "[addon][WARN] could not replace $crushrc - original left unchanged" >&2
    rm -f "$crushrc.new" "$tmp"
    return 1
  fi
  rm -f "$tmp"
}
mcp_remove() { _mcp_rewrite remove "$1"; }
mcp_sanitize() { _mcp_rewrite sanitize; }

# ── MCP token env var name ───────────────────────────────────────────────
# Server names may contain '-' (run.sh accepts [A-Za-z0-9_-]), env var names
# may not: `export MCP_TOKEN_home-assistant=...` fails, which under run.sh's
# set -e aborted the whole boot, and the rc's $MCP_TOKEN_home-assistant
# expanded as $MCP_TOKEN_home followed by "-assistant". Map '-' to '_'.
mcp_token_var() { printf 'MCP_TOKEN_%s' "${1//-/_}"; }

# '-' and '_' both map onto '_', so two DIFFERENT server names can land on one
# variable (a-b and a_b -> MCP_TOKEN_a_b): the second export would silently
# overwrite the first and the wrong token would go to the wrong server.
# mcp_token_claim records which server owns each variable for this run;
# $1 = server name. Returns 1 (and warns) when a DIFFERENT name already owns
# the mapped variable - run.sh then skips that entry rather than send it a
# token meant for another server. The same name twice is not a collision.
# mcp_token_claims_reset starts a fresh run (run.sh calls it before its loop).
MCP_TOKVAR_OWNERS=""
mcp_token_claims_reset() { MCP_TOKVAR_OWNERS=""; }
mcp_token_claim() {
  _tc_var=$(mcp_token_var "$1")
  while IFS= read -r _tc_line; do
    case "$_tc_line" in
      "$_tc_var="*)
        if [ "${_tc_line#*=}" != "$1" ]; then
          echo "[addon][WARN] mcp_servers: '$1' and '${_tc_line#*=}' both map to \$${_tc_var} - token collision, '$1' skipped (rename one of them)" >&2
          return 1
        fi
        return 0 ;;
    esac
  done <<< "$MCP_TOKVAR_OWNERS"
  MCP_TOKVAR_OWNERS="${MCP_TOKVAR_OWNERS}${_tc_var}=$1"$'\n'
  return 0
}

# ── mcp_servers entry parsing ────────────────────────────────────────────
# One jq spawn per entry for every field. $1 = one entry's JSON text; result
# in the global array _mf (NUL-delimited read, so values may hold spaces):
#   _mf[0]=name [1]=url [2]=command [3]=token [4]=token_url [5]=timeout
#   [6]=argsok (1 = "args" absent or an array, 0 = present but NOT an array)
#   [7..]=args, one element each (empty strings kept, spaces kept)
# Embedded NULs are dropped so a value can never shift into the next field.
# Callers apply their own per-field strips and charset validation.
mcp_parse_entry() {
  mapfile -d '' -t -- _mf < <(printf '%s' "$1" | jq -j '
    [(.name // ""), (.url // ""), (.command // ""), (.token // ""),
     (.token_url // ""), (.timeout // ""),
     (if (.args // []) | type == "array" then 1 else 0 end)]
    + (.args // [] | if type == "array" then . else [] end)
    | .[] | (tostring | gsub("\u0000"; "")) + "\u0000"' 2>/dev/null)
}

# ── model slot rewiring ──────────────────────────────────────────────────
# Needs the global $crushrc (set by run.sh / tests).
apply_model_slot() {
  # $1 = slot (large|small), $2 = chosen model id ("" = keep config's choice).
  # Replaces ONLY the model id, preserving any trailing flags (effort etc.).
  [ -n "$2" ] || return 0
  if ! safe_model_id "$2"; then
    echo "[addon][WARN] crush_${1}_model failed charset validation (letters, digits and . _ : / @ + - only) - slot left unchanged" >&2
    return 0
  fi
  # Match an indented slot line too (a template may wrap it in an if-block)
  # and replace only the model-id field, preserving indentation and trailing
  # flags (e.g. --reasoning-effort). The old ^model anchor missed indented
  # lines and appended a second bare slot line.
  local lineno
  lineno=$(grep -nE "^[[:space:]]*model ${1}( |$)" "$crushrc" 2>/dev/null | head -1 | cut -d: -f1)
  if [ -n "$lineno" ]; then
    APPLY_LINE="$lineno" APPLY_SLOT="$1" APPLY_MODEL="$2" awk '
      function rewrite(line, slot, newid,   re, pre, rest) {
        re = "^[[:space:]]*model[[:space:]]+" slot "[[:space:]]+"
        if (match(line, re)) {
          pre = substr(line, 1, RLENGTH)
          rest = substr(line, RLENGTH + 1)
          if (rest ~ /^[^[:space:]]+/) sub(/^[^[:space:]]+/, newid, rest)
          else rest = newid (rest == "" ? "" : " " rest)
          return pre rest
        }
        re = "^[[:space:]]*model[[:space:]]+" slot "[[:space:]]*$"
        if (match(line, re)) return substr(line, 1, RLENGTH) " " newid
        return line
      }
      NR == ENVIRON["APPLY_LINE"] { print rewrite($0, ENVIRON["APPLY_SLOT"], ENVIRON["APPLY_MODEL"]); next }
      { print }' "$crushrc" > "$crushrc.tmp.$$" && mv -f "$crushrc.tmp.$$" "$crushrc" || {
        rm -f "$crushrc.tmp.$$"
        return 1
      }
  else
    printf '\nmodel %s %s\n' "$1" "$2" >> "$crushrc"
  fi
}

# ── third-party provider remap ───────────────────────────────────────────
# Needs the global $crushrc. $1 = the third-party provider id run.sh uses.
# The remap rewrites the PERSISTED rc, which is kept across starts (fallback
# rc, or a template kept after a failed fetch). Without an undo, switching
# provider back to ollama - or changing third_party_base_url - left the rc
# pointing at the OLD third-party host while run.sh exported a DIFFERENT key
# into it (the Ollama key, or the new third-party key): a credential sent to
# a host the operator no longer configured. provider_reset restores the
# ollama-cloud line first, so every start remaps from a clean state.
# provider_remap records each line's ORIGINAL base URL in a marker comment
# line just above it; provider_reset restores exactly that URL (per line) and
# deletes the marker. An rc remapped by an older add-on version has no marker;
# for those the old assumption applies (the URL was https://ollama.com/v1).
PROVIDER_URL_MARKER='# charm-crush:base-url-was '
# Both functions rewrite the ollama-cloud provider line STRUCTURALLY: the
# base-url token is located by position and its value spliced, so every
# quoting form a template may use ("...", '...', bare, --base-url=...) is
# handled. The old remap rewrote only the exact double-quoted default
# `--base-url "https://ollama.com/v1"`; a template using a different quoting
# style kept its ollama.com URL, and the third-party key (exported later as
# $OLLAMA_API_KEY) was then sent to ollama.com - the host the operator had
# just switched away from. provider_remap now also VERIFIES the rewritten
# line (exactly one base-url token, value == the configured URL) before the
# caller may activate the third-party provider; on any doubt the file is left
# untouched and remap fails.
#
# Shared parser (used by both passes): scan_base(S) sets bs (token start),
# bstart/bend (value bounds), bq (quote char, "" for bare) and bval, and
# returns 1 when a --base-url token is present. cut_comment(S) drops an
# unquoted trailing `# comment` so an inert `--base-url` mentioned in a
# comment is never mistaken for the effective flag.
# Shared parser used by both passes. scan_base(S) locates the base-url token
# outside any # comment and sets bstart/bend (value bounds), bq (the quote
# character, "" for a bare value) and bval; it returns 1 when the token is
# present. is_provider(S, PREFIX) is the anchored provider-line test
# ([ \t]* then PREFIX then space/tab/end) written without a regex `$` inside
# an alternative, which not every awk anchors the same way (busybox's does
# not). splice_url keeps the original quoting style; a bare value is
# re-quoted because the URL carries ?&=, which are shell operators unquoted.
_provider_rewrite() {
  _pr_mode=$1 _pr_id=$2 _pr_url=${3:-}
  if [ "$_pr_mode" = reset ] && ! grep -qF -- "$_pr_id" "$crushrc" 2>/dev/null; then
    return 0
  fi
  _pr_tmp="$crushrc.tmp.$$"
  PR_MODE="$_pr_mode" PR_ID="$_pr_id" PR_URL="$_pr_url" PR_MARK="$PROVIDER_URL_MARKER" awk '
    function cut_comment(s,   i, n, ch, q) {
      n = length(s); q = ""
      for (i = 1; i <= n; i++) {
        ch = substr(s, i, 1)
        if (q != "") { if (ch == q) q = "" }
        else if (ch == "\"" || ch == "\047") q = ch
        else if (ch == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[[:space:]]/)) return substr(s, 1, i - 1)
      }
      return s
    }
    function scan_base(s,   off, i, n, j, k, q) {
      bs = 0; n = length(s); off = 1
      while ((i = index(substr(s, off), "--base-url")) > 0) {
        i = off + i - 1
        if (i > 1 && substr(s, i - 1, 1) !~ /[[:space:]]/) { off = i + 10; continue }
        j = i + 10
        if (substr(s, j, 1) ~ /[[:space:]]/) {
          while (substr(s, j, 1) ~ /[[:space:]]/) j++
        } else if (substr(s, j, 1) != "=") { off = i + 10; continue }
        if (substr(s, j, 1) == "=") { j++; while (substr(s, j, 1) ~ /[[:space:]]/) j++ }
        q = substr(s, j, 1)
        if (q == "\"" || q == "\047") {
          k = j + 1
          while (k <= n && substr(s, k, 1) != q) k++
          if (k > n) { off = i + 10; continue }
          bstart = j + 1; bend = k - 1; bq = q
        } else {
          k = j
          while (k <= n && substr(s, k, 1) !~ /[[:space:]]/) k++
          bstart = j; bend = k - 1; bq = ""
        }
        bs = i; bval = substr(s, bstart, bend - bstart + 1)
        return 1
      }
      return 0
    }
    # count_base counts base-url TOKENS outside quotes (an unterminated value
    # counts too, so a malformed line is never "repaired" into two tokens).
    function count_base(s,   i, n, ch, q, c, nx) {
      i = 1; n = length(s); q = ""; c = 0
      while (i <= n) {
        ch = substr(s, i, 1)
        if (q != "") { if (ch == q) q = ""; i++; continue }
        if (ch == "\"" || ch == "\047") { q = ch; i++; continue }
        if (substr(s, i, 10) == "--base-url") {
          nx = substr(s, i + 10, 1)
          if ((i == 1 || substr(s, i - 1, 1) ~ /[[:space:]]/) && (nx == "" || nx == "=" || nx ~ /[[:space:]]/)) {
            c++; i += 10; continue
          }
        }
        i++
      }
      return c
    }
    function is_provider(s, pfx,   t, c) {
      t = s
      sub(/^[ \t]+/, "", t)
      if (substr(t, 1, length(pfx)) != pfx) return 0
      c = substr(t, length(pfx) + 1, 1)
      return (c == "" || c == " " || c == "\t")
    }
    function pfx_pos(s,   t) {
      t = s
      match(t, /^[ \t]*/)
      return RLENGTH + 1
    }
    function splice_url(line, u,   pre, post) {
      pre = substr(line, 1, bstart - 1); post = substr(line, bend + 1)
      if (bq == "") return pre "\"" u "\"" post
      return pre u post
    }
    BEGIN {
      mode = ENVIRON["PR_MODE"]; id = ENVIRON["PR_ID"]
      url = ENVIRON["PR_URL"]; mark = ENVIRON["PR_MARK"]
      pcnt = 0; bad = 0; have = 0; def = "https://ollama.com/v1"
    }
    {
      line = $0
      if (mode == "reset") {
        # per-line markers: a marker applies only to the provider line right
        # below it, so two entries remapped from different template URLs each
        # restore their own value (the old code applied the FIRST marker to
        # every provider line and then deleted all of them)
        if (substr(line, 1, length(mark)) == mark) {
          pending = substr(line, length(mark) + 1); have = 1; next
        }
        if (is_provider(line, "provider add " id)) {
          u = have ? pending : def; have = 0
          probe = cut_comment(line)
          if (scan_base(probe)) line = splice_url(line, u)
          else if (count_base(probe) > 0) bad = 1
          else {
            p = pfx_pos(line); plen = length("provider add " id)
            line = substr(line, 1, p - 1) "provider add " id " --base-url \"" u "\"" substr(line, p + plen)
          }
          p = pfx_pos(line); plen = length("provider add " id)
          line = substr(line, 1, p - 1) "provider add ollama-cloud" substr(line, p + plen)
        } else {
          gsub(id "/", "ollama-cloud/", line)
        }
        print line
        next
      }
      if (is_provider(cut_comment(line), "provider add ollama-cloud")) {
        # record the ORIGINAL URL (any quoting form) so reset can restore it
        if (scan_base(cut_comment(line))) { print mark bval; line = splice_url(line, url) }
        else {
          # no base-url token: the provider would fall back to ollama.com -
          # exactly where the third-party key must not go. Add the token
          # right after the provider name, never after a trailing comment.
          p = pfx_pos(line); plen = length("provider add ollama-cloud")
          line = substr(line, 1, p - 1) "provider add ollama-cloud --base-url \"" url "\"" substr(line, p + plen)
        }
        p = pfx_pos(line); plen = length("provider add ollama-cloud")
        line = substr(line, 1, p - 1) "provider add " id substr(line, p + plen)
        pcnt++
        # verify the line as it will be written: exactly one base-url token,
        # and its value is the configured URL
        check = cut_comment(line)
        if (count_base(check) != 1) bad = 1
        else if (!scan_base(check)) bad = 1
        else if (bval != url) bad = 1
      } else {
        gsub(/ollama-cloud\//, id "/", line)
      }
      print line
    }
    END {
      if (bad) exit 4
      if (mode == "remap" && pcnt == 0) exit 3
    }' "$crushrc" > "$_pr_tmp"
  _pr_rc=$?
  if [ "$_pr_rc" -ne 0 ]; then
    rm -f "$_pr_tmp"
    case $_pr_rc in
      3) echo "[addon][WARN] provider_remap: no remappable \"provider add ollama-cloud\" line in the crushrc - the third-party remap cannot be applied safely" >&2 ;;
      4) echo "[addon][WARN] provider_remap/provider_reset: the rewritten provider line failed verification (unterminated quote, repeated --base-url, or a URL that is not the configured one) - $crushrc left unchanged" >&2 ;;
      *) echo "[addon][WARN] could not rewrite $crushrc (awk exit $_pr_rc) - left unchanged" >&2 ;;
    esac
    return 1
  fi
  if ! mv -f "$_pr_tmp" "$crushrc" 2>/dev/null; then
    echo "[addon][WARN] could not replace $crushrc - original left unchanged" >&2
    rm -f "$_pr_tmp"; return 1
  fi
}
provider_reset() { _provider_rewrite reset "$1" ""; }
# $1 = third-party provider id, $2 = base URL (caller has safe_url-checked
# it: no # & \ " $ or backtick). Returns non-zero - leaving the crushrc
# untouched - when the file has no remappable ollama-cloud provider line or
# the rewritten line fails verification; run.sh then must NOT activate the
# third-party key.
provider_remap() { _provider_rewrite remap "$1" "$2"; }
# Model ids from options/env name the ollama-cloud provider by default; when
# the third-party remap is active they must follow it, or the slot is set to
# a provider the rc no longer registers. $1 = model id, $2 = provider id.
tp_model_id() {
  case "$1" in
    ollama-cloud/*) printf '%s/%s' "$2" "${1#ollama-cloud/}" ;;
    *) printf '%s' "$1" ;;
  esac
}

# ── deep model registration ──────────────────────────────────────────────
# Needs the global $crushrc. $1 = model id (caller has safe_text-checked it).
# Appends a `model add` for $1 unless the rc already registers it, under
# either the full id or a bare id after some provider prefix. The old check
# was `^model add .*/ID`, which demands a '/' BEFORE the whole id: a full id
# like ollama-cloud/glm-5.3 (the option default) never matched its own
# registration, so the line was appended again on EVERY start, and the late
# metadata-less re-registration followed the rc's full one. Indented lines
# (template `if` blocks) count as registered too. The appended registration
# carries --default-max-tokens for the same reason every built-in one does:
# a slot selected by id gets no flags from apply_model_slot, and no output
# limit breaks session title generation ("max_tokens must be positive, got: 0").
register_deep_model() {
  _deep_esc=$(printf '%s' "$1" | sed 's/[.[\\*+^$()|?{]/\\&/g')
  grep -qE "^[[:space:]]*model add (.*/)?$_deep_esc( |$)" "$crushrc" 2>/dev/null || \
    printf '\nmodel add %s --default-max-tokens 131072 --can-reason true --reasoning-effort max\n' "$1" >> "$crushrc"
}

# ── ttyd / ingress gate ──────────────────────────────────────────────────
# The Supervisor's ingress proxy lives at a fixed address on the hassio
# network and is the ONLY legitimate client of this add-on's ingress port.
# That address belongs to the SUPERVISOR container, not to this one, so ttyd
# cannot bind to it (bind(2) -> EADDRNOTAVAIL); the gate is therefore a
# source-address allowlist on the listener the Supervisor connects to.
INGRESS_ADDR=172.30.32.2    # Supervisor ingress proxy (fixed by the Supervisor)
INGRESS_PORT=7681           # config.yaml ingress_port - what the Supervisor dials
TTYD_BACKEND_ADDR=127.0.0.1 # ttyd itself is loopback-only
TTYD_BACKEND_PORT=7682      # loopback port ttyd really listens on

# Prints the socat argv (one word per line) of the gate: accept only
# $INGRESS_ADDR on $INGRESS_PORT and relay raw TCP (HTTP + WebSocket) to ttyd.
ingress_gate_args() {
  printf '%s\n' \
    "TCP4-LISTEN:${INGRESS_PORT},fork,reuseaddr,range=${INGRESS_ADDR}/32" \
    "TCP4:${TTYD_BACKEND_ADDR}:${TTYD_BACKEND_PORT}"
}

# Prints the ttyd argv (one word per line) up to and including the shell
# command. $1 font size, $2 JSON theme object (ttyd parses -t values as JSON;
# a non-object value is dropped by the client's option merge), rest = shell
# command words. Listens on loopback only; --auth-header stays as defense in
# depth.
ttyd_args() {
  _ta_font=$1 _ta_colors=$2
  shift 2
  printf '%s\n' \
    --interface "$TTYD_BACKEND_ADDR" --port "$TTYD_BACKEND_PORT" \
    --writable --ping-interval 30 --max-clients 5 \
    --auth-header X-Hass-Source \
    -t "fontSize=${_ta_font}" \
    -t fontFamily=Monaco,Consolas,monospace \
    -t macOptionClickForcesSelection=true \
    -t scrollback=20000 \
    -t "theme=${_ta_colors}" \
    "$@"
}

# ── touch bar (web-terminal key bar, touch_bar option) ─────────────────────
# The add-on can serve ttyd a CUSTOM index page (ttyd 1.7+ --index): the page
# generated here is ttyd's own embedded client page with the touch-bar script
# spliced in before </body>. The bar (rootfs/touchbar.js, copied to
# /usr/local/share/) adds Ctrl/Alt/Tab (latching) and Esc/Del/Paste (one-shot)
# for touch screens, composing latches at the WebSocket send layer.
#
# touchbar_inject SRC_HTML BAR_JS THEME OUT_HTML [OFFSET] [DEBUG] [NOBAR] [AUTOCOPY]
#   SRC = ttyd's embedded client page (extracted at BUILD time by the
#         Dockerfile from the pinned binary), BAR_JS = touchbar.js,
#   THEME = dark|light (mismatching values fall back to dark),
#   OUT = generated page,
#   OFFSET = optional integer px added to the keyboard lift (touch_bar_offset),
#   DEBUG = "1" draws the viewport diagnostic line (touch_bar_debug),
#   NOBAR = "1" keeps only the always-on clipboard helpers and mounts no bar
#           (touch_bar off), so OSC 52 copy still works without the bar.
# Pure file -> file: no network, no /data. Fails (rc 1) if inputs are missing
# or unreadable, if SRC already carries this add-on's prelude (never inject
# twice), or if the spliced output lacks the prelude marker (then OUT is
# removed). The splice point search is inside the WHOLE page string, not
# line-by-line, so a minified single-line page still splices correctly; when
# </body> is absent, </html> is tried, then the prelude is appended.
touchbar_inject() {
  _ti_src=$1 _ti_bar=$2 _ti_theme=$3 _ti_out=$4
  [ -n "$_ti_src" ] && [ -r "$_ti_src" ] || return 1
  [ -n "$_ti_bar" ] && [ -r "$_ti_bar" ] || return 1
  [ -n "$_ti_out" ] || return 1
  case "$_ti_theme" in dark|light) ;; *) _ti_theme=dark ;; esac
  _ti_off=$(touchbar_offset_clamp "${5:-0}")
  _ti_dbg=
  [ "${6:-}" = "1" ] && _ti_dbg=',"debug":1'
  [ "${7:-}" = "1" ] && _ti_dbg="$_ti_dbg"',"bar":0'
  [ "${8:-}" = "1" ] && _ti_dbg="$_ti_dbg"',"autocopy":1'
  grep -q '__HASSBAR' "$_ti_src" 2>/dev/null && return 1
  awk -v theme="$_ti_theme" -v off="$_ti_off" -v dbg="$_ti_dbg" '
    NR==FNR { if (NR > 1) bar = bar "\n"; bar = bar $0; next }
    { page = page $0 "\n" }
    END {
      pre = "<script>window.__HASSBAR={\"theme\":\"" theme "\",\"offset\":" off dbg "};</script>" \
            "<script>" bar "</script>"
      i = index(page, "</body>")
      if (i == 0) i = index(page, "</html>")
      if (i > 0) {
        printf "%s", substr(page, 1, i - 1) pre substr(page, i)
      } else {
        printf "%s", page pre
      }
    }
  ' "$_ti_bar" "$_ti_src" > "$_ti_out"
  grep -q 'window\.__HASSBAR={"theme"' "$_ti_out" 2>/dev/null || { rm -f "$_ti_out"; return 1; }
}

# touchbar_offset_clamp VALUE -> prints an integer in [-400, 400].
# touch_bar_offset nudges the bar against phones/browsers that report a
# keyboard height we cannot derive exactly (a resting black band under the
# keys = negative, keys hidden behind the keyboard = positive). Anything not
# a plain integer (or out of range) becomes 0 / a clamped value - the value is
# spliced into the generated page, so it must never carry other characters.
touchbar_offset_clamp() {
  case "${1:-}" in
    '') echo 0; return 0 ;;
    -*) _to_neg=1; _to_n=${1#-} ;;
    *) _to_neg=0; _to_n=$1 ;;
  esac
  case "$_to_n" in
    ''|*[!0-9]*) echo 0; return 0 ;;
  esac
  [ "${#_to_n}" -le 4 ] || { echo 0; return 0; }
  _to_n=$((10#$_to_n))
  [ "$_to_n" -le 400 ] || _to_n=400
  if [ "$_to_n" -eq 0 ]; then echo 0; return 0; fi
  if [ "$_to_neg" = "1" ]; then echo "-$_to_n"; else echo "$_to_n"; fi
}

# apply_reasoning_effort SLOT EFFORT: set --reasoning-effort EFFORT on the
# `model SLOT` line of $crushrc (replacing any earlier value). Only the slot
# named is touched: run.sh passes `large`, so the cheap helper (`small`) keeps
# its own effort.
# The old implementation built a sed s#^LINE$#...# program with the whole rc
# line interpolated: a line carrying '#' ended the s### expression (sed error,
# silently swallowed by `|| true`, so the effort was never applied) and a line
# carrying '&' had it expanded to the whole match. It also always moved the
# flag to the end of the line, i.e. behind any trailing comment. The line is
# now addressed by NUMBER and rewritten by awk, so no part of the rc is ever
# parsed as sed syntax; the flag stays before a trailing comment.
apply_reasoning_effort() {
  local slot=$1 effort=$2 lineno
  case $effort in
    low|high|max) ;;
    *) echo "[addon][WARN] apply_reasoning_effort: unsupported effort '$effort' - slot $slot left unchanged" >&2; return 1 ;;
  esac
  # Accept an indented `model SLOT` line too: a central template may wrap it
  # in an `if` block. Warn when there is none instead of silently reporting
  # success (run.sh logs "model defaults applied" right after this).
  lineno=$(grep -nE "^[[:space:]]*model ${slot} " "$crushrc" | head -1 | cut -d: -f1)
  if [ -z "$lineno" ]; then
    echo "[addon][WARN] apply_reasoning_effort: no 'model $slot' line in $crushrc - reasoning effort not applied" >&2
    return 0
  fi
  APPLY_LINE="$lineno" APPLY_EFFORT="$effort" awk '
    # index of an unquoted # comment (at line start or after whitespace), 0 if none
    function comment_at(s,   i, n, ch, q) {
      n = length(s); q = ""
      for (i = 1; i <= n; i++) {
        ch = substr(s, i, 1)
        if (q != "") { if (ch == q) q = "" }
        else if (ch == "\"" || ch == "\047") q = ch
        else if (ch == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[[:space:]]/)) return i
      }
      return 0
    }
    NR == ENVIRON["APPLY_LINE"] {
      eff = ENVIRON["APPLY_EFFORT"]
      cp = comment_at($0)
      body = cp ? substr($0, 1, cp - 1) : $0
      tail = cp ? substr($0, cp) : ""
      if (match(body, /--reasoning-effort[ \t]+[^ \t]+/)) {
        body = substr(body, 1, RSTART - 1) "--reasoning-effort " eff substr(body, RSTART + RLENGTH)
      } else if (match(body, /--reasoning-effort[ \t]*$/)) {
        body = substr(body, 1, RSTART - 1) "--reasoning-effort " eff
      } else {
        sub(/[ \t]+$/, "", body)
        body = body " --reasoning-effort " eff
        if (tail != "") body = body " "
      }
      print body tail
      next
    }
    { print }' "$crushrc" > "$crushrc.tmp.$$" || {
    echo "[addon][WARN] apply_reasoning_effort: could not rewrite $crushrc - left unchanged" >&2
    rm -f "$crushrc.tmp.$$"; return 1
  }
  mv -f "$crushrc.tmp.$$" "$crushrc" || { rm -f "$crushrc.tmp.$$"; return 1; }
}

# discover_models_apply true|false: flip every `--discover-models` flag in the
# add-on's own rc. `true` also repairs a legacy fallback rc written before the
# flag existed (appends it to the provider lines).
discover_models_apply() {
  if [ "$1" = false ]; then
    sed -i 's/--discover-models true/--discover-models false/g' "$crushrc"
  else
    sed -i 's/--discover-models false/--discover-models true/g' "$crushrc"
    if ! grep -q -- '--discover-models true' "$crushrc"; then
      sed -i 's#--api-key "\$OLLAMA_API_KEY"$#& --discover-models true#' "$crushrc"
      sed -i 's#--type ollama --base-url "\$LOCAL_OLLAMA_URL"$#& --discover-models true#' "$crushrc"
    fi
  fi
}

# config_version_verdict CONFIG_FETCH CRUSHRC_FETCHED INSTALLED CENTRAL: print
# the config-version verdict line for the add-on log. run.sh calls this from a
# BACKGROUND subshell (EFF-3), so the strings live here where they can be
# unit-tested without a five-second fetch. INSTALLED is the template's own
# `# config-version:` stamp (may be empty), CENTRAL the published
# /config.version (empty when the fetch did not run or failed).
config_version_verdict() {
  local fetch="$1" fetched="$2" installed="$3" central="$4"
  if [ "$fetch" != 1 ]; then
    echo "[addon] central config not in use - no config-version to check"
  elif [ -n "$central" ] && [ "$central" = "$installed" ]; then
    echo "[addon] crush config-version ${central} - current"
  elif [ -n "$central" ] && [ "$fetched" = 1 ]; then
    echo "[addon][WARN] config-version mismatch: central=${central} template=${installed:-none} - /config.version and the crushrc template are OUT OF SYNC (bump both together)"
  elif [ -n "$central" ]; then
    echo "[addon][WARN] crushrc kept from a previous start (fetch failed) and it is STALE: central config-version=${central}, installed=${installed:-none} - will retry next start"
  else
    echo "[addon][WARN] central config-version unreachable - installed stamp: ${installed:-none}"
  fi
}

# ── pinned hashes and versions ───────────────────────────────────────────
# is_sha256 VALUE: exactly 64 hex characters (either case).
is_sha256() { [[ $1 =~ ^[0-9A-Fa-f]{64}$ ]]; }

# file_sha256 FILE: print the lowercase hex SHA-256 of FILE.
file_sha256() { sha256sum "$1" | cut -d' ' -f1 | tr 'A-F' 'a-f'; }

# sha256_matches FILE EXPECTED: 0 only if EXPECTED is a valid hash equal to
# FILE's SHA-256 (case-insensitive).
sha256_matches() {
  is_sha256 "$2" || return 1
  [ "$(file_sha256 "$1")" = "$(printf '%s' "$2" | tr 'A-F' 'a-f')" ]
}

# version_gt A B: 0 when dotted-number version A is strictly newer than B.
# Both must be digits and dots only; anything else returns 1 (no update).
version_gt() {
  local IFS=. a b i x y
  case "$1$2" in ""|*[!0-9.]*) return 1 ;; esac
  [ -n "$1" ] && [ -n "$2" ] || return 1
  read -ra a <<< "$1"; read -ra b <<< "$2"
  for ((i = 0; i < ${#a[@]} || i < ${#b[@]}; i++)); do
    x=$((10#${a[i]:-0})); y=$((10#${b[i]:-0}))
    [ "$x" -gt "$y" ] && return 0
    [ "$x" -lt "$y" ] && return 1
  done
  return 1
}

# ── one-time move of the persisted data ──────────────────────────────────
# persist_migrate OLD NEW MARKER: copies OLD into NEW without overwriting
# anything already in NEW, leaves OLD in place, and writes MARKER so it never
# runs twice. Prints what it did (one line per step) for the add-on log. If a
# file in NEW shadows a different file in OLD the copy is INCOMPLETE: it logs
# the shadows, writes MARKER (spending the one-time import so a path planted in
# the shared OLD afterwards is never imported) and returns 1 so the start is
# flagged. Retrying needs the operator to delete MARKER deliberately.
# MARKER is written on the FIRST start even when OLD does not exist yet:
# OLD lives under the shared /homeassistant mount, which any add-on with
# homeassistant_config:rw can write. Without a marker, a directory planted
# AFTER first boot would be imported into the private, root-only config on a
# later start (its `env` is sourced and its `crushrc` executed as root).
persist_migrate() {
  local old=$1 new=$2 marker=$3 bad
  [ -e "$marker" ] && return 0
  if [ ! -d "$old" ]; then
    mkdir -p "$new" || { echo "[addon][ERROR] cannot create $new - the legacy import cannot be disabled"; return 1; }
    if ! date -u +%Y-%m-%dT%H:%M:%SZ > "$marker"; then
      echo "[addon][ERROR] cannot write $marker - a later-created $old could still be imported"
      return 1
    fi
    return 0
  fi
  mkdir -p "$new" || { echo "[addon][ERROR] cannot create $new - old data in $old not migrated"; return 1; }
  if cp -a -n "$old"/. "$new"/ 2>/dev/null; then
    # `cp -n` exits 0 even when it SKIPPED a destination file that already
    # exists, so its exit status alone cannot mean "everything was copied".
    # The next boot writes add-on defaults into $new (after run.sh's `|| true`),
    # and a later retry would then skip those same names and still exit 0 -
    # marking the move complete while the real crushrc/env/session data was
    # never imported (and telling the operator to delete the only full copy).
    # Verify every regular file really is present, byte for byte, first.
    bad=$(
      # cp -a also copies symlinks, FIFOs, sockets and device nodes, while
      # find -type f below ignores them. A legacy tree holding a symlinked
      # crushrc/env (or a FIFO) would therefore be declared migrated while
      # run.sh later read/executed the link as root or blocked forever on the
      # FIFO. Remove the copy cp just made (never a directory, never a regular
      # file that already existed) and report the entry: the import is
      # incomplete, the attempt is recorded as spent, and only a deliberate
      # operator re-run (delete the marker) reads the legacy tree again.
      find "$old" ! -type f ! -type d -print0 | while IFS= read -r -d '' f; do
        rel=${f#"$old"/}
        # -L must come FIRST: a symlink to an EXISTING directory makes
        # `[ -d "$new/$rel" ]` true (it follows the link), which used to keep
        # the copied symlink and made every retry report it again.
        if [ -L "$new/$rel" ]; then
          rm -rf "$new/$rel" 2>/dev/null || true
        elif [ -d "$new/$rel" ]; then
          :
        elif [ -e "$new/$rel" ] && [ ! -f "$new/$rel" ]; then
          rm -rf "$new/$rel" 2>/dev/null || true
        fi
        printf '%s (not a regular file)\n' "$rel"
      done
      find "$old" -type f -print0 | while IFS= read -r -d '' f; do
        rel=${f#"$old"/}
        if [ ! -f "$new/$rel" ] || ! cmp -s "$f" "$new/$rel"; then
          printf '%s\n' "$rel"
        fi
      done
    )
    if [ -n "$bad" ]; then
      echo "[addon][ERROR] copy from $old to $new is INCOMPLETE - these entries already exist in $new with different content, or are not regular files, and were NOT imported:" >&2
      printf '%s\n' "$bad" | sed 's/^/    /' >&2
      # Close the shared tree as an import source NOW. $old lives under
      # /homeassistant, which other add-ons can write: a retry would re-read it
      # and import (then source/execute as root) anything planted there after
      # this start. Writing MARKER spends the one-time import, so only a
      # deliberate operator re-run (delete the marker) can read $old again.
      if ! date -u +%Y-%m-%dT%H:%M:%SZ > "$marker"; then
        echo "[addon][ERROR] cannot write $marker - a later-created $old could still be imported on the next start" >&2
      fi
      echo "[addon][ERROR] the move will NOT be retried automatically and nothing in $old was deleted. To finish the import, remove the listed '(not a regular file)' entries from $old (every retry copies them again), move the conflicting entries in $new aside, then delete $marker and restart." >&2
      return 1
    fi
    date -u +%Y-%m-%dT%H:%M:%SZ > "$marker"
    echo "[addon][NOTICE] data migrated: copied $old to $new (nothing in $new was overwritten)"
    echo "[addon][NOTICE] the old copy in $old was left in place; delete it once you have checked the new one. It is no longer read."
  else
    echo "[addon][ERROR] copy from $old to $new failed - will retry on the next start"
    return 1
  fi
}

# persist_reject_specials PATH...: defense in depth for a persisted tree whose
# marker already exists (an older build's import did not reject symlinks/FIFOs,
# and /config can be written by other add-ons). A symlink or other non-regular
# entry at a path run.sh sources, executes or reads as root is removed before
# it can be used; plain directories and regular files are kept untouched.
persist_reject_specials() {
  local p
  for p in "$@"; do
    if [ -L "$p" ] || { [ -e "$p" ] && [ ! -f "$p" ] && [ ! -d "$p" ]; }; then
      echo "[addon][WARN] $p is not a regular file (symlink/FIFO/device) - refusing to use it and removing it" >&2
      rm -rf "$p" 2>/dev/null || true
    fi
  done
  return 0
}

# keyfile_value FILE: the OLLAMA_API_KEY= line of FILE with any trailing CR
# removed. A key endpoint behind a CRLF proxy would otherwise persist and
# re-export a value ending in CR, which Go's net/http refuses as a header
# value; a stored CR then differs from the cleaned value, so the caller's
# comparison notices it and rewrites the file.
keyfile_value() {
  grep -m1 '^OLLAMA_API_KEY=' "$1" 2>/dev/null | tr -d '\r'
}
