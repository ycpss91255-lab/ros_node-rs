#!/usr/bin/env bats
# Issue #9: the template ships interfaces.repos at the repo root (comments
# only: a commented vision_interfaces example), and the README's interface
# packages section describes that flow instead of a manual git clone.

setup() {
  load test_helper
}

# Body of the README section "## 介面套件", up to the next "## " heading.
readme_interfaces_section() {
  awk '/^## /{ on = ($0 == "## 介面套件") ; next } on' "${RS_SRC}/README.md"
}

@test "interfaces.repos exists at the repo root" {
  [ -f "${RS_SRC}/interfaces.repos" ]
}

@test "the template's interfaces.repos has only comments and blank lines" {
  [ -f "${RS_SRC}/interfaces.repos" ]
  run grep -vE '^[[:space:]]*(#.*)?$' "${RS_SRC}/interfaces.repos"
  echo "non-comment lines: ${output:-<none>}"
  [ -z "${output}" ]
}

@test "the template's interfaces.repos shows vision_interfaces pinned to tag v0.1.0 in its example" {
  [ -f "${RS_SRC}/interfaces.repos" ]
  grep -qE '^[[:space:]]*#.*vision_interfaces' "${RS_SRC}/interfaces.repos"
  grep -qE '^[[:space:]]*#[[:space:]]*version:[[:space:]]*v0\.1\.0[[:space:]]*$' "${RS_SRC}/interfaces.repos"
}

@test "README has an interface packages section" {
  run readme_interfaces_section
  [ -n "${output}" ]
}

@test "README interface packages section has no manual git clone" {
  run readme_interfaces_section
  echo "${output}"
  ! grep -q 'git clone' <<<"${output}"
}

@test "README interface packages section explains interfaces.repos, and modules/<name>/ for a pool repo" {
  run readme_interfaces_section
  echo "${output}"
  grep -q 'interfaces.repos' <<<"${output}"
  grep -q 'modules/<name>/' <<<"${output}"
}

# interfaces.packages (beside interfaces.repos): the packages to build, one
# per line. A repo like pipeline_scheduler holds more than its msgs
# package, so only the listed packages (and their dependencies) are built.

@test "the template's interfaces.repos example also shows pipeline_scheduler" {
  [ -f "${RS_SRC}/interfaces.repos" ]
  grep -qE '^[[:space:]]*#.*pipeline_scheduler' "${RS_SRC}/interfaces.repos"
}

@test "interfaces.packages exists at the repo root" {
  [ -f "${RS_SRC}/interfaces.packages" ]
}

@test "the template's interfaces.packages has only comments and blank lines" {
  [ -f "${RS_SRC}/interfaces.packages" ]
  run grep -vE '^[[:space:]]*(#.*)?$' "${RS_SRC}/interfaces.packages"
  echo "non-comment lines: ${output:-<none>}"
  [ -z "${output}" ]
}

@test "the template's interfaces.packages example lists vision_interfaces and pipeline_scheduler_msgs" {
  [ -f "${RS_SRC}/interfaces.packages" ]
  grep -qE '^[[:space:]]*#[[:space:]]*vision_interfaces[[:space:]]*$' "${RS_SRC}/interfaces.packages"
  grep -qE '^[[:space:]]*#[[:space:]]*pipeline_scheduler_msgs[[:space:]]*$' "${RS_SRC}/interfaces.packages"
}

@test "README interface packages section explains interfaces.packages" {
  run readme_interfaces_section
  echo "${output}"
  grep -q 'interfaces.packages' <<<"${output}"
}
