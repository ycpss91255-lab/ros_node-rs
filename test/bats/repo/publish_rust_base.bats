#!/usr/bin/env bats

setup() {
  load test_helper
}

@test "publish-rust-base requires a template repository push to main or a tag" {
  local condition terms
  condition="$(yq -e '.jobs."publish-rust-base".if' "${RS_SRC}/.github/workflows/main.yaml")"
  echo "publish-rust-base.if: ${condition}"
  terms="$(tr '\n' ' ' <<<"${condition}" | sed -E 's/[[:space:]]+/ /g; s/^ //; s/ $//; s/ *&& */\n/g')"

  grep -Fxq "github.event_name == 'push'" <<<"${terms}"
  grep -Fxq "(github.ref == 'refs/heads/main' || startsWith(github.ref, 'refs/tags/'))" <<<"${terms}"
  grep -Fxq "github.repository == 'ycpss91255-lab/ros_node-rs'" <<<"${terms}"
  [ "$(wc -l <<<"${terms}")" -eq 3 ]
}
