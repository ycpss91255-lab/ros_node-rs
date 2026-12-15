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

run_e2e_with_fixture() {
  local -x REAL_DOCKER
  REAL_DOCKER="$(command -v docker)"
  cat >"${BATS_TEST_TMPDIR}/docker" <<'SH'
#!/usr/bin/env bash
set -eu
case "$1" in
  create) exec "${REAL_DOCKER}" create --entrypoint /tmp/fixture "${@:2}" ;;
  start) "${REAL_DOCKER}" cp "${BATS_TEST_TMPDIR}/fixture" "${!#}:/tmp/fixture" ;;
esac
exec "${REAL_DOCKER}" "$@"
SH
  {
    echo '#!/usr/bin/env bash'
    echo 'set -eu'
    cat
    echo 'exec /usr/local/lib/base/entrypoint.sh "$@"'
  } >"${BATS_TEST_TMPDIR}/fixture"
  chmod +x "${BATS_TEST_TMPDIR}"/{docker,fixture}
  PATH="${BATS_TEST_TMPDIR}:${PATH}" run_e2e
}

@test "just e2e requires the ready file to exist at readiness in ROS_NODE_READY_DIR before removal" {
  run_e2e_with_fixture <<'SH'
export ROS_NODE_READY_DIR=/tmp/custom-ready
SH
  [ "${status}" -eq 0 ]
  [ "${output##*$'\n'}" = "E2E PASS" ]

  run_e2e_with_fixture <<'SH'
export ROS_NODE_READY_DIR=/tmp/custom-ready
probe="/opt/app/install/${PKG}/lib/${PKG}/node_ready"
mv "${probe}" "${probe}.real"
cat >"${probe}" <<'PROBE'
#!/usr/bin/env bash
"$0.real" "$@" && rm "${ROS_NODE_READY_DIR}/${1#/}"
PROBE
chmod +x "${probe}"
SH
  grep -Fxq 'node_ready：0／0／完全相同' <<<"${output}"
  [ "${status}" -ne 0 ]
  grep -Fxq 'ready_file_removed：False／True／完全相同' <<<"${output}"
  [ "${output##*$'\n'}" = "E2E FAIL" ]
}

@test "just e2e reports a nonzero launch_exit" {
  run_e2e_with_fixture <<'SH'
cli="/opt/ros/${ROS_DISTRO}/bin/ros2"
mv "${cli}" "${cli}.real"
cat >"${cli}" <<'CLI'
#!/usr/bin/env python3
import signal
import subprocess
import sys

launch = subprocess.Popen([
    "timeout", "--kill-after=5", "--foreground", "80", sys.argv[0] + ".real", *sys.argv[1:]
])
signal.signal(signal.SIGINT, lambda sig, frame: launch.send_signal(sig))
launch.wait()
raise SystemExit(42)
CLI
chmod +x "${cli}"
SH
  [ "${status}" -ne 0 ]
  [ "${output##*$'\n'}" = "E2E FAIL" ]
  grep -Fxq 'launch_exit：42／0／完全相同' <<<"${output}"
}
