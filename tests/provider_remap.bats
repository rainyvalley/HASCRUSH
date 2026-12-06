#!/usr/bin/env bats
# provider_reset / provider_remap (rootfs/lib.sh): the third-party remap of
# the persisted crushrc must be undone on every start, so a provider switch
# (or a changed base URL) never leaves the rc pointing at a stale host that
# would then receive a different key.

load 'test_helper'
setup() {
  setup_tmp
  cat > "$crushrc" <<'RC'
provider add ollama-cloud --type openai-compat --base-url "https://ollama.com/v1" --api-key "$OLLAMA_API_KEY" --discover-models true
model add ollama-cloud/glm-5.3-flash --name "GLM 5.3 Flash" --default-max-tokens 131072
model large ollama-cloud/glm-5.3-flash --reasoning-effort high
RC
  cp "$crushrc" "$TMP/orig"
}
teardown() { teardown_tmp; }

@test "remap points the provider and model ids at the third-party host" {
  provider_remap openai-compat-3p "https://api.example.com/v1"
  grep -qF 'provider add openai-compat-3p --type openai-compat --base-url "https://api.example.com/v1"' "$crushrc"
  grep -qxF 'model large openai-compat-3p/glm-5.3-flash --reasoning-effort high' "$crushrc"
  ! grep -qF 'ollama-cloud' "$crushrc"
}

@test "reset after a remap restores the original rc byte for byte" {
  provider_remap openai-compat-3p "https://api.example.com/v1"
  provider_reset openai-compat-3p
  cmp "$crushrc" "$TMP/orig"
}

@test "switching back to ollama no longer targets the old third-party host" {
  provider_remap openai-compat-3p "https://old.example.com/v1"
  provider_reset openai-compat-3p      # next start, provider=ollama
  ! grep -qF 'old.example.com' "$crushrc"
}

@test "a changed third-party base URL replaces the old one on the next start" {
  provider_remap openai-compat-3p "https://old.example.com/v1"
  provider_reset openai-compat-3p
  provider_remap openai-compat-3p "https://new.example.com/v1"
  grep -qF -- '--base-url "https://new.example.com/v1"' "$crushrc"
  ! grep -qF 'old.example.com' "$crushrc"
}

@test "reset is a no-op on an rc that was never remapped" {
  provider_reset openai-compat-3p
  cmp "$crushrc" "$TMP/orig"
}

@test "reset leaves other providers' base URLs alone" {
  printf 'provider add ollama-local --type ollama --base-url "http://192.0.2.10:11434/v1"\n' >> "$crushrc"
  provider_remap openai-compat-3p "https://api.example.com/v1"
  provider_reset openai-compat-3p
  grep -qxF 'provider add ollama-local --type ollama --base-url "http://192.0.2.10:11434/v1"' "$crushrc"
}

@test "tp_model_id: an ollama-cloud/ option id follows the third-party remap" {
  [ "$(tp_model_id ollama-cloud/glm-5.3-flash openai-compat-3p)" = "openai-compat-3p/glm-5.3-flash" ]
}

@test "tp_model_id: ids on other providers and bare ids are untouched" {
  [ "$(tp_model_id ollama-local/qwen3-vl:4b-instruct openai-compat-3p)" = "ollama-local/qwen3-vl:4b-instruct" ]
  [ "$(tp_model_id gpt-5 openai-compat-3p)" = "gpt-5" ]
  [ "$(tp_model_id '' openai-compat-3p)" = "" ]
}

@test "remap + default slot option keeps the large slot on the registered provider" {
  provider_remap openai-compat-3p "https://api.example.com/v1"
  apply_model_slot large "$(tp_model_id ollama-cloud/glm-5.3-flash openai-compat-3p)"
  grep -qxF 'model large openai-compat-3p/glm-5.3-flash --reasoning-effort high' "$crushrc"
}

# ── original base URL is recorded, not assumed ───────────────────────────

