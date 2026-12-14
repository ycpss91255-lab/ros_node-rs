#!/usr/bin/env bats

setup() {
  load test_helper
  CHECK="${RS_SRC}/test/sh/image_name_check.sh"
  WORK="${BATS_TEST_TMPDIR}/repo"
}

readme_template_section() {
  awk '/^## /{ on = ($0 == "## 從範本建立 node repo") ; next } on' "${RS_SRC}/README.md"
}

stage_self_names() {
  rm -rf "${WORK}"
  mkdir -p "${WORK}/.github/workflows"
  cp "${RS_SRC}/setup.toml" "${WORK}/setup.toml"
  cp "${RS_SRC}/.github/workflows/main.yaml" "${WORK}/.github/workflows/main.yaml"
}

@test "the repo suite receives GITHUB_REPOSITORY as <owner>/<repo>" {
  echo "GITHUB_REPOSITORY=${GITHUB_REPOSITORY:-<unset>}"
  [[ "${GITHUB_REPOSITORY:-}" =~ ^[^/[:space:]]+/[^/[:space:]]+$ ]]
}

@test "this repo's own image names pass the checker" {
  cd "${RS_SRC}"
  run sh "${CHECK}"
  echo "exit=${status}"
  echo "${output}"
  [ "${status}" -eq 0 ]
}

@test "this repo's names under a renamed origin fail and point at main.yaml" {
  stage_self_names
  git -C "${WORK}" init -q
  git -C "${WORK}" remote add origin https://github.com/example-org/renamed_node-rs.git
  cd "${WORK}"
  unset GITHUB_REPOSITORY
  run sh "${CHECK}"
  echo "exit=${status}"
  echo "${output}"
  [ "${status}" -eq 1 ]
  grep -E '\.github/workflows/main\.yaml.*image_name.*renamed_node-rs' <<<"${output}"
  grep -E '\.github/workflows/main\.yaml.*archive_name_prefix.*renamed_node-rs' <<<"${output}"
}

@test "README's rename step says just test checks the image names" {
  run readme_template_section
  echo "${output}"
  grep -E 'image_name_check\.sh' <<<"${output}"
  grep -E '`image_name`.*`just test`|`just test`.*`image_name`' <<<"${output}"
}
