#!/usr/bin/env bats

@test "runtime: every ros-env package has its C typesupport library" {
  local package lib path missing=0
  local packages="${BATS_TEST_DIRNAME}/ros-env-packages"
  [ -s "${packages}" ] || { echo "missing or empty ros-env package list"; return 1; }
  shopt -s globstar
  while read -r package; do
    lib="lib${package}__rosidl_typesupport_c.so"
    for path in "/opt/ros/${ROS_DISTRO}/lib/${lib}" /opt/{interfaces,app}/install/**/lib/"${lib}"; do
      if [ -f "${path}" ]; then
        continue 2
      fi
    done
    echo "missing ${lib}"
    missing=1
  done < "${packages}"
  [ "${missing}" -eq 0 ]
}