@test "a template ollama-cloud line with a non-default URL survives remap + reset" {
  cat > "$crushrc" <<'RC'
provider add ollama-cloud --type openai-compat --base-url "https://proxy.example.com/v1" --api-key "$OLLAMA_API_KEY"
model large ollama-cloud/glm-5.3-flash
RC
  cp "$crushrc" "$TMP/orig2"
  provider_remap openai-compat-3p "https://api.example.com/v1"
  provider_reset openai-compat-3p
  cmp "$crushrc" "$TMP/orig2"
}

@test "remap replaces a template's non-default URL with the configured one (the old remap only swapped the exact default)" {
  # This test used to pin the old behaviour: "remap leaves a non-default URL in
  # place (only the default is swapped)". That rule meant a template using any
  # other URL or quoting style kept its ollama-cloud line pointing at
  # https://proxy..., while run.sh exported the third-party key into the
  # session - so the key went to a host the operator had just switched away
  # from. Remap now rewrites the base-url value whatever its form, and reset
  # restores the template's own URL.
  printf 'provider add ollama-cloud --type openai-compat --base-url "https://proxy.example.com/v1"\n' > "$crushrc"
  cp "$crushrc" "$TMP/orig4"
  provider_remap openai-compat-3p "https://api.example.com/v1"
  grep -qF -- '--base-url "https://api.example.com/v1"' "$crushrc"
  ! grep -qF 'proxy.example.com' "$crushrc"
  provider_reset openai-compat-3p
  cmp "$crushrc" "$TMP/orig4"
}

@test "remap rewrites single-quoted, bare and --base-url= template forms" {
  # SEC-2: the old remap was a sed s/// for exactly `--base-url "https://
  # ollama.com/v1"`, so any other quoting form kept the third-party key
  # pointed at ollama.com. The structural rewrite handles all of these.
  for form in "provider add ollama-cloud --type openai-compat --base-url 'https://proxy.example.com/v1'" \
              "provider add ollama-cloud --type openai-compat --base-url https://proxy.example.com/v1" \
              "provider add ollama-cloud --type openai-compat --base-url=https://proxy.example.com/v1"; do
    printf '%s\n' "$form" > "$crushrc"
    provider_remap openai-compat-3p "https://api.example.com/v1"
    grep -qF 'provider add openai-compat-3p' "$crushrc"
    grep -qF 'https://api.example.com/v1' "$crushrc"
    ! grep -qF 'proxy.example.com' "$crushrc"
    [ "$(grep -o -- '--base-url' "$crushrc" | wc -l)" -eq 1 ]
  done
}

@test "remap inserts --base-url when the provider line has none, so the key never goes to ollama.com" {
  printf 'provider add ollama-cloud --type openai-compat --api-key "$OLLAMA_API_KEY"\n' > "$crushrc"
  provider_remap openai-compat-3p "https://api.example.com/v1"
  grep -qF 'provider add openai-compat-3p --base-url "https://api.example.com/v1" --type openai-compat' "$crushrc"
  provider_reset openai-compat-3p
  # no marker could be recorded (there was no URL); reset restores the
  # documented default, which is what the line meant before the remap
  grep -qF 'provider add ollama-cloud --base-url "https://ollama.com/v1" --type openai-compat --api-key "$OLLAMA_API_KEY"' "$crushrc"
}

@test "remap refuses (nonzero, rc untouched) when the provider line is malformed" {
  printf 'provider add ollama-cloud --type openai-compat --base-url "https://proxy.example.com/v1\n' > "$crushrc"
  before="$(cat "$crushrc")"
  run provider_remap openai-compat-3p "https://api.example.com/v1"
  [ "$status" -ne 0 ]
  [ "$(cat "$crushrc")" = "$before" ]
  [[ "$output" == *"failed verification"* ]]
}

