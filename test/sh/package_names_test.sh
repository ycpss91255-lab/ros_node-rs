#!/bin/sh
# Checks that the package names are renameable (ros_node-rs#8): downstream
# repos rename the template's core crate and ROS package to <module>_core and
# <module>_ros, so the tests keep both names in one file,
# test/package_names.sh (variables PKG and CORE), and the README tells how to
# rename them.
# Run: docker run --rm -v "$PWD":/w -w /w alpine:3.20 sh test/sh/package_names_test.sh
# POSIX sh + busybox grep/awk only. Prints FAIL lines, then PASS or FAILED.
#
# This file must not spell the names itself (check 1 covers it too), so
# they are built from parts.

DOC="${DOC:-README.md}"
NAMES_FILE="test/package_names.sh"
stem=node
want_pkg="${stem}_ros"
want_core="${stem}_core"
name_re="${stem}_(ros|core)"
failures=0

fail() {
	echo "FAIL: $*"
	failures=$((failures + 1))
}

# Body of section "## <title>": lines after the heading up to the next
# "## " heading (deeper headings belong to the section).
section() {
	awk -v want="## $1" '
		/^## / { insec = ($0 == want); next }
		insec
	' "$DOC"
}

# --- 1. no hard-coded package name in test/ outside test/package_names.sh ----
hits=$(grep -rnIE "$name_re" test | grep -v "^$NAMES_FILE:")
if [ -n "$hits" ]; then
	fail "package names hard-coded in test/ (use PKG / CORE from $NAMES_FILE):"
	printf '%s\n' "$hits" | cut -d: -f1,2 | sed 's/^/  /'
fi

# --- 2. test/package_names.sh defines PKG and CORE with the template's names ---
if [ ! -f "$NAMES_FILE" ]; then
	fail "$NAMES_FILE does not exist"
else
	grep -qxE "PKG=['\"]?${want_pkg}['\"]?" "$NAMES_FILE" ||
		fail "$NAMES_FILE does not set PKG=$want_pkg"
	grep -qxE "CORE=['\"]?${want_core}['\"]?" "$NAMES_FILE" ||
		fail "$NAMES_FILE does not set CORE=$want_core"
	# It must be plain POSIX sh that sources cleanly and sets both.
	got=$(sh -c ". ./$NAMES_FILE && printf '%s %s' \"\$PKG\" \"\$CORE\"" 2>&1)
	[ "$got" = "$want_pkg $want_core" ] ||
		fail "sourcing $NAMES_FILE gives PKG CORE = '$got', want '$want_pkg $want_core'"
fi

# --- 3. README: creating a node repo renames the packages ---------------------
sec='從範本建立 node repo'
if [ ! -f "$DOC" ]; then
	fail "$DOC does not exist"
elif ! grep -qxF "## $sec" "$DOC"; then
	fail "missing heading '## $sec' in $DOC"
else
	body=$(section "$sec")
	if printf '%s\n' "$body" | grep -qF "維持 \`$want_pkg\`"; then
		fail "section '## $sec' still says to keep (維持) \`$want_pkg\`"
	fi
	for s in \
		"$want_core" "$want_pkg" '<module>_core' '<module>_ros' \
		'Cargo.toml' 'core/Cargo.toml' 'ros/Cargo.toml' 'ros/package.xml' \
		'ros/src' 'launch/ros_node.launch.xml' "$NAMES_FILE" \
		'test/fixtures/topic_probe'; do
		printf '%s\n' "$body" | grep -qF -e "$s" ||
			fail "section '## $sec' does not mention '$s'"
	done
	# The rename itself: one line names an old and a new package name.
	printf '%s\n' "$body" | grep -E "$name_re" | grep -qF '<module>_' ||
		fail "section '## $sec' has no line renaming $want_core/$want_pkg to <module>_core/<module>_ros"
fi

# --- result ---------------------------------------------------------------------
if [ "$failures" -ne 0 ]; then
	echo "FAILED: $failures check(s) failed"
	exit 1
fi
echo "PASS"
exit 0
