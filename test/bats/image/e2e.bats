#!/usr/bin/env bats

load test_helper

setup() {
  bats_require_minimum_version 1.5.0
  cd "${RS_SRC}"
  unset E2E_EXPECTED_OUTPUT
}

run_e2e() {
  run --separate-stderr just e2e
  echo "exit=${status}"
  echo "${stderr}"
}

@test "just e2e exits zero and ends with E2E PASS for the shipped example" {
  run_e2e
  [ "${status}" -eq 0 ]
  [ "${output##*$'\n'}" = "E2E PASS" ]
}

@test "just e2e exits nonzero and ends with E2E FAIL for a mismatched output" {
  export E2E_EXPECTED_OUTPUT="deliberately-wrong-output"
  run_e2e
  [ "${status}" -ne 0 ]
  [ "${output##*$'\n'}" = "E2E FAIL" ]
  grep -Fq "${E2E_EXPECTED_OUTPUT}" <<<"${output}"
}
