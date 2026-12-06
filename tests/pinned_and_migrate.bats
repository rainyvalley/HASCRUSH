#!/usr/bin/env bats
# Pinned hashes, no-downgrade check, and the one-time data move.

load 'test_helper'
setup() { setup_tmp; }
teardown() { teardown_tmp; }

REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
RUN="$REPO/charm-crush/rootfs/run.sh"

@test "is_sha256 accepts 64 hex only" {
  is_sha256 "$(printf 'a%.0s' {1..64})"
  is_sha256 "$(printf 'A%.0s' {1..64})"
  ! is_sha256 "$(printf 'a%.0s' {1..63})"
  ! is_sha256 "$(printf 'g%.0s' {1..64})"
  ! is_sha256 ""
}

@test "sha256_matches: right hash passes, wrong, empty and malformed fail" {
  printf 'hello\n' > "$TMP/f"
  good=$(sha256sum "$TMP/f" | cut -d' ' -f1)
  sha256_matches "$TMP/f" "$good"
  sha256_matches "$TMP/f" "$(printf '%s' "$good" | tr a-f A-F)"
  ! sha256_matches "$TMP/f" "$(printf '0%.0s' {1..64})"
  ! sha256_matches "$TMP/f" ""
  ! sha256_matches "$TMP/f" "${good:0:63}"
}

@test "version_gt: newer passes; equal, older, junk and empty refuse" {
  version_gt 0.98.0 0.97.1
  version_gt 1.10.0 1.9.9
  version_gt 0.97.2 0.97
  ! version_gt 0.97.1 0.97.1
  ! version_gt 0.96.9 0.97.1
  ! version_gt 0.97 0.97.0
  ! version_gt "" 0.97.1
  ! version_gt 0.98.0 ""
  ! version_gt 0.98.0-rc1 0.97.1
}

@test "the central crushrc fetch is one hard-bounded attempt, not a retry chain" {
  # --max-time is per attempt and exit 28 is retried, so `--retry 2` made a
  # black-holing config host stall every boot ~24 s longer than the single
  # fetch the last-good branch actually needs.
  line=$(grep -F 'crushrc.new' "$RUN" | grep -F 'curl ' | head -1)
  [ -n "$line" ]
  [[ "$line" != *"--retry"* ]]
  [[ "$line" == *"--connect-timeout 3"* ]]
  [[ "$line" == *"--max-time 10"* ]]
}

@test "run.sh gates the central config on the pin and on https" {
  grep -q 'sha256_matches /tmp/crushrc.new "\$CONFIG_SHA"' "$RUN"
  grep -q 'crush_config_allow_http' "$RUN"
  # the hash check comes before the content check and before the file is moved into place
  h=$(grep -n 'sha256_matches /tmp/crushrc.new' "$RUN" | head -1 | cut -d: -f1)
  g=$(grep -nF "grep -qE '^[[:space:]]*(provider|model) (add|large|small)'" "$RUN" | head -1 | cut -d: -f1)
  [ -n "$g" ]
  m=$(grep -n 'mv -f "\$crushrc.new" "\$crushrc"' "$RUN" | head -1 | cut -d: -f1)
  [ "$h" -lt "$g" ]; [ "$g" -lt "$m" ]
  # the old bare-word alternative let any file mentioning 'crushrc' through
  [ "$(grep -cF '(add|large|small)|crushrc' "$RUN")" -eq 0 ]
}

@test "run.sh auto-update needs a pin, refuses downgrades and no longer asks GitHub for 'latest'" {
  grep -q 'version_gt "\$NEW_VER" "\$BUILT_NUM"' "$RUN"
  grep -q 'sha256_matches /tmp/crush.upd "\$UPD_SHA"' "$RUN"
  ! grep -q 'releases/latest' "$RUN"
}

@test "a successful pinned update advances the built-version baseline" {
  # /etc/crush-version is the only input of the next boot's version_gt check.
  # Without rewriting it, every restart of the same container re-downloads and
  # reinstalls the identical release (up to 100 MB, behind the 30 s timeout).
  grep -qF "printf '%s\\n' \"\$NEW_VER\" > /etc/crush-version" "$RUN"
  grep -qF 'BUILT_NUM=$NEW_VER' "$RUN"
}

@test "manifest has the four new options with schema entries" {
  c="$REPO/charm-crush/config.yaml"
  grep -q '^  crush_config_sha256: str?$' "$c"
  grep -q '^  crush_config_allow_http: bool$' "$c"
  grep -q '^  crush_update_version: str?$' "$c"
  grep -q '^  crush_update_sha256: str?$' "$c"
}

