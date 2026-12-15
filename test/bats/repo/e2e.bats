#!/usr/bin/env bats

setup() {
  load test_helper
}

@test "just e2e is a top-level recipe" {
  run rs_just_recipes
  [ "${status}" -eq 0 ]
  grep -Fxq e2e <<<"${output}"
}

@test "just e2e ships example/input.yaml" {
  [ -f "${RS_SRC}/example/input.yaml" ]
}

@test "just e2e ships example/deploy.param.yaml" {
  [ -f "${RS_SRC}/example/deploy.param.yaml" ]
}

@test "just e2e ships example/expected.yaml" {
  [ -f "${RS_SRC}/example/expected.yaml" ]
}
