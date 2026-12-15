#!/usr/bin/env bats

setup() {
  load example_node_helper
  rt_setup
}

@test "runtime: node-ldd resolves every package executable's shared libraries" {
  local exe missing lib found=0 failed=0
  shopt -s globstar dotglob
  for exe in /opt/app/install/**/lib/"${PKG}"/**/*; do
    [[ -f "${exe}" && -x "${exe}" ]] || continue
    found=1
    run ldd "${exe}"
    missing="$(awk '/=> not found/ {print $1}' <<<"${output}")"
    if [[ -n "${missing}" ]]; then
      while read -r lib; do
        echo "${exe}: ${lib}"
      done <<<"${missing}"
      failed=1
    elif [[ "${status}" -ne 0 ]]; then
      echo "${exe}: ${output}"
      failed=1
    fi
  done
  [[ "${found}" -eq 1 ]] || { echo "no executables under lib/${PKG}"; return 1; }
  [[ "${failed}" -eq 0 ]]
}
