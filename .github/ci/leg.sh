#!/bin/sh
# One CI leg per hosted job. A leg that passed for a tree under a CI definition is recorded as the remote ref
#   refs/ci/ok/<definition>/<tree>/<leg>
# and the same leg on the same tree and definition then ends green without running.
#
#   leg.sh id                 prints <definition>/<tree> of the checked-out commit
#   leg.sh hit <leg>          writes hit=true|false to $GITHUB_OUTPUT (stdout when unset); always exits 0
#   leg.sh mark <leg> [mode]  records a pass (pushes the ref at HEAD); mode is full or affected, with CI_MODES only
#   leg.sh require            exits 1, naming the legs without a recorded pass, unless every leg of legs.json has one
#   leg.sh run <leg>          runs the leg's argv from legs.json
#
# definition = sha256 of `git ls-files -s .github`; tree = the tree actually checked out (a pull request's merge commit).
# A leg that does not run every test on a pull request (CI_MODES set) is recorded as <leg>.full or <leg>.affected-<base>;
# a push to a branch hits only <leg>.full, and a pull request also hits <leg>.affected-<its base> (CI_BASE_SHA).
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
# The refs a leg's pass can be read from in this event.
accepted() {
	if [ -z "${CI_MODES:-}" ]; then
		printf '%s\n' "$1"
	elif [ "${GITHUB_EVENT_NAME:-}" = pull_request ] && [ -n "${CI_BASE_SHA:-}" ]; then
		printf '%s\n' "$1.full" "$1.affected-$(printf %s "$CI_BASE_SHA" | cut -c1-10)"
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
mark)
	ref=$prefix/$leg
	if [ -n "${CI_MODES:-}" ]; then
		mode=${3:-full}
		if [ "$mode" = affected ]; then mode=affected-$(printf %s "${CI_BASE_SHA:?}" | cut -c1-10); fi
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
	echo "usage: leg.sh id | hit <leg> | mark <leg> [mode] | require | run <leg>" >&2
	exit 2
	;;
esac
