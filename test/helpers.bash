# Shared bats setup — sources HARNESS_HOME to a temp dir per test
setup_harness_tmp() {
  HARNESS_TMP=$(mktemp -d -t harness-test-XXXXXX)
  export HARNESS_HOME="$HARNESS_TMP"
  export PATH="$BATS_TEST_DIRNAME/../../bin:$PATH"
  unset HARNESS_SESSION_ID
}
teardown_harness_tmp() {
  [[ -n "${HARNESS_TMP:-}" && -d "$HARNESS_TMP" ]] && rm -rf "$HARNESS_TMP"
}
