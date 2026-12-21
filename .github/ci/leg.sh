#!/bin/sh
# One CI leg per hosted job. A leg that passed for a tree under a CI definition is recorded as the remote ref
#   refs/ci/ok/<definition>/<tree>/<leg>
# and the same leg on the same tree and definition then ends green without running.
#
#   leg.sh id                 prints <definition>/<tree> of the checked-out commit
#   leg.sh hit <leg>          writes hit=true|false to $GITHUB_OUTPUT (stdout when unset); always exits 0
#   leg.sh all <prefix>...    for a push: writes all=true|false, whether every leg of legs.json whose name starts with a prefix has a
#                             recorded pass, from one ls-remote (two when a chain below applies); records the chain's full passes
#   leg.sh mark <leg> [mode]  records a pass (pushes the ref at HEAD); mode is full or affected, with CI_MODES only
#   leg.sh require            exits 1, naming the legs without a recorded pass, unless every leg of legs.json has one
#   leg.sh run <leg>          runs the leg's argv from legs.json
#
# definition = sha256 of `git ls-files -s .github`; tree = the tree actually checked out (a pull request's merge commit).
# A leg that does not run every test on a pull request (CI_MODES set; "modes": true in legs.json) is recorded as <leg>.full or
# <leg>.affected-<base>, <base> being the first 10 characters of the id of the tree the pull request's selection diffed against: the
# tree of the merge base of CI_BASE_SHA and HEAD, which is what tests/run.ts diffs (`git diff <base>...HEAD`).
# A pull request hits <leg>.full and <leg>.affected-<its base>. A push to a branch hits <leg>.full, or, for every mode leg at once,
# the chain: the tree has <leg>.affected-<b> for every mode leg and the tree whose id starts with <b> has <leg>.full for every mode leg.
# The full result then follows from stored results as far as the selection (tests/support/affected.ts) is sound: the base passed every
# file, and the files the change since the base can affect passed on this tree. The probe records <leg>.full for the tree, so the
# next pull request's base has its full pass. The same definition applies to all of them: a change under .github makes another
# definition and the selection runs every file for it (it forces `all`), as it does for package.json, the lockfile, bunfig, tsconfig,
# tests/run.ts and what it imports, core/kata-cli.ts (the Kata version) and scripts/vendor-core.ts.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
cmd=${1:-}
leg=$(printf %s "${2:-}" | sed 's,/,of,g')

tree=$(git rev-parse 'HEAD^{tree}')
definition=$(git ls-files -s .github | sha256sum | cut -d' ' -f1)
prefix=refs/ci/ok/$definition/$tree

# Reads need no credentials on a public repository; a token, when the job has one, makes a private one work too.
auth() {
	if [ -n "${GITHUB_TOKEN:-}" ]; then
		printf 'AUTHORIZATION: basic %s' "$(printf 'x-access-token:%s' "$GITHUB_TOKEN" | base64 | tr -d '\n')"
	fi
}
gitr() {
	if [ -n "${GITHUB_TOKEN:-}" ]; then
		git -c "http.extraheader=$(auth)" "$@"
	else
		git "$@"
	fi
}
has() {
	[ -n "$(gitr ls-remote origin "$prefix/$1")" ]
}
# The first 10 characters of the id of the tree a pull request's affected-test selection diffed against; fails when it is unknown.
base_tree10() {
	[ -n "${CI_BASE_SHA:-}" ] || return 1
	merge_base=$(git merge-base "$CI_BASE_SHA" HEAD 2>/dev/null) || return 1
	git rev-parse "$merge_base^{tree}" | cut -c1-10
}
# The refs a leg's pass can be read from in this event.
accepted() {
	if [ -z "${CI_MODES:-}" ]; then
		printf '%s\n' "$1"
	elif [ "${GITHUB_EVENT_NAME:-}" = pull_request ] && [ -n "${CI_BASE_SHA:-}" ]; then
		printf '%s\n' "$1.full"
		if base=$(base_tree10); then printf '%s\n' "$1.affected-$base"; fi
	else
		printf '%s\n' "$1.full"
	fi
}
passed() {
	for ref in $(accepted "$1"); do
		if has "$ref"; then return 0; fi
	done
	return 1
}
names() {
	sed -n 's/.*"name": *"\([^"]*\)".*/\1/p' "$here/legs.json"
}
# The legs that run only the affected test files on a pull request ("modes": true in legs.json).
mode_legs() {
	jq -r '.[] | select(.modes) | .name' "$here/legs.json"
}
# Whether the lines of $2 hold the line $1.
listed() {
	printf '%s\n' "$2" | grep -qxF "$1"
}
# The passes recorded for this tree, as names below $prefix/ (one ls-remote).
passes_of_tree() {
	gitr ls-remote origin "$prefix/*" 2>/dev/null | cut -f2 | sed "s,^$prefix/,," || true
}
# A push to a branch: when this tree's mode legs all passed as affected-<b> on a pull request and the tree b names has a full pass of
# every mode leg, records <leg>.full for this tree and prints it as the passes of this tree. $1 is this tree's passes.
chain() {
	legs=$(mode_legs)
	[ -n "$legs" ] || return 0
	for l in $legs; do listed "$l.full" "$1" || missing_full=1; done
	[ -n "${missing_full:-}" ] || return 0
	for b in $(printf '%s\n' "$1" | sed -n 's/^.*\.affected-\([0-9a-f]*\)$/\1/p' | sort -u); do
		for l in $legs; do listed "$l.affected-$b" "$1" || continue 2; done
		# Trees whose id starts with b that have a full pass of a mode leg, by their passes.
		base_refs=$(gitr ls-remote origin "refs/ci/ok/$definition/$b*/*.full" 2>/dev/null | cut -f2 || true)
		for base in $(printf '%s\n' "$base_refs" | cut -d/ -f5 | sort -u); do
			for l in $legs; do listed "refs/ci/ok/$definition/$base/$l.full" "$base_refs" || continue 2; done
			echo "Base tree $(printf %s "$base" | cut -c1-10) has a full pass of every test slice, and this tree passed the files its change affects."
			refspecs=
			for l in $legs; do refspecs="$refspecs HEAD:$prefix/$l.full"; done
			# shellcheck disable=SC2086
			gitr push --force "${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:?}.git" $refspecs >&2
			for l in $legs; do printf '%s\n' "$l.full"; done
			return 0
		done
	done
}

