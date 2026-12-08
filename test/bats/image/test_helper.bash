# Shared helpers for the image specs: build Dockerfile stages and inspect
# the result. Run in the test-tools image (bats, yq, docker CLI + buildx)
# with the host Docker socket mounted and the repo read-only at RS_SRC:
#
#   docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
#     -v "$PWD:/src/ros_node-rs:ro" -e RS_SRC=/src/ros_node-rs \
#     test-tools:<base-version> bats /src/ros_node-rs/test/bats/image
#
# Images are tagged under RS_SPEC_REPO (local only, never pushed).

RS_SRC="${RS_SRC:-$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)}"
RS_SPEC_REPO="${RS_SPEC_REPO:-ros_node-rs-spec}"
RS_TEST_TOOLS_IMAGE="${RS_TEST_TOOLS_IMAGE:-test-tools:$(cat "${RS_SRC}/.base/.version")}"
export RS_SRC RS_SPEC_REPO RS_TEST_TOOLS_IMAGE

# `--build-arg KEY=VALUE` for every [[build.args]] entry in setup.toml
# (BASE_IMAGE, apt mirrors, TZ), one word per line.
rs_setup_build_args() {
  yq -p toml -o tsv '.build.args[] | [.key, .value]' "${RS_SRC}/setup.toml" |
    while IFS=$'\t' read -r k v; do
      printf -- '--build-arg\n%s=%s\n' "${k}" "${v}"
    done
}

# rs_build_stage <stage> <tag> [extra docker build args...]
# Builds one Dockerfile target into the local image store. Output goes to
# stdout/stderr so a failing spec shows the build log.
rs_build_stage() {
  local stage="$1" tag="$2"
  shift 2
  local -a args=()
  mapfile -t args < <(rs_setup_build_args)
  # BuildKit resolves every FROM, so the test-tools stage needs its image
  # even for --target rust-base; build.sh tags it with the base version.
  docker buildx build --load --progress plain \
    --target "${stage}" -t "${tag}" \
    --build-arg "TEST_TOOLS_IMAGE=${RS_TEST_TOOLS_IMAGE}" \
    "${args[@]}" "$@" \
    "${RS_SRC}"
}

# rs_build_once <stage> <tag> [extra args...]: build once per bats run;
# the status lands in BATS_FILE_TMPDIR/<tag>.status, the log next to it.
rs_build_once() {
  local stage="$1" tag="$2"
  shift 2
  local key="${BATS_FILE_TMPDIR}/${tag//[^A-Za-z0-9_.-]/_}"
  if [[ ! -f "${key}.status" ]]; then
    local rc=0
    rs_build_stage "${stage}" "${tag}" "$@" >"${key}.log" 2>&1 || rc=$?
    echo "${rc}" >"${key}.status"
  fi
}

# rs_build_status <tag> / rs_build_log <tag>
rs_build_status() { cat "${BATS_FILE_TMPDIR}/${1//[^A-Za-z0-9_.-]/_}.status"; }
rs_build_log() { cat "${BATS_FILE_TMPDIR}/${1//[^A-Za-z0-9_.-]/_}.log"; }

# rs_in <image> [docker run opts...] -- <bash snippet>
# Runs a snippet with the image's entrypoint bypassed and ROS sourced when
# present, so specs see the image's contents, not a bringup script.
rs_in() {
  local image="$1"
  shift
  local -a opts=()
  while (($# > 0)) && [[ "$1" != -- ]]; do
    opts+=("$1")
    shift
  done
  shift
  docker run --rm --entrypoint /bin/bash "${opts[@]}" "${image}" -c \
    'if [ -n "${ROS_DISTRO:-}" ] && [ -f "/opt/ros/${ROS_DISTRO}/setup.bash" ]; then source "/opt/ros/${ROS_DISTRO}/setup.bash"; fi; '"$1"
}
