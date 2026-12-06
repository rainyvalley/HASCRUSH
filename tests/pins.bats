#!/usr/bin/env bats
# The pinned downloads (Crush, ttyd, HA CLI, Alpine base) are refreshed by
# update-pins.yml; Dependabot covers the action SHAs. These pin the wiring so a
# future edit cannot silently drop one of the pins from the sweep.

REPO="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
W="$REPO/.github/workflows/update-pins.yml"
S="$REPO/.github/scripts/update_pins.py"

@test "update-pins runs weekly and on demand, and validates what it pushes" {
  [ -f "$W" ]
  grep -qF 'schedule:' "$W"
  grep -qF 'workflow_dispatch' "$W"
  grep -qF 'update_pins.py' "$W"
  grep -qF 'bump_version.py' "$W"
  # a workflow-token push triggers nothing, so CI is dispatched explicitly
  grep -qF 'gh workflow run ci.yml' "$W"
}

@test "the pin updater covers crush, ttyd, the ha CLI and the alpine base" {
  [ -f "$S" ]
  grep -qF 'charmbracelet/crush' "$S"
  grep -qF 'tsl0922/ttyd' "$S"
  grep -qF 'home-assistant/cli' "$S"
  grep -qF 'amd64-base' "$S"
  grep -qF 'aarch64-base' "$S"
}

@test "the pin updater commits the Crush tarball hashes when it bumps the version" {
  # The Dockerfile verifies the tarball against committed ARGs, so a bump that
  # moves only CRUSH_VERSION would fail the next build. The updater must fetch
  # the release sums and write both per-arch values in the same commit.
  grep -qF 'CRUSH_SHA256_X86_64' "$S"
  grep -qF 'CRUSH_SHA256_ARM64' "$S"
  grep -qF 'crush_%s_Linux_x86_64.tar.gz' "$S"
  grep -qF 'crush_%s_Linux_arm64.tar.gz' "$S"
}

@test "the Dockerfile healthcheck start-period covers the pre-ttyd boot path" {
  # The container takes config/key/token fetches plus optional auto-update
  # before ttyd listens; a 10 s start-period reported the add-on as unhealthy
  # on a normal first boot.
  D="$REPO/charm-crush/Dockerfile"
  grep -qE -- '--start-period=([1-9][0-9]{2,})s' "$D"
  ! grep -q -- '--start-period=10s' "$D"
}

@test "version-bump watches apparmor.txt so an AppArmor change bumps the version" {
  # ci.yml's recency gate already treats charm-crush/apparmor.txt as a build
  # input, so a push touching only it must bump the version too.
  V="$REPO/.github/workflows/version-bump.yml"
  grep -qF "charm-crush/apparmor.txt" "$V"
}

@test "Dependabot keeps the action SHAs current" {
  D="$REPO/.github/dependabot.yml"
  [ -f "$D" ]
  grep -qF 'package-ecosystem: github-actions' "$D"
}

@test "the version bump is shared by both build workflows" {
  grep -qF 'bump_version.py' "$REPO/.github/workflows/version-bump.yml"
  grep -qF 'bump_version.py' "$W"
}

@test "version-bump re-runs CI after its token push" {
  V="$REPO/.github/workflows/version-bump.yml"
  [ -f "$V" ]
  # a workflow-token push triggers nothing, so ci.yml must be dispatched by hand
  grep -qF 'actions: write' "$V"
  grep -qF 'gh workflow run ci.yml' "$V"
  # ...and only after the push, or the run would test the pre-bump commit
  [ "$(grep -n 'git push' "$V" | cut -d: -f1)" -lt "$(grep -n 'gh workflow run ci.yml' "$V" | cut -d: -f1)" ]
}