case "$cmd" in
id)
	printf '%s/%s\n' "$definition" "$tree"
	;;
hit)
	if passed "$leg"; then
		echo "CI pass found for tree $(printf %s "$tree" | cut -c1-10), leg $leg: nothing to run."
		echo hit=true >>"${GITHUB_OUTPUT:-/dev/stdout}"
	else
		echo hit=false >>"${GITHUB_OUTPUT:-/dev/stdout}"
	fi
	;;
all)
	shift
	[ "${GITHUB_EVENT_NAME:-}" = pull_request ] && { echo all=false >>"${GITHUB_OUTPUT:-/dev/stdout}"; exit 0; }
	found=$(passes_of_tree)
	extra=$(chain "$found")
	found=$(printf '%s\n%s\n' "$found" "$extra")
	mode_names=$(mode_legs | sed 's,/,of,g')
	for l in $(names); do
		wanted=
		for p in "$@"; do case $l in "$p"*) wanted=1 ;; esac; done
		[ -n "$wanted" ] || continue
		ref=$l
		if listed "$l" "$mode_names"; then ref=$l.full; fi
		if ! listed "$ref" "$found"; then
			echo "Leg $l has no pass for tree $(printf %s "$tree" | cut -c1-10): the jobs run."
			echo all=false >>"${GITHUB_OUTPUT:-/dev/stdout}"
			exit 0
		fi
	done
	echo "CI pass found for tree $(printf %s "$tree" | cut -c1-10), every leg: nothing to run."
	echo all=true >>"${GITHUB_OUTPUT:-/dev/stdout}"
	;;
mark)
	ref=$prefix/$leg
	if [ -n "${CI_MODES:-}" ]; then
		mode=${3:-full}
		if [ "$mode" = affected ]; then
			base=$(base_tree10) || { echo "No merge base with ${CI_BASE_SHA:-<unset>}: recording nothing."; exit 0; }
			mode=affected-$base
		fi
		ref=$ref.$mode
	fi
	: "${GITHUB_REPOSITORY:?}"
	gitr push --force "${GITHUB_SERVER_URL:-https://github.com}/$GITHUB_REPOSITORY.git" "HEAD:$ref"
	echo "Recorded $ref"
	;;
require)
	missing=
	for l in $(names); do
		if ! has "$l"; then missing="${missing:+$missing, }$l"; fi
	done
	if [ -n "$missing" ]; then
		echo "tree $(printf %s "$tree" | cut -c1-10) has no CI pass for: $missing" >&2
		exit 1
	fi
	echo "tree $(printf %s "$tree" | cut -c1-10) has a CI pass for every leg."
	;;
run)
	script=$(jq -r --arg leg "$2" '.[] | select(.name == $leg) | ((.env // {}) | to_entries[] | "export \(.key)=\(.value | @sh)"), "set -- \(.argv | map(@sh) | join(" "))"' "$here/legs.json")
	[ -n "$script" ] || { echo "leg.sh: no leg named $2 in legs.json" >&2; exit 2; }
	eval "$script"
	exec "$@"
	;;
*)
	echo "usage: leg.sh id | hit <leg> | all <prefix>... | mark <leg> [mode] | require | run <leg>" >&2
	exit 2
	;;
esac
