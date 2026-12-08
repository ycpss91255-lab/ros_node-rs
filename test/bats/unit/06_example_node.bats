#!/usr/bin/env bats
# Issue #1, second slice, step 1: the template's example node, end to end.
#
# Structure under test (set by the repo lead):
#   - node `ros_node`: the bin target of the ros crate (ros/src/main.rs,
#     Cargo package node_ros). It subscribes ~/input/data and publishes
#     ~/output/data (std_msgs/String); the processing lives in node_core:
#     output = processing.prefix + input. processing.prefix is a mandatory
#     parameter with no default in code.
#   - ROS package node_ros: ros/package.xml, built with colcon
#     (colcon-ros-cargo), runnable as `ros2 run node_ros ros_node`.
#   - config/ros_node.param.yaml, schema/ros_node.schema.json and
#     launch/ros_node.launch.xml live at the repo root and are installed to
#     share/node_ros/{config,schema,launch}/ (how is up to the
#     implementation; only the result is checked).
#
# The repo is colcon-built once per container run from a writable copy.
# Each node test runs on its own ROS_DOMAIN_ID (localhost only), under a
# timeout, and stops the node (and the launch process) in teardown.

NODE=/t/ros_node
IN_TOPIC=/t/ros_node/input/data
OUT_TOPIC=/t/ros_node/output/data

setup_file() {
  load test_helper
  rs_node_build_once
}

setup() {
  load test_helper
  NODE_WS="${RS_WS}/node_ws"
  if [[ -f "${NODE_WS}/install/setup.bash" ]]; then
    # shellcheck disable=SC1091
    source "${NODE_WS}/install/setup.bash"
  fi
  NODE_LOG="${BATS_TEST_TMPDIR}/node.log"
  NODE_PID=""
  PUB_PID=""
  export ROS_DOMAIN_ID=$((140 + BATS_TEST_NUMBER))
  export ROS_LOCALHOST_ONLY=1
}

teardown() {
  local pid
  for pid in "${PUB_PID}" "${NODE_PID}"; do
    [[ -n "${pid}" ]] || continue
    # GNU timeout leads its own process group: signal the whole group so
    # `ros2 launch` and the node it started both go.
    kill -INT -- "-${pid}" 2>/dev/null || kill -INT "${pid}" 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      kill -0 "${pid}" 2>/dev/null || break
      sleep 0.5
    done
    kill -KILL -- "-${pid}" 2>/dev/null || kill -KILL "${pid}" 2>/dev/null || true
  done
  wait 2>/dev/null || true
}

# colcon build the staged repo once per container run (node_ros and what it
# depends on); records exit status and log.
rs_node_build_once() {
  local ws="${RS_WS}/node_ws"
  if [[ ! -f "${ws}/build.status" ]]; then
    local src rc=0
    src="$(rs_stage_src)"
    mkdir -p "${ws}"
    (
      cd "${ws}" &&
        COLCON_LOG_PATH="${ws}/log" colcon build \
          --base-paths "${src}" \
          --packages-up-to node_ros \
          --build-base "${ws}/build" \
          --install-base "${ws}/install" \
          --event-handlers console_direct+
    ) >"${ws}/build.log" 2>&1 || rc=$?
    echo "${rc}" >"${ws}/build.status"
  fi
}

# Fail the test (with the build log) unless colcon built node_ros.
require_build() {
  if [[ "$(cat "${NODE_WS}/build.status")" != "0" ]]; then
    echo "colcon build of node_ros failed:"
    tail -n 60 "${NODE_WS}/build.log"
    return 1
  fi
  [[ -f "${NODE_WS}/install/setup.bash" ]] || { echo "no install/setup.bash"; return 1; }
}

# share/node_ros of the colcon install.
share_dir() {
  ros2 pkg prefix --share node_ros 2>/dev/null
}

# Installed repo param file (fails if missing).
repo_params() {
  local f
  f="$(share_dir)/config/ros_node.param.yaml"
  [[ -f "${f}" ]] || { echo "not installed: ${f}" >&2; return 1; }
  echo "${f}"
}

# The processing.prefix value written in a param file.
prefix_in() {
  python3 -c '
import sys, yaml
p = yaml.safe_load(open(sys.argv[1]))["/**"]["ros__parameters"]["processing"]["prefix"]
if not isinstance(p, str):
    sys.exit("processing.prefix is not a string: %r" % (p,))
print(p)
' "$1"
}

# start_node <cmd...>: run cmd under timeout (its own process group), in
# the background.
start_node() {
  timeout --signal=INT 120 "$@" >"${NODE_LOG}" 2>&1 3>&- &
  NODE_PID=$!
}

