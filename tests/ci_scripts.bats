#!/usr/bin/env bats
# CI helper scripts: build.yaml parsing (REUSE-4), generated README (REUSE-5/
# BUG-8), the single-source model picklist (REUSE-2), the committed tool
# checksums (SEC-5) and the ingress end-to-end wiring (SEC-8). The scripts
# resolve their repo root from their own location, so the negative tests copy
# them into a throwaway tree.

ROOT="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"
SCRIPTS="$ROOT/.github/scripts"

setup() { TMP="$(mktemp -d)"; }
teardown() { rm -rf "$TMP"; }

# ── REUSE-4: build.yaml is parsed, never cut with sed ─────────────────────
@test "build_from.py reads both arch entries from the YAML" {
  run python3 "$SCRIPTS/build_from.py" "$ROOT/charm-crush/build.yaml" amd64
  [ "$status" -eq 0 ]
  [ "$output" = "from=ghcr.io/home-assistant/amd64-base:3.21" ]
  run python3 "$SCRIPTS/build_from.py" "$ROOT/charm-crush/build.yaml" aarch64
  [ "$status" -eq 0 ]
  [ "$output" = "from=ghcr.io/home-assistant/aarch64-base:3.21" ]
}

@test "build_from.py fails instead of falling back when the arch entry is missing" {
  printf 'build_from:\n  amd64: example/base:1\nlabels:\n  x: y\n' > "$TMP/build.yaml"
  run python3 "$SCRIPTS/build_from.py" "$TMP/build.yaml" aarch64
  [ "$status" -ne 0 ]
  [[ "$output" == *"no build_from.aarch64 entry"* ]]
}

@test "build_from.py rejects an image reference with shell characters" {
  printf 'build_from:\n  amd64: "example/base:1; rm -rf /"\n' > "$TMP/build.yaml"
  run python3 "$SCRIPTS/build_from.py" "$TMP/build.yaml" amd64
  [ "$status" -ne 0 ]
  [[ "$output" == *"not valid in an image reference"* ]]
}

@test "build_from.py fails on a YAML file without a build_from map" {
  printf 'labels:\n  x: y\n' > "$TMP/build.yaml"
  run python3 "$SCRIPTS/build_from.py" "$TMP/build.yaml" amd64
  [ "$status" -ne 0 ]
  [[ "$output" == *"no build_from map"* ]]
}

# ── REUSE-5 / BUG-8: README.md is generated from DOCS.md ───────────────────
docs_tree() { # build a fake repo: DOCS.md is the source, README.md generated
  mkdir -p "$TMP/t/.github/scripts" "$TMP/t/charm-crush"
  cp "$SCRIPTS/sync_docs.py" "$TMP/t/.github/scripts/"
  printf '<img src="logo.png">\n# Title\n\nBody.\n' > "$TMP/t/charm-crush/DOCS.md"
}

@test "the repository README.md is in sync with charm-crush/DOCS.md" {
  run python3 "$SCRIPTS/sync_docs.py" --check
  [ "$status" -eq 0 ]
  [[ "$output" == *"matches charm-crush/DOCS.md"* ]]
}

@test "sync_docs.py fails on a stale README.md and --write regenerates it" {
  docs_tree
  printf '<img src="charm-crush/logo.png">\n# Title\n\nBody.\n\nHand edit.\n' > "$TMP/t/README.md"
  run python3 "$TMP/t/.github/scripts/sync_docs.py" --check
  [ "$status" -ne 0 ]
  [[ "$output" == *"README.md is stale"* ]]
  run python3 "$TMP/t/.github/scripts/sync_docs.py" --write
  [ "$status" -eq 0 ]
  grep -q 'src="charm-crush/logo.png"' "$TMP/t/README.md"
  ! grep -q 'Hand edit' "$TMP/t/README.md"
  run python3 "$TMP/t/.github/scripts/sync_docs.py" --check
  [ "$status" -eq 0 ]
}

# ── REUSE-2: one picklist, checked against every restatement ──────────────
picklist_tree() { # an internally consistent fake repo using two models
  mkdir -p "$TMP/t/.github/scripts" "$TMP/t/charm-crush/rootfs"
  cp "$SCRIPTS/check_model_picklist.py" "$TMP/t/.github/scripts/"
  printf '# fixture\nollama-cloud/a\nollama-cloud/b\n' > "$TMP/t/.github/model-picklist.txt"
  {
    printf 'options:\n'
    for s in large small deep; do printf '  crush_%s_model: "ollama-cloud/a"\n' "$s"; done
    printf 'schema:\n'
    for s in large small deep; do
      printf '  crush_%s_model: list(ollama-cloud/a|ollama-cloud/b)\n' "$s"
    done
  } > "$TMP/t/charm-crush/config.yaml"
  {
    printf '  case "$sel" in\n'
    printf '    "$TPID"/a|"$TPID"/b|ollama-local/*)\n'
    printf '      echo third-party ;;\n'
    printf '  esac\n'
    printf 'model add ollama-cloud/a --name "A"\n'
    printf 'model add ollama-cloud/b --name "B"\n'
  } > "$TMP/t/charm-crush/rootfs/run.sh"
}

@test "check_model_picklist.py passes for the repository" {
  run python3 "$SCRIPTS/check_model_picklist.py"
  [ "$status" -eq 0 ]
  [[ "$output" == *"model picklist OK"* ]]
}

@test "check_model_picklist.py catches a copy that drifted from the picklist" {
  picklist_tree
  run python3 "$TMP/t/.github/scripts/check_model_picklist.py"
  [ "$status" -eq 0 ]
  # drop one model from the single source only: every restatement now disagrees
  printf '# fixture\nollama-cloud/a\n' > "$TMP/t/.github/model-picklist.txt"
  run python3 "$TMP/t/.github/scripts/check_model_picklist.py"
  [ "$status" -ne 0 ]
  [[ "$output" == *"model picklist check FAILED"* ]]
  [[ "$output" == *"crush_large_model list is"* ]]
}

# ── SEC-5: tool hashes are committed, not fetched from the release ────────
@test "CI verifies downloaded tools against the committed checksums file" {
  c="$ROOT/.github/checksums.txt"
  w="$ROOT/.github/workflows/ci.yml"
  grep -qE '^[0-9a-f]{64}  hadolint-Linux-x86_64$' "$c"
  grep -qE '^[0-9a-f]{64}  actionlint_[0-9]+\.[0-9]+\.[0-9]+_linux_amd64\.tar\.gz$' "$c"
  grep -qF 'awk -v f="hadolint-Linux-x86_64"' "$w"
  grep -qF 'awk -v f="$WANT"' "$w"
  grep -qF 'sha256sum -c -' "$w"
  # no download of a checksum/sums file from the same release any more
  ! grep -qE 'SHASUMS|SHA256SUMS' "$w"
}

# ── SEC-8: the gate is exercised end to end in the build job ──────────────
@test "CI runs the ingress gate harness on the built image" {
  w="$ROOT/.github/workflows/ci.yml"
  grep -qF 'bash .github/scripts/ingress_e2e.sh charm-crush:${{ matrix.arch }}' "$w"
  grep -qF "if: matrix.arch == 'amd64'" "$w"
  # the harness asserts refusal, header rejection and header acceptance
  e="$ROOT/.github/scripts/ingress_e2e.sh"
  grep -qF 'ip addr add "$SUPERVISOR_IP/32"' "$e"
  grep -qF -- '--interface "$_src"' "$e"
  grep -qF 'X-Hass-Source: core.ingress' "$e"
}