@test "a malformed provider line under set -e does not abort the caller's start" {
  # run.sh calls provider_reset at top level under `set -e`. A bare call used
  # to die on the awk exit with no log line; called in a condition context it
  # must return 1 (rc untouched, staging file removed) and let start-up go on.
  # the id must be present, or reset correctly short-circuits as a no-op
  printf 'provider add openai-compat-3p --type openai-compat --base-url "https://proxy.example.com/v1\n' > "$crushrc"
  before="$(cat "$crushrc")"
  run env CRUSHRC="$crushrc" LIBFILE="$LIB" bash -c \
    'set -e; crushrc=$CRUSHRC; . "$LIBFILE"; if ! provider_reset openai-compat-3p; then echo HANDLED; fi; echo STILL-RUNNING'
  [ "$status" -eq 0 ]
  [[ "$output" == *HANDLED* ]]
  [[ "$output" == *STILL-RUNNING* ]]
  [ "$(cat "$crushrc")" = "$before" ]
  # no stray "$crushrc.tmp.$$" staging file left behind
  [ -z "$(find "$TMP" -maxdepth 1 -name 'crushrc.tmp.*' -print)" ]
  # The production call site must also stay in a condition context: the case
  # above supplies its own `if !`, so it would still pass with run.sh reverted
  # to a bare `provider_reset "$TPID"` - which is the bug being guarded.
  R="$(dirname "$LIB")/run.sh"
  grep -qF 'if ! provider_reset "$TPID"; then' "$R"
  ! grep -qE '^[[:space:]]*provider_reset[[:space:]]' "$R"
}

@test "remap refuses when the rc has no ollama-cloud provider line" {
  printf 'provider add ollama-local --type ollama --base-url "http://192.0.2.10:11434"\n' > "$crushrc"
  run provider_remap openai-compat-3p "https://api.example.com/v1"
  [ "$status" -ne 0 ]
  grep -qxF 'provider add ollama-local --type ollama --base-url "http://192.0.2.10:11434"' "$crushrc"
  [[ "$output" == *"no remappable"* ]]
}

@test "remap ignores a --base-url that appears only in a trailing comment" {
  printf 'provider add ollama-cloud --type openai-compat --api-key "$OLLAMA_API_KEY"  # was --base-url "https://proxy.example.com/v1"\n' > "$crushrc"
  provider_remap openai-compat-3p "https://api.example.com/v1"
  grep -qF 'provider add openai-compat-3p --base-url "https://api.example.com/v1" --type openai-compat' "$crushrc"
  grep -qF '# was --base-url "https://proxy.example.com/v1"' "$crushrc"
}

@test "remap records a marker; reset removes it" {
  provider_remap openai-compat-3p "https://api.example.com/v1"
  grep -qxF '# charm-crush:base-url-was https://ollama.com/v1' "$crushrc"
  provider_reset openai-compat-3p
  ! grep -qF 'charm-crush:base-url-was' "$crushrc"
}

@test "repeated remap/reset cycles do not stack markers" {
  provider_remap openai-compat-3p "https://a.example.com/v1"
  provider_reset openai-compat-3p
  provider_remap openai-compat-3p "https://b.example.com/v1"
  [ "$(grep -c 'charm-crush:base-url-was' "$crushrc")" -eq 1 ]
  provider_reset openai-compat-3p
  cmp "$crushrc" "$TMP/orig"
}

@test "an rc remapped by an older version (no marker) still gets the default URL back" {
  cat > "$crushrc" <<'RC'
provider add openai-compat-3p --type openai-compat --base-url "https://old.example.com/v1" --api-key "$KEY"
model large openai-compat-3p/glm-5.3-flash
RC
  provider_reset openai-compat-3p
  grep -qF 'provider add ollama-cloud --type openai-compat --base-url "https://ollama.com/v1"' "$crushrc"
  ! grep -qF 'old.example.com' "$crushrc"
}

@test "a recorded URL with & and spaces-free odd chars is restored verbatim" {
  printf 'provider add ollama-cloud --type openai-compat --base-url "https://h.example.com/v1?a=1&b=2"\n' > "$crushrc"
  cp "$crushrc" "$TMP/orig3"
  provider_remap openai-compat-3p "https://api.example.com/v1"
  provider_reset openai-compat-3p
  cmp "$crushrc" "$TMP/orig3"
}
