#!/usr/bin/sh
# Install depots over the ones that are installed: the same version again, or
# a newer one. One at a time, and it stops at the first thing that is not as
# expected. It removes nothing.
#   sh install-over.sh check <list>     look, run swinstall's preview, install nothing
#   sh install-over.sh install <list>
# <list> has one line for each depot: tag, version, and the two numbers that
# cksum prints for the depot file.
PATH=/usr/bin:/usr/sbin:/sbin
export PATH
umask 022
MODE=$1
LIST=$2
die() { echo "INSTALL-STOP $1"; exit 1; }
case "$MODE" in check|install) ;; *) die "usage: install-over.sh check|install <list>";; esac
[ -r "$LIST" ] || die "no list $LIST"
one() {
  tag=$1 ver=$2 sum=$3 size=$4
  f=/build/depots/$tag-$ver-hppa-11.11.depot
  [ -f "$f" ] || die "$tag: no $f"
  set -- $(cksum "$f")
  [ "$1 $2" = "$sum $size" ] || die "$tag: cksum $1 $2, want $sum $size"
  [ -d "/opt/$tag/." ] || die "$tag: /opt/$tag is not there; this script only installs over one"
  was=$(swlist -l product -a revision "$tag" 2>/dev/null | grep -v '^#' | awk 'NF > 1 { print $2 }')
  [ -n "$was" ] || die "$tag is not installed"
  # A reinstall writes the depot's copy over a configuration file that was
  # edited since (sshd_config, sudoers). swverify compares the installed files
  # with what swinstall recorded, and the file is saved by hand first.
  if swverify "$tag" > "/build/log/install-over-$tag.before" 2>&1 < /dev/null; then :; else
    grep '^ERROR' "/build/log/install-over-$tag.before" | head -n 6
    die "$tag: installed files were changed since the installation, see /build/log/install-over-$tag.before"
  fi
  log=/build/log/install-over-$tag.log
  opt=
  [ "$MODE" = install ] || opt=-p
  rc=0
  swinstall $opt -x reinstall=true -s "$f" "$tag" > "$log" 2>&1 < /dev/null || rc=$?
  job=$(sed -n 's/.*swjob -a log \([^ ]*\) .*/\1/p' "$log" | head -n 1)
  [ -n "$job" ] || die "$tag: no job id in $log"
  swjob -a log "$job" @ "$(hostname):/" > "$log.job" 2>&1 < /dev/null
  err=$(cat "$log" "$log.job" | grep -c '^ERROR')
  wrn=$(cat "$log" "$log.job" | grep -c '^WARNING')
  if [ "$MODE" = check ]; then
    echo "$tag: installed $was, would install $ver: preview rc $rc, $err ERROR, $wrn WARNING, job $job"
    [ "$rc" = 0 ] && [ "$err" = 0 ] || die "$tag: see $log and $log.job"
    return 0
  fi
  now=$(swlist -l product -a revision "$tag" 2>/dev/null | grep -v '^#' | awk 'NF > 1 { print $2 }')
  st=$(swlist -l fileset -a state "$tag" 2>/dev/null | grep -v '^#' | awk 'NF > 1 { print $NF }' | sort -u | tr '\n' ' ')
  vrc=0
  swverify "$tag" > "$log.verify" 2>&1 < /dev/null || vrc=$?
  echo "$tag: was $was, now $now: swinstall rc $rc, $err ERROR, $wrn WARNING, state ${st% }, swverify rc $vrc, job $job"
  [ "$rc" = 0 ] && [ "$err" = 0 ] && [ "$now" = "$ver" ] && [ "${st% }" = configured ] && [ "$vrc" = 0 ] ||
    die "$tag: see $log, $log.job and $log.verify"
}
date
bdf /opt | tail -n 1
while read tag ver sum size; do
  [ -n "$tag" ] || continue
  one "$tag" "$ver" "$sum" "$size"
done < "$LIST"
bdf /opt | tail -n 1
date
echo INSTALL-DONE
