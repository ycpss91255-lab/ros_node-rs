#!/usr/bin/env bash
# Shared by lint.sh / build.sh: run a command in the devel image with this
# repo mounted at /src/ros_node-rs and the ROS environment sourced.
#   rs_devel_run <ro|rw> <command string>
# rw is for `just build`, whose cargo output lands in <repo>/target/.

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

rs_devel_run() {
  local mode="$1" cmd="$2"
  local -a env_args=()
  if [[ "${mode}" == ro ]]; then
    # target/ cannot live on a read-only mount.
    env_args+=(-e CARGO_TARGET_DIR=/tmp/target)
  fi
  # compose needs the values build.sh (re)wrote to .env.generated
  # (IMAGE_NAME, PRIVILEGED, ...); base wrappers source the same file.
  docker compose --env-file "${repo_root}/.env.generated" run --rm -T --no-deps \
    -v "${repo_root}:/src/ros_node-rs:${mode}" \
    -w /src/ros_node-rs \
    "${env_args[@]}" \
    devel \
    bash -c "source /opt/ros/\${ROS_DISTRO}/setup.bash && ${cmd}"
}
