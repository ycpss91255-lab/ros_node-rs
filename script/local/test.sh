#!/usr/bin/env bash
# `just test`: everything runs in Docker, nothing is built on the host.
#   1. build the devel-test image (ROS 2 Humble + Rust + bats, base build.sh)
#   2. test/bats/unit/ in that image, repo mounted read-only; the specs
#      stage the workspace and build fixtures in a scratch dir in the
#      container. Cargo runs offline: the image pre-fetched the crates.
#   3. test/bats/repo/ (justfile, CI workflow) in the test-tools image.
# Extra args are passed to bats, e.g. `just test --filter gate`.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "${repo_root}"

./script/build.sh test

rc=0
# compose needs the generated values (IMAGE_NAME, PRIVILEGED, ...) that
# build.sh just (re)wrote; base wrappers source the same file.
docker compose --env-file .env.generated --profile test run --rm -T --no-deps \
  -v "${repo_root}:/src/ros_node-rs:ro" \
  -e RS_SRC=/src/ros_node-rs \
  -e RS_WS=/tmp/rs_ws \
  -e CARGO_NET_OFFLINE=true \
  test \
  bash -c 'source "/opt/ros/${ROS_DISTRO}/setup.bash" && exec bats --print-output-on-failure "$@" "${RS_SRC}/test/bats/unit"' \
  bats "$@" || rc=$?

# build.sh tags the local test-tools image with the base version.
docker run --rm \
  -v "${repo_root}:/src/ros_node-rs:ro" \
  -e RS_SRC=/src/ros_node-rs \
  "test-tools:$(cat .base/.version)" \
  bats --print-output-on-failure "$@" /src/ros_node-rs/test/bats/repo || rc=$?

exit "${rc}"
