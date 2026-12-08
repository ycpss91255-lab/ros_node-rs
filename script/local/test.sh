#!/usr/bin/env bash
# `just test`: everything runs in Docker, nothing is built on the host.
#   1. build the devel-test image (ROS 2 Humble + Rust + bats, base build.sh)
#   2. test/bats/unit/ in that image, repo mounted read-only; the specs
#      stage the workspace and build fixtures in a scratch dir in the
#      container. Cargo runs offline: the image pre-fetched the crates.
#   3. test/bats/repo/ (justfile, CI workflow) in the test-tools image.
#   4. test/bats/image/ in the test-tools image with the host Docker
#      socket: the specs build Dockerfile stages (rust-base, devel with a
#      foreign host user) and inspect them. Images are tagged
#      ros_node-rs-spec:* locally, never pushed. One spec needs network
#      (crates.io).
# Extra args are passed to bats, e.g. `just test --filter gate`.
set -euo pipefail
# shellcheck source=script/local/_compose.sh
source "$(dirname "${BASH_SOURCE[0]}")/_compose.sh"
cd "${repo_root}"

./script/build.sh test

rc=0
# shellcheck disable=SC2016 # expanded in the container, not here
rs_compose_run test ro \
  -e RS_SRC=/src/ros_node-rs \
  -e RS_WS=/tmp/rs_ws \
  -e CARGO_NET_OFFLINE=true \
  -- 'exec bats --print-output-on-failure "$@" "${RS_SRC}/test/bats/unit"' \
  "$@" || rc=$?

# build.sh tags the local test-tools image with the base version.
docker run --rm \
  -v "${repo_root}:/src/ros_node-rs:ro" \
  -e RS_SRC=/src/ros_node-rs \
  "test-tools:$(cat .base/.version)" \
  bats --print-output-on-failure "$@" /src/ros_node-rs/test/bats/repo || rc=$?

docker run --rm \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v "${repo_root}:/src/ros_node-rs:ro" \
  -e RS_SRC=/src/ros_node-rs \
  "test-tools:$(cat .base/.version)" \
  bats --print-output-on-failure "$@" /src/ros_node-rs/test/bats/image || rc=$?

exit "${rc}"
