#!/usr/bin/env bash
# Secret scan for the whole tree (REUSE-3).
#
# The old inline scan only knew a few provider prefixes, so keys that gitleaks
# or detect-secrets would catch (Anthropic API keys, GitHub user/server/refresh
# tokens, AWS access-key ids, Google API keys, Slack tokens, PEM private keys)
# passed unnoticed. The provider patterns live here, next to the RFC 1918
# private-address check, and CI just runs this script.
#
# Every tracked text file is scanned (-I skips binaries such as the png
# icons), including this script, the workflow and the dotfiles. Patterns are
# written so their own source text does not match: a bracketed class character
# (`gh[pousr]_`, `AK[I]A`, `AIz[a]`, `xox[baprs]`, `KE[Y]`) breaks the literal.
#
# One documented exception: the Supervisor ingress proxy address is a fixed
# constant of Home Assistant itself (lib.sh INGRESS_ADDR), not a
# deployment-specific host. A hit line has only that exact constant (with its
# octet guard) stripped and is re-checked; anything else on the line still
# fails. There is no whole-line exemption.
set -u

# RFC 5737 documentation ranges (192.0.2.0/24, 198.51.100.0/24, 203.0.113.0/24)
# are not RFC 1918, so test fixtures using them pass. The octet guard keeps
# version-like strings (1.10.0.0.1) out.
PRIV='(^|[^0-9.])(10\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])|192\.168)\.[0-9]{1,3}\.[0-9]{1,3}([^0-9]|$)'
KEYS='sk-ant-api[0-9]{2}-[A-Za-z0-9_-]{30,}'
KEYS="$KEYS|sk-or-[a-z0-9-]{20}"
KEYS="$KEYS|gh[pousr]_[A-Za-z0-9]{30,}"
KEYS="$KEYS|github_pat_[A-Za-z0-9_]{22,}"
KEYS="$KEYS|AK[I]A[0-9A-Z]{16}"
KEYS="$KEYS|AS[I]A[0-9A-Z]{16}"
KEYS="$KEYS|AIz[a][0-9A-Za-z_-]{35}"
KEYS="$KEYS|xox[baprs]-[0-9A-Za-z-]{10,}"
KEYS="$KEYS|-----BEGIN [A-Z0-9 ]*PRIVATE KE[Y]-----"
PAT="$KEYS|$PRIV"
# the only accepted fixed constant (Supervisor ingress proxy address)
ALLOW='172\.30\.32\.2([^0-9]|$)'

fail=0
files=()
if [ "${1:-}" = "--file" ]; then
  shift
  [ "$#" -gt 0 ] || { echo 'usage: secret_scan.sh [--file FILE...]' >&2; exit 2; }
  files=("$@")
else
  cd "$(git rev-parse --show-toplevel 2>/dev/null)" || { echo 'not in a git repository' >&2; exit 2; }
  mapfile -d '' -t files < <(git ls-files -z)
  # FAIL CLOSED: a git failure (dubious ownership, broken index) or an empty
  # index used to leave the array empty, and `grep` with no file arguments
  # reads stdin, so the script reported "no secrets" without scanning.
  if [ "${#files[@]}" -eq 0 ]; then
    echo '::error::secret scan: git ls-files returned no tracked files (scan cannot run)' >&2
    exit 2
  fi
fi
hits=$(mktemp) || { echo '::error::secret scan: cannot create a temp file' >&2; exit 2; }
grep -InE -e "$PAT" "${files[@]}" > "$hits"
grep_rc=$?
# 0 = matches, 1 = no matches; anything higher (2) means grep could not read
# its input, and reporting "no secrets" then would be a false pass.
if [ "$grep_rc" -gt 1 ]; then
  echo "::error::secret scan: grep failed (exit $grep_rc) - refusing to report success" >&2
  rm -f "$hits"
  exit 2
fi
while IFS= read -r hit; do
  rest=$(printf '%s\n' "$hit" | sed -E "s/${ALLOW}/\\1/g")
  if printf '%s\n' "$rest" | grep -qE -e "$PAT"; then
    printf '%s\n' "$hit"
    fail=1
  fi
done < "$hits"
rm -f "$hits"

if [ "$fail" -ne 0 ]; then
  echo '::error::Secret- or private-address-looking strings found (listed above)'
  exit 1
fi
echo 'no secrets'
