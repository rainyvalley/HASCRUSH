# Shared plumbing for the lib.sh unit suites (run by `bats tests/`).
# The suites source the REAL rootfs/lib.sh - the same copy run.sh sources in
# the image - and drive it with synthetic $crushrc / $CRUSH_MD fixtures.
LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/charm-crush/rootfs/lib.sh"

# Sourced at load time: lib.sh's file-scope statements (CR, ENV_PAT) also run
# here - they are part of the unit under test, not fixture noise.
# shellcheck source=charm-crush/rootfs/lib.sh
. "$LIB"

# Fresh temp dir + empty crushrc per test.
setup_tmp() {
  # env_file_clean honors the precedence contract (a name already set in the
  # real environment wins over the env-file line). Keep every suite hermetic:
  # a developer's or CI runner's shell must not shadow a fixture line.
  local _v
  while IFS= read -r _v; do
    case "$_v" in
      OLLAMA_API_KEY|OLLAMA_KEY_URL|LOCAL_OLLAMA_URL|DISTI_TOKEN|MCP_SERVERS|\
      MCP_TOKEN_*|THIRD_PARTY_*|CRUSH_*) unset "$_v" ;;
    esac
  done < <(compgen -v)
  TMP="$(mktemp -d)"
  crushrc="$TMP/crushrc"
}
teardown_tmp() { rm -rf "$TMP"; }