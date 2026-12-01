#!/usr/bin/env bats
# inject_limits: CRUSH.md marker/heading logic. LIMITS_BODY here is a small
# stand-in; only the markers steer the logic (run.sh defines the real body).

load 'test_helper'
setup() {
  setup_tmp
  LIMITS_START='<!-- hasscrush-limits-start -->'
  LIMITS_END='<!-- hasscrush-limits-end -->'
  LIMITS_BODY="$LIMITS_START
## Hard Limits (stand-in body)
no retries
$LIMITS_END"
}
teardown() { teardown_tmp; }

@test "inject_limits appends the block to a marker-less, heading-less CRUSH.md" {
  CRUSH_MD="$TMP/CRUSH.md"
  printf '# Crush - Home Assistant Add-on\nplain intro\n' > "$CRUSH_MD"
  inject_limits
  grep -qF "$LIMITS_START" "$CRUSH_MD"
  grep -qF "$LIMITS_END" "$CRUSH_MD"
  grep -qF 'plain intro' "$CRUSH_MD"
  [[ "$(tail -1 "$CRUSH_MD")" == "$LIMITS_END" ]]
}

@test "inject_limits inserts the block BEFORE the user's first '##' heading" {
  CRUSH_MD="$TMP/CRUSH.md"
  printf 'user intro\n## My notes\ncustom content\n' > "$CRUSH_MD"
  inject_limits
  # intro first, block in the middle, user content after
  [[ "$(sed -n '1p' "$CRUSH_MD")" == 'user intro' ]]
  grep -qF "$LIMITS_START" "$CRUSH_MD"
  [[ "$(grep -n '^## My notes$' "$CRUSH_MD" | cut -d: -f1)" -gt "$(grep -nF "$LIMITS_START" "$CRUSH_MD" | cut -d: -f1)" ]]
  [[ "$(tail -1 "$CRUSH_MD")" == 'custom content' ]]
}

@test "inject_limits rewrites the marker REGION even when both markers are present" {
  # This test used to pin the old "no-op when both markers exist" behaviour.
  # That rule treated the markers as proof the guardrails were intact, so a
  # planted or gutted block (markers only, or the body replaced with weaker
  # text) suppressed the real limits forever - suppression, not duplication,
  # is the attack. The region between the markers is now regenerated on every
  # start; user text outside the markers is still kept.
  CRUSH_MD="$TMP/CRUSH.md"
  printf 'intro kept\n%s\nuser-edited guardrails\n%s\nafter kept\n' \
    "$LIMITS_START" "$LIMITS_END" > "$CRUSH_MD"
  inject_limits
  grep -qF 'intro kept' "$CRUSH_MD"
  grep -qF 'after kept' "$CRUSH_MD"
  grep -qF '## Hard Limits (stand-in body)' "$CRUSH_MD"
  [[ "$(grep -cF "$LIMITS_START" "$CRUSH_MD")" -eq 1 ]]
  [[ "$(grep -cF "$LIMITS_END" "$CRUSH_MD")" -eq 1 ]]
  ! grep -qF 'user-edited guardrails' "$CRUSH_MD"
}

@test "inject_limits replaces an EMPTY planted marker pair with the real block" {
  CRUSH_MD="$TMP/CRUSH.md"
  printf '# Title\n%s\n%s\n## Notes\ntext\n' "$LIMITS_START" "$LIMITS_END" > "$CRUSH_MD"
  inject_limits
  grep -qF '## Hard Limits (stand-in body)' "$CRUSH_MD"
  grep -qF '## Notes' "$CRUSH_MD"
  [[ "$(grep -cF "$LIMITS_START" "$CRUSH_MD")" -eq 1 ]]
}

@test "inject_limits is idempotent: a second run changes nothing" {
  CRUSH_MD="$TMP/CRUSH.md"
  printf 'intro\n## Notes\ntext\n' > "$CRUSH_MD"
  inject_limits
  before="$(cat "$CRUSH_MD")"
  inject_limits
  [[ "$(cat "$CRUSH_MD")" == "$before" ]]
}

@test "inject_limits re-injects when only the START marker is present (truncation/planting trap)" {
  CRUSH_MD="$TMP/CRUSH.md"
  printf "$LIMITS_START\ndangling block, end marker lost\n" > "$CRUSH_MD"
  inject_limits
  grep -qF "$LIMITS_END" "$CRUSH_MD"
}