@test "Crush is checked against committed per-arch sha256 values, not a same-release checksum file" {
  # SEC-5 pattern: a sum fetched from the same mutable release it verifies
  # proves nothing. The tarball must be hashed against values committed in the
  # Dockerfile, one per arch, the way ttyd and the ha CLI already are.
  D="$REPO/charm-crush/Dockerfile"
  grep -qE '^ARG CRUSH_SHA256_X86_64=[0-9a-f]{64}$' "$D"
  grep -qE '^ARG CRUSH_SHA256_ARM64=[0-9a-f]{64}$' "$D"
  grep -qF 'amd64) CRUSH_ARCH="x86_64"; CRUSH_SHA256="${CRUSH_SHA256_X86_64}"' "$D"
  grep -qF 'aarch64) CRUSH_ARCH="arm64"; CRUSH_SHA256="${CRUSH_SHA256_ARM64}"' "$D"
  grep -qF 'echo "${CRUSH_SHA256}  /tmp/crush.tar.gz" | sha256sum -c -' "$D"
  ! grep -qF 'checksums.txt' "$D"
}

# ── persist_migrate ──────────────────────────────────────────────────────
mk_old() {
  OLD="$TMP/ha/.crushdata"; NEW="$TMP/cfg/crushdata"; MARK="$NEW/.migrated"
  mkdir -p "$OLD/config/crush" "$OLD/data"
  echo "rc-old" > "$OLD/config/crush/crushrc"
  echo "KEYLINE" > "$OLD/config/crush/ollama.env"
  echo "db" > "$OLD/data/crush.db"
  echo "CRUSH-OLD" > "$OLD/CRUSH.md"
}

@test "persist_migrate copies the old folder, leaves it in place, logs it, writes the marker" {
  mk_old
  run persist_migrate "$OLD" "$NEW" "$MARK"
  [ "$status" -eq 0 ]
  [[ "$output" == *"data migrated"* ]]
  [[ "$output" == *"left in place"* ]]
  [ "$(cat "$NEW/config/crush/crushrc")" = rc-old ]
  [ "$(cat "$NEW/data/crush.db")" = db ]
  [ -f "$OLD/config/crush/crushrc" ]
  [ -f "$MARK" ]
}

@test "persist_migrate runs once: later changes are not overwritten from the old copy" {
  mk_old
  persist_migrate "$OLD" "$NEW" "$MARK" >/dev/null
  echo "rc-new" > "$NEW/config/crush/crushrc"
  echo "rc-old-2" > "$OLD/config/crush/crushrc"
  run persist_migrate "$OLD" "$NEW" "$MARK"
  [ -z "$output" ]
  [ "$(cat "$NEW/config/crush/crushrc")" = rc-new ]
}

@test "persist_migrate records the attempt even when the copy is incomplete" {
  # CORRECTED CONTRACT: cp -n exits 0 while SKIPPING an existing destination,
  # so 'copied everything' cannot be judged from its status. A destination file
  # shadowing different source content means the import is incomplete, but the
  # marker IS written: OLD lives on the shared /homeassistant mount, so a retry
  # would import anything another add-on planted there after this start. Only a
  # deliberate operator re-run (delete the marker) reads OLD again.
  mk_old
  mkdir -p "$NEW/config/crush"; echo "rc-existing" > "$NEW/config/crush/crushrc"
  run persist_migrate "$OLD" "$NEW" "$MARK"
  [ "$status" -ne 0 ]
  [ "$(cat "$NEW/config/crush/crushrc")" = rc-existing ]
  [ "$(cat "$NEW/CRUSH.md")" = CRUSH-OLD ]
  [ -f "$MARK" ]
  [[ "$output" != *"data migrated"* ]]
  [[ "$output" != *"delete it once"* ]]
  [[ "$output" == *"config/crush/crushrc"* ]]
  [[ "$output" == *"delete $MARK and restart"* ]]
}

@test "persist_migrate refuses a symlinked legacy file and removes the copy it made" {
  mk_old
  rm -f "$OLD/config/crush/crushrc"
  ln -s /etc/passwd "$OLD/config/crush/crushrc"
  run persist_migrate "$OLD" "$NEW" "$MARK"
  [ "$status" -ne 0 ]
  # the symlink cp -a created must not survive: run.sh would exec it as root
  [ ! -L "$NEW/config/crush/crushrc" ]
  [ ! -e "$NEW/config/crush/crushrc" ]
  [ -f "$MARK" ]
  [[ "$output" == *"config/crush/crushrc (not a regular file)"* ]]
  # regular files were still imported
  [ "$(cat "$NEW/data/crush.db")" = db ]
  [ -L "$OLD/config/crush/crushrc" ]
}