# start_launch: `ros2 launch` the installed ros_node.launch.xml pushed into
# namespace /t, via a wrapper launch file (no launch-argument convention
# assumed).
start_launch() {
  require_build || return 1
  local wrapper="${BATS_TEST_TMPDIR}/wrap.launch.xml"
  cat >"${wrapper}" <<'XML'
<launch>
  <group>
    <push-ros-namespace namespace="t"/>
    <include file="$(find-pkg-share node_ros)/launch/ros_node.launch.xml"/>
  </group>
</launch>
XML
  start_node ros2 launch "${wrapper}"
}

# start_run <ros args...>: `ros2 run node_ros ros_node` in namespace /t.
start_run() {
  require_build || return 1
  start_node ros2 run node_ros ros_node --ros-args -r __ns:=/t "$@"
}

# Topics listed under "<section>:" of `ros2 node info`, minus the ones
# every node has.
node_topics() {
  local section="$1" info="$2"
  awk -v want="  ${section}:" '
    /^  [A-Z][A-Za-z ]*:$/ { insec = ($0 == want); next }
    insec && /^    \// { sub(/^ +/, ""); sub(/:.*/, ""); print }
  ' <<<"${info}" | grep -vxE '/parameter_events|/rosout' | sort
}

dump_node_log() {
  echo "node log:"
  cat "${NODE_LOG}"
}

# wait_for_endpoints: poll `ros2 node info /t/ros_node` until it shows a
# subscriber and a publisher of its own (~30 s). Sets SUBS / PUBS.
wait_for_endpoints() {
  local info=""
  SUBS="" PUBS=""
  for _ in $(seq 1 15); do
    if ! kill -0 "${NODE_PID}" 2>/dev/null; then
      echo "node exited early"
      dump_node_log
      return 1
    fi
    info="$(ros2 node info --no-daemon --spin-time 1 "${NODE}" 2>/dev/null)" || true
    SUBS="$(node_topics Subscribers "${info}")"
    PUBS="$(node_topics Publishers "${info}")"
    [[ -n "${SUBS}" && -n "${PUBS}" ]] && return 0
    sleep 1
  done
  echo "timed out waiting for ${NODE} endpoints; last info:"
  echo "${info}"
  dump_node_log
  return 1
}

# roundtrip <text>: publish std_msgs/String <text> on the input until one
# message arrives on the output; prints the received data.
roundtrip() {
  local text="$1" got="${BATS_TEST_TMPDIR}/echo.out"
  wait_for_endpoints || return 1
  timeout 30 ros2 topic echo --once --field data "${OUT_TOPIC}" std_msgs/msg/String \
    >"${got}" 2>&1 &
  local echo_pid=$!
  timeout --signal=INT 40 ros2 topic pub -r 2 "${IN_TOPIC}" std_msgs/msg/String \
    "{data: '${text}'}" >/dev/null 2>&1 3>&- &
  PUB_PID=$!
  local rc=0
  wait "${echo_pid}" || rc=$?
  kill -INT "${PUB_PID}" 2>/dev/null || true
  if [[ "${rc}" -ne 0 ]]; then
    echo "no message on ${OUT_TOPIC} (echo exit ${rc}):"
    cat "${got}"
    dump_node_log
    return 1
  fi
  # `--field data` prints the value, then a `---` separator.
  RECEIVED="$(sed '/^---$/d' "${got}")"
}

# --- build and install -------------------------------------------------------

@test "colcon builds the repo: ROS package node_ros with executable ros_node" {
  require_build
  run ros2 pkg executables node_ros
  echo "${output}"
  [ "${status}" -eq 0 ]
  grep -qx 'node_ros ros_node' <<<"${output}"
}

@test "ros_node is the bin target of the ros crate (ros/src/main.rs)" {
  local meta
  meta="$(rs_cargo_metadata)"
  python3 -c '
import json, os, sys
meta = json.load(sys.stdin)
want = os.path.realpath(os.path.join(sys.argv[1], "ros", "src", "main.rs"))
for p in meta["packages"]:
    if p["name"] != "node_ros":
        continue
    for t in p["targets"]:
        if t["name"] == "ros_node" and "bin" in t["kind"]:
            got = os.path.realpath(t["src_path"])
            if got != want:
                sys.exit("ros_node bin src_path %s, want %s" % (got, want))
            sys.exit(0)
    sys.exit("node_ros has no bin target ros_node: %s"
             % [(t["name"], t["kind"]) for t in p["targets"]])
sys.exit("no package node_ros")
' "$(rs_stage_src)" <<<"${meta}"
}

@test "config, schema and launch files are installed to share/node_ros" {
  require_build
  local share f
  share="$(share_dir)"
  echo "share=${share}"
  for f in config/ros_node.param.yaml schema/ros_node.schema.json launch/ros_node.launch.xml; do
    [[ -f "${share}/${f}" ]] || { echo "missing ${share}/${f}"; return 1; }
    cmp -s "${share}/${f}" "${RS_SRC}/${f}" || { echo "${f} differs from the repo copy"; return 1; }
  done
}

