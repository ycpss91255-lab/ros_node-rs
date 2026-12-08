#!/usr/bin/env bash
# `just lint`: cargo fmt --check + clippy, in the devel image.
set -euo pipefail
# shellcheck source=script/local/_cargo.sh
source "$(dirname "${BASH_SOURCE[0]}")/_cargo.sh"
cd "${repo_root}"

./script/build.sh devel
rs_devel_run ro \
  'cargo fmt --all --check && cargo clippy --workspace --all-targets --locked -- -D warnings'