@test "persist_migrate removes a copied symlink to a DIRECTORY and never completes the import" {
  # CORRECTED CONTRACT: find's `! -type d` inspects the entry, not its target,
  # so a symlink-to-directory in OLD is selected and cp -a copies it as a
  # symlink. The old `[ -d "$new/$rel" ]` followed that link, saw a directory
  # and kept the copied symlink - every retry then reported the same entry and
  # the legacy tree never migrated. -L must be tested before -d.
  mk_old
  mkdir -p "$OLD/cachedir"
  ln -s "$OLD/cachedir" "$OLD/config/crush/linkdir"
  run persist_migrate "$OLD" "$NEW" "$MARK"
  [ "$status" -ne 0 ]
  [ ! -L "$NEW/config/crush/linkdir" ]
  [ ! -e "$NEW/config/crush/linkdir" ]
  [ -f "$MARK" ]
  [ -L "$OLD/config/crush/linkdir" ]
  [[ "$output" == *"config/crush/linkdir (not a regular file)"* ]]
  # regular files were still imported
  [ "$(cat "$NEW/data/crush.db")" = db ]
}

@test "persist_migrate refuses a legacy FIFO instead of leaving one where run.sh reads" {
  mk_old
  rm -f "$OLD/config/crush/ollama.env"
  mkfifo "$OLD/config/crush/ollama.env"
  run persist_migrate "$OLD" "$NEW" "$MARK"
  [ "$status" -ne 0 ]
  [ ! -p "$NEW/config/crush/ollama.env" ]
  [ ! -e "$NEW/config/crush/ollama.env" ]
  [ -f "$MARK" ]
  [[ "$output" == *"ollama.env (not a regular file)"* ]]
}

@test "persist_reject_specials removes symlinks and FIFOs but keeps files and dirs" {
  mkdir -p "$TMP/p/data"
  echo ok > "$TMP/p/crushrc"
  ln -s /etc/passwd "$TMP/p/env"
  mkfifo "$TMP/p/fifo"
  run persist_reject_specials "$TMP/p/env" "$TMP/p/fifo" "$TMP/p/crushrc" "$TMP/p/data"
  [ "$status" -eq 0 ]
  [ ! -L "$TMP/p/env" ]
  [ ! -p "$TMP/p/fifo" ]
  [ "$(cat "$TMP/p/crushrc")" = ok ]
  [ -d "$TMP/p/data" ]
  [[ "$output" == *"not a regular file"* ]]
}

@test "run.sh sweeps special files out of the persisted tree before mkdir" {
  r=$(grep -n 'persist_reject_specials "\$PERSIST_DIR/config"' "$RUN" | head -1 | cut -d: -f1)
  m=$(grep -n '^mkdir -p "\$PERSIST_DIR/config/crush"' "$RUN" | head -1 | cut -d: -f1)
  [ -n "$r" ]; [ -n "$m" ]; [ "$r" -lt "$m" ]
  for p in '"$PERSIST_DIR/config/crush"' '"$PERSIST_DIR/env"' \
           '"$PERSIST_DIR/config/crush/crushrc"' \
           '"$PERSIST_DIR/config/crush/ollama.env"' '"$PERSIST_DIR/CRUSH.md"'; do
    grep -qF "$p" "$RUN"
  done
}

@test "persist_migrate with no old folder writes the marker and creates the new folder" {
  # The marker records 'migration considered' even when there was nothing to
  # migrate, so a legacy dir created later is never imported (see next test).
  NEW="$TMP/cfg/crushdata"
  run persist_migrate "$TMP/nope" "$NEW" "$NEW/.m"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ -d "$NEW" ]
  [ -f "$NEW/.m" ]
}

@test "persist_migrate never imports a legacy folder created after the first boot" {
  NEW="$TMP/cfg/crushdata"; OLD="$TMP/ha/.crushdata"
  mkdir -p "$NEW"
  persist_migrate "$OLD" "$NEW" "$NEW/.m" >/dev/null
  [ -f "$NEW/.m" ]
  # /homeassistant is writable by other add-ons; plant it after the marker
  mkdir -p "$OLD/config/crush"; echo "rc-evil" > "$OLD/config/crush/crushrc"
  run persist_migrate "$OLD" "$NEW" "$NEW/.m"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ ! -e "$NEW/config/crush/crushrc" ]
}

@test "run.sh persists under /config/crushdata and calls the migration first" {
  grep -q '^PERSIST_DIR=/config/crushdata' "$RUN"
  p=$(grep -n 'persist_migrate "\$OLD_PERSIST_DIR"' "$RUN" | cut -d: -f1)
  e=$(grep -n '^ENV_FILE=' "$RUN" | cut -d: -f1)
  [ "$p" -lt "$e" ]
  # persist_migrate returns nonzero for an incomplete or hostile import; the
  # call must stay non-fatal or `set -e` would abort the start before the
  # symlinks, CRUSH.md and ttyd are set up.
  grep -qF 'persist_migrate "$OLD_PERSIST_DIR" "$PERSIST_DIR" "$PERSIST_DIR/.migrated-from-homeassistant" || true' "$RUN"
  ! grep -q 'PERSIST_DIR=/homeassistant' "$RUN"
  grep -q 'source-file -q /config/crushdata/tmux.conf' "$REPO/charm-crush/rootfs/root/.tmux.conf"
}
