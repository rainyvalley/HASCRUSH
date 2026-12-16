#!/usr/bin/env bats
# run.sh must not seed the model slots on first start. The former 1.0.53
# one-time override wrote CRUSH_* defaults into the env file; model settings
# now come from the Configuration tab unless CRUSH_* is set explicitly. The
# model picklists in config.yaml are pinned by the tests below.

REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
RUN="$REPO/charm-crush/rootfs/run.sh"

@test "run.sh carries no one-time default-model override" {
  ! grep -qF 'MODEL_DEFAULT_ID' "$RUN"
  ! grep -qF 'MODEL_DEFAULT_MARKER' "$RUN"
  ! grep -qF '.model-default-1017' "$RUN"
  ! grep -qF '_md_var' "$RUN"
  ! grep -qF 'One-time default-model override' "$RUN"
}

@test "run.sh applies the model slots without appending to the env file" {
  grep -qF 'apply_model_slot large "$LARGE_MODEL"' "$RUN"
  grep -qF 'apply_model_slot small "$SMALL_MODEL"' "$RUN"
  # the removed block was the only writer of $ENV_FILE
  ! grep -qF '>> "$ENV_FILE"' "$RUN"
}

@test "config.yaml offers the :1214 model in all three picklists" {
  CFG="$REPO/charm-crush/config.yaml"
  for slot in large small deep; do
    grep -qE "^  crush_${slot}_model: list\\(.*ollama-cloud/deepseek-v4\\.1-flash:1214" "$CFG"
  done
  grep -qF 'crush_large_model: "ollama-cloud/deepseek-v4.1-flash:1214"' "$CFG"
  # The previous tagged build stays selectable so a saved option value from an
  # earlier install remains valid.
  for slot in large small deep; do
    grep -qE "^  crush_${slot}_model: list\\(.*ollama-cloud/deepseek-v4\\.1-flash:1017" "$CFG"
  done
}

@test "the model picklists name no local model and the local URL defaults blank" {
  CFG="$REPO/charm-crush/config.yaml"
  # LAN Ollama tags differ per install: the picklists stay cloud-only, and a
  # local tag is set through the matching *_custom field instead.
  for slot in large small deep; do
    ! grep -qE "^  crush_${slot}_model: list\\(.*ollama-local/" "$CFG"
    grep -qF "  crush_${slot}_model_custom: \"\"" "$CFG"
  done
  grep -qF '  local_ollama_url: ""' "$CFG"
}

@test "a build push bumps the add-on version automatically" {
  W="$REPO/.github/workflows/version-bump.yml"
  [ -f "$W" ]
  grep -qF 'contents: write' "$W"
  grep -qF 'Bump HASSCrush to ' "$W"
  # the repo rule: never persist credentials in a checkout
  grep -qF 'persist-credentials: false' "$W"
}
