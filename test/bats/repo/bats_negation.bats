#!/usr/bin/env bats

setup() {
  load test_helper
}

ineffective_negations() {
  cd "$1" || return 1
  find test -type f -name '*.bats' | sort |
    xargs awk '
      FNR == 1 { intest = 0; cont = 0; hd = ""; pend = "" }
      hd != "" {
        l = $0
        if (hddash) sub(/^\t+/, "", l)
        if (l == hd) hd = ""
        next
      }
      {
        if (!cont) { cmd = ""; start = FNR }
        cmd = cmd " " $0
        if ($0 ~ /\\$/) { cont = 1; next }
        cont = 0
        c = cmd
        sub(/^[[:space:]]+/, "", c)
        sub(/[[:space:]]+$/, "", c)
        if (match(c, /<<-?[[:space:]]*['\''"]?[A-Za-z_][A-Za-z0-9_]*/) && substr(c, RSTART - 1, 1) != "<") {
          w = substr(c, RSTART, RLENGTH)
          hddash = (substr(w, 3, 1) == "-")
          sub(/^<<-?[[:space:]]*['\''"]?/, "", w)
          hd = w
        }
        if (!intest) {
          if (c ~ /^@test[[:space:]].*\{$/) { intest = 1; pend = "" }
          next
        }
        if (c == "}" && $0 ~ /^}/) { intest = 0; pend = ""; next }
        if (c == "" || c ~ /^#/) next
        if (pend != "") { print pend; pend = "" }
        if (c ~ /^![[:space:]]/ && c !~ /\|\|/) pend = FILENAME ":" start ": " c
      }
    '
}

@test "no @test in the test sources has a bare ! assertion before its last command" {
  run ineffective_negations "${RS_SRC}"
  echo "exit=${status}"
  echo "ineffective ! assertions:"
  echo "${output}"
  [ "${status}" -eq 0 ]
  [ -z "${output}" ]
}

@test "the scanner reports a bare ! before the last command and accepts the effective forms" {
  local root="${BATS_TEST_TMPDIR}/scan"
  mkdir -p "${root}/test"
  cat >"${root}/test/sample.bats" <<'BATS'
%test "a" {
  run x
  ! grep -q a <<<"${output}"
  [ "${status}" -eq 0 ]
}

%test "b" {
  ! grep -q a <<<"${output}"
}

%test "c" {
  ! grep -q a <<<"${output}" || false
  ! ready n || { echo x; return 1; }
  true
}

%test "d" {
  ! grep -q \
    a f
  # comment
  true
}

%test "e" {
  cat >f <<'EOF'
! not a command
}
EOF
  ! grep -q b f
  true
}

%test "f" {
  ! grep -q a f
  # trailing comment
}

helper() {
  ! grep -q a f
  true
}
BATS
  sed -i 's/^%test /@test /' "${root}/test/sample.bats"
  run ineffective_negations "${root}"
  echo "${output}"
  [ "${status}" -eq 0 ]
  [ "$(wc -l <<<"${output}")" -eq 3 ]
  grep -q '^test/sample.bats:3: ' <<<"${output}"
  grep -q '^test/sample.bats:18: ' <<<"${output}"
  grep -q '^test/sample.bats:29: ' <<<"${output}"
}
