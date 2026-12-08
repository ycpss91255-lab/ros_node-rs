#!/usr/bin/env bats
# ros_node-rs#1 follow-up (shared image): the devel image's user is fixed
# -- USER_NAME=user, uid 1000 -- whatever account builds it. base's build
# passes the host's name/uid as USER_NAME / USER_UID build args; building
# with a foreign name/uid here stands in for any host and must not change
# the image user. CARGO_HOME (with the pre-fetched crates) must be usable
# by any uid, not only the image user.

load test_helper

DEVEL_TAG="${RS_SPEC_REPO}:devel-foreign-host"

setup_file() {
  rs_build_once devel "${DEVEL_TAG}" \
    --build-arg USER_NAME=hostperson --build-arg USER_GROUP=hostperson \
    --build-arg USER_UID=4321 --build-arg USER_GID=4321
}

@test "devel builds with a foreign host user's build args" {
  run rs_build_status "${DEVEL_TAG}"
  [ "${output}" = "0" ] || { rs_build_log "${DEVEL_TAG}" | tail -40; false; }
}

@test "devel image user is 'user' (id -un) regardless of the host account" {
  run docker run --rm --entrypoint id "${DEVEL_TAG}" -un
  echo "id -un=${output}"
  [ "${output}" = "user" ]
}

@test "devel image user has uid 1000 (id -u) regardless of the host uid" {
  run docker run --rm --entrypoint id "${DEVEL_TAG}" -u
  echo "id -u=${output}"
  [ "${output}" = "1000" ]
}

@test "devel: any uid can write the Cargo registry under CARGO_HOME" {
  # shellcheck disable=SC2016 # expanded in the container
  run rs_in "${DEVEL_TAG}" --user 4242:4242 -e HOME=/tmp -- '
    echo "CARGO_HOME=${CARGO_HOME:-<unset>}"; [ -n "${CARGO_HOME:-}" ] &&
    mkdir -p "${CARGO_HOME}/registry/spec-4242" &&
    touch "${CARGO_HOME}/registry/spec-4242/probe"'
  echo "${output}"
  [ "${status}" -eq 0 ]
}

@test "devel: any uid can cargo fetch + build a crate not yet in the registry" {
  # A crate the image did not pre-fetch, so cargo must WRITE the registry
  # (download into registry/cache, unpack into registry/src) as a uid that
  # is not the image user. Needs network to crates.io. (An offline build
  # of a pre-fetched crate only reads the registry, so it proves nothing.)
  # shellcheck disable=SC2016 # expanded in the container
  run rs_in "${DEVEL_TAG}" --user 4242:4242 -e HOME=/tmp -e CARGO_NET_OFFLINE=false -- '
    if ls "${CARGO_HOME}"/registry/cache/*/itoa-1.0.11.crate >/dev/null 2>&1; then
      echo "itoa 1.0.11 is pre-fetched in the image: pick another probe crate"; exit 2
    fi
    d="$(mktemp -d)" && mkdir -p "${d}/src" &&
    printf "[package]\nname = \"probe\"\nversion = \"0.0.0\"\nedition = \"2021\"\n\n[dependencies]\nitoa = \"=1.0.11\"\n" >"${d}/Cargo.toml" &&
    echo "fn main() { let _ = itoa::Buffer::new(); }" >"${d}/src/main.rs" &&
    cargo fetch --manifest-path "${d}/Cargo.toml" &&
    CARGO_TARGET_DIR="${d}/target" cargo build --manifest-path "${d}/Cargo.toml"'
  echo "${output}"
  [ "${status}" -eq 0 ]
}
