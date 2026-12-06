#!/usr/bin/env bats
# The legacy `: "${OLLAMA_API_KEY:?...}"` crushrc migration. The statements
# used to be inline in rootfs/run.sh, and these tests could only replicate
# them (a bug in run.sh left the suite green). They now live in
# legacy_crushrc_migrate (rootfs/lib.sh) and this suite calls the REAL
# function, so the patterns and behaviour cannot drift.

load 'test_helper'
setup() { setup_tmp; }
teardown() { teardown_tmp; }

@test "legacy_crushrc_migrate finds and removes a pre-fix rc that used ': ?'" {
  printf 'model large glm-5.3\n: "${OLLAMA_API_KEY:?unattended crushrc}"\nprovider add ollama-cloud\n' > "$crushrc"
  run legacy_crushrc_migrate "$crushrc"
  [ "$status" -eq 0 ]
  # only the marker line goes; the rest of the rc (including any other
  # OLLAMA_API_KEY mention) stays exactly as it was
  ! grep -qF ': "${OLLAMA_API_KEY:?' "$crushrc"
  grep -qxF 'model large glm-5.3' "$crushrc"
  grep -qxF 'provider add ollama-cloud' "$crushrc"
}

@test "a fixed rc reports nothing to migrate and is left byte-identical (idempotent)" {
  printf 'model large glm-5.3\nprovider add ollama-cloud\nexport OLLAMA_API_KEY="x"\n' > "$crushrc"
  cp "$crushrc" "$TMP/before"
  run legacy_crushrc_migrate "$crushrc"
  [ "$status" -eq 1 ]
  cmp -s "$crushrc" "$TMP/before"
}

@test "an OLLAMA_API_KEY mention elsewhere does not false-positive the marker" {
  printf 'export OLLAMA_API_KEY="x"\nmcp add mem0 --type http --url "http://m"\n' > "$crushrc"
  run legacy_crushrc_migrate "$crushrc"
  [ "$status" -eq 1 ]
  grep -qxF 'export OLLAMA_API_KEY="x"' "$crushrc"
}

@test "a missing rc reports nothing to migrate instead of erroring" {
  run legacy_crushrc_migrate "$TMP/does-not-exist"
  [ "$status" -eq 1 ]
}

# run.sh must actually call the helper - the old inline statements were the
# reason the replica tests could stay green while production was broken.
@test "run.sh calls the shared migration helper" {
  R="$(dirname "$LIB")/run.sh"
  # The helper returns 1 when there is nothing to migrate (the common case),
  # so the call must stay in an `if` condition: a bare call after `set -e`
  # would abort every start. Pin the shape, not just the name.
  grep -qF 'if legacy_crushrc_migrate "$crushrc"; then' "$R"
  ! grep -qE '^[[:space:]]*legacy_crushrc_migrate[[:space:]]' "$R"
  ! grep -qE '^[[:space:]]*sed -i .*OLLAMA_API_KEY:?' "$R"
}
