#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
#
# Publish release/ as a GitHub release, run by the workflow after build.sh.
# The notes carry a shortlog since the previous release of the same branch,
# laid out like the kernel.org announcements.

set -euo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
. "$ROOT/lib/common.sh"
. "$ROOT/lib/toolchain.sh"

KERNEL_DIR=${KERNEL_DIR:-$ROOT/kernel}
repo=${KERNEL_REPO%.git}
head=$(kernel_git rev-parse "origin/$KERNEL_BRANCH")
date=$(jakarta_date +%Y-%m-%d)
tag=${CODENAME,,}-${RELEASE_TYPE}-${date//-/}-r$GITHUB_RUN_NUMBER-${KERNEL_BRANCH//\//-}
# the kernel zips end in the date, other zips have a suffix after it
zips=("$ROOT"/release/*-[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9].zip)
shopt -s nullglob
modules=("$ROOT"/release/*-modules.tar.gz)
kernelsu=("$ROOT"/release/*-KernelSU-module.zip)
shopt -u nullglob
version=$(basename "${zips[0]}" | sed -E 's/.*-([0-9]+\.[0-9]+\.[0-9]+)-[0-9]{8}\.zip$/\1/')

# the previous release of this branch records its kernel head in a comment
base=$(gh api "repos/$GITHUB_REPOSITORY/releases?per_page=30" -q '.[].body' |
	sed -n -E \
		-e "s|^<!-- head $KERNEL_BRANCH $RELEASE_TYPE ([0-9a-f]{40}) -->\$|\1|p" \
		-e "s|^<!-- head $KERNEL_BRANCH ([0-9a-f]{40}) -->\$|\1|p" |
	head -n 1)
since=
if [ -n "$base" ]; then
	kernel_git cat-file -e "$base^{commit}" 2>/dev/null ||
		kernel_git fetch -q --deepen=2000 origin \
			"+refs/heads/$KERNEL_BRANCH:refs/remotes/origin/$KERNEL_BRANCH" || true
	kernel_git merge-base --is-ancestor "$base" "$head" 2>/dev/null && since=$base
fi

if [ -n "$since" ]; then
	heading="### Changes since [${since:0:12}]($repo/commit/$since)"
	shortlog=$(kernel_git shortlog --no-merges "$since..$head")
	stat=$(kernel_git diff --shortstat "$since" "$head")
	# GitHub rejects release bodies over 125000 chars
	if [ ${#shortlog} -gt 100000 ]; then
		shortlog="$(printf %s "$shortlog" | head -c 100000 | sed '$d')
... truncated, $(kernel_git rev-list --count --no-merges "$since..$head") commits in total"
	fi
else
	heading="### Last 10 commits"
	shortlog=$(kernel_git shortlog --no-merges --max-count=10 "$head")
	stat=
fi

{
	echo "## Aureole Kernel **$CODENAME** - $RELEASE_TYPE build"
	echo
	echo "\`$KERNEL_BRANCH\` @ [${head:0:12}]($repo/commit/$head) - $CLANG_VERSION - LTO $LTO"
	echo
	echo "| Variant | File | SHA256 |"
	echo "|---|---|---|"
	for zip in "${zips[@]}"; do
		variant=$(basename "$zip" | sed -E "s/^Aureole-$CODENAME-([A-Za-z]+)-.*/\1/")
		echo "| $(variant_label "$variant") | \`$(basename "$zip")\` | \`$(sha256sum "$zip" | cut -c1-16)\` |"
	done
	for file in "${modules[@]}"; do
		echo "| OPLUS modules | \`$(basename "$file")\` | \`$(sha256sum "$file" | cut -c1-16)\` |"
	done
	for file in "${kernelsu[@]}"; do
		echo "| KernelSU module | \`$(basename "$file")\` | \`$(sha256sum "$file" | cut -c1-16)\` |"
	done
	echo
	echo "$heading"
	echo
	echo '```'
	echo "$shortlog"
	[ -z "$stat" ] || printf '\n%s\n' "$stat"
	echo '```'
	echo
	echo "<!-- head $KERNEL_BRANCH $RELEASE_TYPE $head -->"
} > "$ROOT/release/notes.md"

prerelease=--prerelease
[ "$RELEASE_TYPE" != stable ] || prerelease=
gh release create "$tag" -R "$GITHUB_REPOSITORY" $prerelease \
	--title "Aureole Kernel $CODENAME $version ($date) - $RELEASE_TYPE build" \
	--notes-file "$ROOT/release/notes.md" \
	"${zips[@]}" "${modules[@]}" "${kernelsu[@]}" "$ROOT"/release/*-Image.gz