# --- running node ------------------------------------------------------------

@test "ros2 launch (namespace /t): /t/ros_node subscribes input/data, publishes output/data" {
  start_launch
  wait_for_endpoints
  echo "subscribers: ${SUBS}"
  echo "publishers:  ${PUBS}"
  [ "${SUBS}" = "${IN_TOPIC}" ]
  [ "${PUBS}" = "${OUT_TOPIC}" ]
}

@test "ros2 launch: output is the input with the repo param file's prefix" {
  local prefix
  prefix="$(prefix_in "${RS_SRC}/config/ros_node.param.yaml")"
  [ -n "${prefix}" ] || { echo "repo param file has an empty processing.prefix"; false; }
  start_launch
  roundtrip hello
  echo "prefix=[${prefix}] received=[${RECEIVED}]"
  [ "${RECEIVED}" = "${prefix}hello" ]
}

@test "ros2 run with -p processing.prefix:=X overrides the param file" {
  local params
  params="$(repo_params)"
  start_run --params-file "${params}" -p processing.prefix:=X
  roundtrip hello
  echo "received=[${RECEIVED}]"
  [ "${RECEIVED}" = "Xhello" ]
}

@test "ros2 run without a param file: exits non-zero and logs a missing parameter" {
  require_build
  local params names
  params="$(repo_params)"
  # Every parameter the repo file sets (dotted names); the log must name one.
  names="$(python3 -c '
import sys, yaml
def walk(d, pre):
    for k, v in d.items():
        if isinstance(v, dict):
            yield from walk(v, pre + k + ".")
        else:
            yield pre + k
for n in walk(yaml.safe_load(open(sys.argv[1]))["/**"]["ros__parameters"], ""):
    print(n)
' "${params}")"
  run timeout --signal=INT 30 ros2 run node_ros ros_node --ros-args -r __ns:=/t
  echo "exit=${status}"
  echo "${output}"
  [ "${status}" -ne 0 ]
  [ "${status}" -ne 124 ] || { echo "node did not exit (timeout)"; false; }
  grep -qFf <(printf '%s\n' "${names}") <<<"${output}" ||
    { echo "log names none of: ${names}"; false; }
}

@test "ros2 run with a param file lacking processing.prefix: fails naming it" {
  require_build
  local params partial="${BATS_TEST_TMPDIR}/partial.param.yaml"
  params="$(repo_params)"
  python3 -c '
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
del d["/**"]["ros__parameters"]["processing"]["prefix"]
if not d["/**"]["ros__parameters"]["processing"]:
    del d["/**"]["ros__parameters"]["processing"]
yaml.safe_dump(d, open(sys.argv[2], "w"))
' "${params}" "${partial}"
  run timeout --signal=INT 30 ros2 run node_ros ros_node \
    --ros-args -r __ns:=/t --params-file "${partial}"
  echo "exit=${status}"
  echo "${output}"
  [ "${status}" -ne 0 ]
  [ "${status}" -ne 124 ] || { echo "node did not exit (timeout)"; false; }
  grep -qF 'processing.prefix' <<<"${output}"
}

# --- repo param file vs schema (gate) -----------------------------------------
# In this suite, not test/bats/repo: param_schema.sh needs PyYAML and
# jsonschema, which the devel-test image has and the test-tools image lacks.

@test "repo root has config/ros_node.param.yaml and schema/ros_node.schema.json" {
  [ -f "${RS_SRC}/config/ros_node.param.yaml" ] || { echo "missing config/ros_node.param.yaml"; false; }
  [ -f "${RS_SRC}/schema/ros_node.schema.json" ] || { echo "missing schema/ros_node.schema.json"; false; }
}

@test "param_schema.sh --repo . passes on the repo root" {
  [ -f "${RS_SRC}/config/ros_node.param.yaml" ] || { echo "missing config/ros_node.param.yaml"; false; }
  cd "${RS_SRC}"
  run script/lint/param_schema.sh --repo .
  echo "exit=${status}"
  echo "${output}"
  [ "${status}" -eq 0 ]
}

@test "the schema requires processing.prefix" {
  [ -f "${RS_SRC}/config/ros_node.param.yaml" ] || { echo "missing config/ros_node.param.yaml"; false; }
  local partial="${BATS_TEST_TMPDIR}/partial.param.yaml"
  python3 -c '
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
del d["/**"]["ros__parameters"]["processing"]["prefix"]
yaml.safe_dump(d, open(sys.argv[2], "w"))
' "${RS_SRC}/config/ros_node.param.yaml" "${partial}"
  run "${RS_SRC}/script/lint/param_schema.sh" "${partial}" "${RS_SRC}/schema/ros_node.schema.json"
  echo "exit=${status}"
  echo "${output}"
  [ "${status}" -eq 1 ]
  grep -q 'prefix' <<<"${output}"
}
