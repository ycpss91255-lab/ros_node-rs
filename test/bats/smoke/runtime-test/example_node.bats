#!/usr/bin/env bats

setup() {
  load example_node_helper
  rt_setup
}

teardown() {
  rt_teardown
}

@test "runtime: the ROS package is installed with ros_node, node_ready, its launch file and param file" {
  local share
  share="$(rt_share)" || { echo "${share}"; return 1; }
  run timeout --kill-after=5 60 ros2 pkg executables "${PKG}"
  echo "${output}"
  [ "${status}" -eq 0 ]
  grep -qx "${PKG} ros_node" <<<"${output}"
  grep -qx "${PKG} node_ready" <<<"${output}"
  [ -f "${share}/launch/ros_node.launch.xml" ] || { echo "missing ${share}/launch/ros_node.launch.xml"; return 1; }
  [ -f "${share}/config/ros_node.param.yaml" ] || { echo "missing ${share}/config/ros_node.param.yaml"; return 1; }
}

@test "runtime: ros2 run starts ros_node directly and it becomes ready" {
  local share
  share="$(rt_share)" || { echo "${share}"; return 1; }
  ! rt_ready "${RT_RUN_NODE}" || { echo "${RT_RUN_NODE} is ready before it was started"; return 1; }
  start_node ros2 run "${PKG}" ros_node --ros-args -r __ns:=/t --params-file "${share}/config/ros_node.param.yaml"
  rt_wait_ready "${RT_RUN_NODE}"
}

@test "runtime: ros2 launch starts ros_node from the installed launch file and it becomes ready" {
  rt_share >/dev/null || { rt_share; return 1; }
  ! rt_ready "${RT_LAUNCH_NODE}" || { echo "${RT_LAUNCH_NODE} is ready before it was launched"; return 1; }
  start_node ros2 launch "${PKG}" ros_node.launch.xml
  rt_wait_ready "${RT_LAUNCH_NODE}"
}

@test "runtime: node-ldd resolves every package executable's shared libraries" {
  local exe missing lib found=0 failed=0
  shopt -s globstar dotglob
  for exe in /opt/app/install/**/lib/"${PKG}"/**/*; do
    [[ -f "${exe}" && -x "${exe}" ]] || continue
    found=1
    run ldd "${exe}"
    missing="$(awk '/=> not found/ {print $1}' <<<"${output}")"
    if [[ -n "${missing}" ]]; then
      while read -r lib; do
        echo "${exe}: ${lib}"
      done <<<"${missing}"
      failed=1
    elif [[ "${status}" -ne 0 ]]; then
      echo "${exe}: ${output}"
      failed=1
    fi
  done
  [[ "${found}" -eq 1 ]] || { echo "no executables under lib/${PKG}"; return 1; }
  [[ "${failed}" -eq 0 ]]
}
