#!/usr/bin/env bash
# `just build`: build the devel image, then cargo build the workspace in it.
# Extra args go to cargo build, e.g. `just build --release`.
set -euo pipefail
# shellcheck source=script/local/_cargo.sh
source "$(dirname "${BASH_SOURCE[0]}")/_cargo.sh"
cd "${repo_root}"

./script/build.sh devel
extra=""
if (($# > 0)); then
  extra="$(printf ' %q' "$@")"
fi
rs_devel_run rw "cargo build --workspace --locked${extra}"
