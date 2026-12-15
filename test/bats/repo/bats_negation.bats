#!/usr/bin/env bats

setup() {
  load test_helper
}

ineffective_negations() {
  cd "$1" || return 1
  find test -type f -name '*.bats' | sort |
    xargs awk '
      FNR == 1 { intest = 0; joining = 0; heredoc = ""; pending = "" }
      heredoc != "" {
        body = $0
        if (strip_tabs) sub(/^\t+/, "", body)
        if (body == heredoc) heredoc = ""
        next
      }
      {
        if (!joining) { joined = ""; start = FNR }
        joined = joined " " $0
        if ($0 ~ /\\$/) { joining = 1; next }
        joining = 0
        line = joined
        sub(/^[[:space:]]+/, "", line)
        sub(/[[:space:]]+$/, "", line)
        if (match(line, /<<-?[[:space:]]*['\''"]?[A-Za-z_][A-Za-z0-9_]*/) && substr(line, RSTART - 1, 1) != "<") {
          word = substr(line, RSTART, RLENGTH)
          strip_tabs = (substr(word, 3, 1) == "-")
          sub(/^<<-?[[:space:]]*['\''"]?/, "", word)
          heredoc = word
        }
        if (!intest) {
          if (line ~ /^@test[[:space:]].*\{$/) { intest = 1; pending = "" }
          next
        }
        if (line == "}" && $0 ~ /^}/) { intest = 0; pending = ""; next }
        if (line == "" || line ~ /^#/) next
        if (pending != "") { print pending; pending = "" }
        if (line ~ /^![[:space:]]/ && line !~ /\|\|/) pending = FILENAME ":" start ": " line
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
  run ! grep -q a f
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

@test "the scanner reports a bare ! when || appears only in quotes or a comment" {
  local root="${BATS_TEST_TMPDIR}/scan"
  mkdir -p "${root}/test"
  cat >"${root}/test/sample.bats" <<'BATS'
%test "quoted" {
  ! grep -Fq '||' <<<'||'
  true
}

%test "comment" {
  ! grep -q bad <<<"bad" # || false
  true
}
BATS
  sed -i 's/^%test /@test /' "${root}/test/sample.bats"
  run ineffective_negations "${root}"
  [ "${status}" -eq 0 ]
  diff -u - <(echo "${output}") <<'EXPECTED'
test/sample.bats:2: ! grep -Fq '||' <<<'||'
test/sample.bats:7: ! grep -q bad <<<"bad" # || false
EXPECTED
}
