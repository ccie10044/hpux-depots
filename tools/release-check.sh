#!/bin/sh
# release-check.sh - does each GitHub release serve the depot that was built
# last? Downloads the depots of the releases without logging in, the way a
# reader does, and compares their sha256 with the files of the same name in
# the directory the build host writes its depots to.
#
# usage: release-check.sh <directory with the depots> [tag...]
# Run on the workstation: it needs gh for the list of releases, and curl.
# Without a tag it reads every release (about 900 MB). Exit 1 when a release
# serves something else than the local file, 2 when nothing could be read.
#
# On 2026-12-26 sixteen releases of 2026-12-17 to 2026-12-23 were behind their
# rebuilt depots, most of them from before -fno-tree-sra (README, gcc 4.6.1),
# and nothing said so. BEHIND means another file, not a better one: the newer
# zsh 5.9 depot was from before the flag too.
[ -d "$1" ] || { echo "usage: release-check.sh <directory with the depots> [tag...]" >&2; exit 2; }
dir=$1; shift
repo=ccie10044/hpux-depots
tmp=$(mktemp -d "${TMPDIR:-/tmp}/relchk.XXXXXX") || exit 2
trap 'rm -f "${tmp:?}/list" "${tmp:?}/depot"; rmdir "$tmp"' EXIT
trap 'exit 143' HUP INT TERM

gh api "repos/$repo/releases?per_page=100" --paginate -q '.[] | .tag_name as $t | .published_at as $p |
  .assets[] | select(.name | endswith(".depot")) | [$t, $p[0:10], .name, .browser_download_url] | @tsv' > "$tmp/list" || exit 2

n=0; behind=0; bad=0
tab=$(printf '\t')
while IFS=$tab read -r tag day name url; do
  if [ $# -gt 0 ]; then
    case " $* " in *" $tag "*) ;; *) continue ;; esac
  fi
  if ! curl -sS -f -L -m 600 -A release-check -o "$tmp/depot" "$url"; then
    echo "$tag $day UNREAD"; bad=$((bad + 1)); continue
  fi
  n=$((n + 1))
  pub=$(sha256sum < "$tmp/depot" | cut -c1-64)
  if [ ! -f "$dir/$name" ]; then
    echo "$tag $day no-local-file $pub"
  elif [ "$pub" = "$(sha256sum < "$dir/$name" | cut -c1-64)" ]; then
    echo "$tag $day same $pub"
  else
    echo "$tag $day BEHIND $pub"; behind=$((behind + 1))
  fi
done < "$tmp/list"
echo "release-check.sh: $n read, $behind behind, $bad unread"
[ $n -gt 0 ] || exit 2
[ $((behind + bad)) -eq 0 ]
