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
