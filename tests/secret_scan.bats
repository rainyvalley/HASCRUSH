#!/usr/bin/env bats
# .github/scripts/secret_scan.sh: provider key formats and the RFC 1918 check
# (REUSE-3). Fixtures are assembled at runtime so this file, which is itself
# scanned, never contains a matching literal.

ROOT="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"
SCAN="$ROOT/.github/scripts/secret_scan.sh"

setup() { TMP="$(mktemp -d)"; }
teardown() { rm -rf "$TMP"; }

detects() { printf '%s\n' "$1" > "$TMP/f"; run bash "$SCAN" --file "$TMP/f"; [ "$status" -eq 1 ]; }

# Addresses are assembled from separate octets so this file (which the scan
# also reads) never contains a matching private literal.
private_addr() { printf '%s.%s.%s.%s' "$1" "$2" "$3" "$4"; }

@test "fails closed when git lists no tracked files" {
  # A broken index/dubious ownership used to leave the array empty and the
  # script reported "no secrets" after scanning nothing.
  mkdir -p "$TMP/bin" "$TMP/repo"
  cat > "$TMP/bin/git" <<'EOF'
#!/bin/sh
case "$1" in
  rev-parse) pwd; exit 0 ;;
  ls-files) exit 1 ;;
esac
exit 1
EOF
  chmod +x "$TMP/bin/git"
  cd "$TMP/repo"
  PATH="$TMP/bin:$PATH"
  run bash "$SCAN"
  [ "$status" -eq 2 ]
  [[ "$output" == *"no tracked files"* ]]
  [[ "$output" != *"no secrets"* ]]
}

@test "fails closed when grep cannot read its input" {
  # a directory passed to --file makes grep exit 2; the script must not fall
  # through to the success line
  run bash "$SCAN" --file "$TMP"
  [ "$status" -eq 2 ]
  [[ "$output" == *"grep failed"* ]]
  [[ "$output" != *"no secrets"* ]]
}

@test "the tracked tree is clean" {
  cd "$ROOT"
  run bash "$SCAN"
  [ "$status" -eq 0 ]
  [[ "$output" == *"no secrets"* ]]
}

@test "Anthropic, OpenRouter, GitHub, AWS, Google, Slack and PEM keys are detected" {
  fill() { printf "%${2}s" | tr ' ' "$1"; }
  detects "key=sk-ant-api03-$(fill a 40)"
  detects "key=sk-or-$(fill a 30)"
  detects "key=ghp_$(fill a 36)"
  detects "key=ghu_$(fill a 36)"
  detects "key=ghs_$(fill a 36)"
  detects "key=ghr_$(fill a 36)"
  detects "key=github_pat_$(fill a 30)"
  detects "key=AKIA$(fill A 16)"
  detects "key=ASIA$(fill B 16)"
  detects "key=AIza$(fill C 35)"
  detects "key=xoxb-$(fill 9 12)"
  printf -- '-----BEGIN %s PRIVATE %s-----\n' RSA KEY > "$TMP/pem"
  run bash "$SCAN" --file "$TMP/pem"
  [ "$status" -eq 1 ]
}

@test "short lookalikes (test fixtures) are not flagged" {
  printf '%s\n' 'ghp_abcdefghijklmnop=tail' 'sk-ant-api03-ABCDEF1234567890==' 'sk-ant-oat-not-a-key' \
    > "$TMP/f"
  run bash "$SCAN" --file "$TMP/f"
  [ "$status" -eq 0 ]
}

@test "RFC 1918 addresses are flagged; RFC 5737 documentation ranges are not" {
  detects "host=$(private_addr 192 168 1 5)"
  detects "host=$(private_addr 10 0 0 7)"
  detects "host=$(private_addr 172 16 4 2)"
  printf '%s\n' 'host=192.0.2.10' 'host=198.51.100.4' 'host=203.0.113.9' > "$TMP/f"
  run bash "$SCAN" --file "$TMP/f"
  [ "$status" -eq 0 ]
}

@test "only the fixed ingress proxy address is exempt, and never a whole line" {
  printf '%s\n' 'INGRESS_ADDR=172.30.32.2' > "$TMP/f"
  run bash "$SCAN" --file "$TMP/f"
  [ "$status" -eq 0 ]
  # the same line carrying another private address still fails
  printf '%s\n' "proxy=172.30.32.2 upstream=$(private_addr 10 9 8 7)" > "$TMP/f"
  run bash "$SCAN" --file "$TMP/f"
  [ "$status" -eq 1 ]
  [[ "$output" == *"$(private_addr 10 9 8 7)"* ]]
}
