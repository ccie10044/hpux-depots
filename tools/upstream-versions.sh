#!/bin/sh
# upstream-versions.sh - for each recipe, the version it builds and the
# newest release its upstream lists. Read it before a pass starts: zsh was
# published as 5.9 on 2026-12-20, and 5.9.1 had been out since 2026-05-31.
#
# usage: upstream-versions.sh [name...]
# Run on the workstation, from anywhere: it needs curl and GNU sort -V,
# which HP-UX does not have. Exit 1 when a recipe is behind its upstream,
# 2 when a list could not be read.
#
# A row of the table: recipe | version it builds | URL of the list | an
# extended regular expression that matches one release in that list | sed
# expression that cuts the match down to the version. A recipe that stays
# on one series on purpose (Python 3.8, OpenSSL 3.5, GCC 9) matches only
# that series, and the last column of the output says so.

here=`dirname "$0"`
R=`cd "$here/../recipes" && pwd`
tmp=${TMPDIR:-/tmp}/upv.$$
trap 'rm -f "$tmp" "$tmp.h"' 0

ver() { sed -n 's/^VER=//p' "$R/$1/build.sh" 2>/dev/null | head -1; }

# get URL: the body on stdout. A 429 is waited out as Retry-After says
# (60 s without one, 300 s at most), three times, on a count of its own;
# a 5xx answer or a network error gets two more tries.
get() {
  n429=0; nerr=0
  while :; do
    code=`curl -sS -L -m 60 -A upstream-versions -D "$tmp.h" -o "$tmp" -w '%{http_code}' "$1" 2>/dev/null`
    case $code in
    200) cat "$tmp"; return 0 ;;
    429)
      n429=`expr $n429 + 1`; [ $n429 -le 3 ] || return 1
      w=`tr -d '\r' < "$tmp.h" | sed -n 's/^[Rr]etry-[Aa]fter: *\([0-9][0-9]*\)$/\1/p' | tail -1`
      if [ -z "$w" ]; then
        d=`tr -d '\r' < "$tmp.h" | sed -n 's/^[Rr]etry-[Aa]fter: *\(.*[A-Za-z].*\)$/\1/p' | tail -1`
        [ -z "$d" ] || w=`expr \`date -d "$d" +%s 2>/dev/null || echo 0\` - \`date +%s\``
      fi
      case $w in ''|-*|0) w=60 ;; esac
      [ "$w" -le 300 ] || w=300
      sleep `expr $w + $$ % 3` ;;
    5??|000)
      nerr=`expr $nerr + 1`; [ $nerr -le 2 ] || return 1
      sleep `expr 2 \* $nerr` ;;
    *) return 1 ;;
    esac
  done
}

G=https://ftp.gnu.org/gnu
H=https://api.github.com/repos
table() {
cat << EOF
gmake|`ver gmake`|$G/make/|make-[0-9.]+\.tar\.gz|s/make-//;s/\.tar\.gz//|
bash|`ver bash`.`sed -n 's/.*through bash53-0*\([0-9]*\)\..*/\1/p' "$R/bash/build.sh"`|$G/bash/bash-5.3-patches/|bash53-[0-9]{3}|s/bash53-0*/5.3./|5.3 and its patches
gtar|`ver gtar`|$G/tar/|tar-[0-9.]+\.tar\.gz|s/tar-//;s/\.tar\.gz//|
gzip|`ver gzip`|$G/gzip/|gzip-[0-9.]+\.tar\.gz|s/gzip-//;s/\.tar\.gz//|
gpatch|`ver gpatch`|$G/patch/|patch-[0-9.]+\.tar\.gz|s/patch-//;s/\.tar\.gz//|
ggrep|`ver ggrep`|$G/grep/|grep-[0-9.]+\.tar\.xz|s/grep-//;s/\.tar\.xz//|
gsed|`ver gsed`|$G/sed/|sed-[0-9.]+\.tar\.xz|s/sed-//;s/\.tar\.xz//|
gawk|`ver gawk`|$G/gawk/|gawk-[0-9.]+\.tar\.xz|s/gawk-//;s/\.tar\.xz//|
diffutils|`ver diffutils`|$G/diffutils/|diffutils-[0-9.]+\.tar\.xz|s/diffutils-//;s/\.tar\.xz//|
findutils|`ver findutils`|$G/findutils/|findutils-[0-9.]+\.tar\.xz|s/findutils-//;s/\.tar\.xz//|
ncurses|`ver ncurses`|$G/ncurses/|ncurses-[0-9.]+\.tar\.gz|s/ncurses-//;s/\.tar\.gz//|
gcc95|`ver gcc95`|$G/gcc/|gcc-9\.[0-9]+\.[0-9]+/|s/gcc-//;s,/,,|the 9 series
gcc15|`sed -n 's,^SRC=/build/src/gcc-,,p' "$R/gcc15/resume.sh"`|$G/gcc/|gcc-15\.[0-9]+\.[0-9]+/|s/gcc-//;s,/,,|the 15 series
less|`ver less`|https://www.greenwoodsoftware.com/less/download.html|RECOMMENDED</strong> version [0-9]+|s/.*version //|the recommended release, not the beta
zlib|`ver zlib`|https://zlib.net/|zlib-[0-9.]+\.tar\.gz|s/zlib-//;s/\.tar\.gz//|
xz|`ver xz`|$H/tukaani-project/xz/releases/latest|"tag_name": *"v[0-9.]+"|s/.*"v//;s/"//|
perl|`ver perl`|https://www.cpan.org/src/5.0/|perl-5\.[0-9]*[02468]\.[0-9]+\.tar\.gz|s/perl-//;s/\.tar\.gz//|stable series only
openssl|`ver openssl`|$H/openssl/openssl/releases?per_page=100|"tag_name": *"openssl-3\.5\.[0-9]+"|s/.*openssl-//;s/"//|the 3.5 series
openssh|`ver openssh`|https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable/|openssh-[0-9.]+p[0-9]+\.tar\.gz|s/openssh-//;s/\.tar\.gz//|
curl|`ver curl`|https://curl.se/download/|curl-[0-9.]+\.tar\.xz|s/curl-//;s/\.tar\.xz//|
sudo|`ver sudo`|https://www.sudo.ws/dist/|sudo-1\.[0-9.]+(p[0-9]+)?\.tar\.gz|s/sudo-//;s/\.tar\.gz//|
mtr|`ver mtr`|https://www.bitwizard.nl/mtr/files/|mtr-[0-9.]+\.tar\.gz|s/mtr-//;s/\.tar\.gz//|the release archives, which ship configure
python3|`ver python3`|https://www.python.org/ftp/python/|"3\.8\.[0-9]+/"|s/"//g;s,/,,|the 3.8 series
ntp|`ver ntp`|https://www.ntp.org/downloads/|ntp-4\.[0-9.]+p[0-9]+\.tar\.gz|s/ntp-//;s/\.tar\.gz//|
tmux|`ver tmux`|$H/tmux/tmux/releases/latest|"tag_name": *"[0-9.]+[a-z]?"|s/.*: *"//;s/"//|
btop|`ver btop`|$H/aristocratos/btop/releases/latest|"tag_name": *"v[0-9.]+"|s/.*"v//;s/"//|
rsync|`ver rsync`|https://download.samba.org/pub/rsync/src/|rsync-[0-9.]+\.tar\.gz|s/rsync-//;s/\.tar\.gz//|
bzip2|`ver bzip2`|https://sourceware.org/pub/bzip2/|bzip2-[0-9.]+\.tar\.gz|s/bzip2-//;s/\.tar\.gz//|
zsh|`ver zsh`|https://www.zsh.org/pub/|zsh-[0-9.]+\.tar\.xz|s/zsh-//;s/\.tar\.xz//|
ansible|`ver ansible`|https://pypi.org/pypi/ansible-core/json|"2\.13\.[0-9]+"|s/"//g|the 2.13 series
gm4|`ver gm4`|$G/m4/|m4-[0-9.]+\.tar\.gz|s/m4-//;s/\.tar\.gz//|
nano|`ver nano`|$G/nano/|nano-[0-9.]+\.tar\.gz|s/nano-//;s/\.tar\.gz//|
coreutils|`ver coreutils`|$G/coreutils/|coreutils-[0-9.]+\.tar\.xz|s/coreutils-//;s/\.tar\.xz//|
git|`ver git`|https://www.kernel.org/pub/software/scm/git/|git-[0-9]+\.[0-9]+\.[0-9]+\.tar\.xz|s/git-//;s/\.tar\.xz//|
vim|`ver vim`|$H/vim/vim/tags|"name": *"v[0-9.]+"|s/.*"v//;s/"//|the newest tag; vim tags every patch
lz4|`ver lz4`|$H/lz4/lz4/releases/latest|"tag_name": *"v[0-9.]+"|s/.*"v//;s/"//|
zstd|`ver zstd`|$H/facebook/zstd/releases/latest|"tag_name": *"v[0-9.]+"|s/.*"v//;s/"//|
tree|`ver tree`|https://oldmanprogrammer.net/tar/tree/|tree-[0-9.]+\.tgz|s/tree-//;s/\.tgz//|
sqlite|`ver sqlite`|https://www.sqlite.org/download.html|^PRODUCT,[0-9.]+,[0-9]+/sqlite-autoconf-|s/^PRODUCT,//;s/,.*//|
socat|`ver socat`|http://www.dest-unreach.org/socat/download/|socat-[0-9.]+\.tar\.gz|s/socat-//;s/\.tar\.gz//|
jq|`ver jq`|$H/jqlang/jq/releases/latest|"tag_name": *"jq-[0-9.]+"|s/.*"jq-//;s/"//|
ncdu|`ver ncdu`|https://dev.yorhel.nl/download/|ncdu-1\.[0-9.]+\.tar\.gz|s/ncdu-//;s/\.tar\.gz//|the C version; ncdu 2 is Zig
lua|`ver lua`|https://www.lua.org/ftp/|lua-5\.[0-9.]+\.tar\.gz|s/lua-//;s/\.tar\.gz//|
pv|`ver pv`|https://www.ivarch.com/programs/pv.shtml|pv-[0-9.]+\.tar\.gz|s/pv-//;s/\.tar\.gz//|
dos2unix|`ver dos2unix`|https://dos2unix.sourceforge.io/|dos2unix-[0-9.]+\.tar\.gz|s/dos2unix-//;s/\.tar\.gz//|
iperf3|`ver iperf3`|https://downloads.es.net/pub/iperf/|iperf-3\.[0-9.]+\.tar\.gz|s/iperf-//;s/\.tar\.gz//|
gbc|`ver gbc`|https://ftp.gnu.org/gnu/bc/|bc-[0-9.]+\.tar\.gz|s/bc-//;s/\.tar\.gz//|
libiconv|`ver libiconv`|https://ftp.gnu.org/gnu/libiconv/|libiconv-[0-9.]+\.tar\.gz|s/libiconv-//;s/\.tar\.gz//|
gfile|`ver gfile`|https://astron.com/pub/file/|file-[0-9.]+\.tar\.gz|s/file-//;s/\.tar\.gz//|
netperf|`ver netperf`|$H/HewlettPackard/netperf/tags|"name": *"netperf-[0-9.]+"|s/.*"netperf-//;s/"//|tags; the project makes no releases
mandoc|`ver mandoc`|https://mandoc.bsd.lv/snapshots/|mandoc-[0-9.]+\.tar\.gz|s/mandoc-//;s/\.tar\.gz//|
mksh|`ver mksh`|https://mbsd.evolvis.org/MirOS/dist/mir/mksh/|mksh-R[0-9]+[a-z]?\.tgz|s/mksh-//;s/\.tgz//|
pkgconf|`ver pkgconf`|https://distfiles.ariadne.space/pkgconf/|pkgconf-[0-9.]+\.tar\.xz|s/pkgconf-//;s/\.tar\.xz//|
readline|`ver readline`.`sed -n 's/.*readline83-001 to -0*\([0-9]*\).*/\1/p' "$R/readline/build.sh"`|$G/readline/readline-8.3-patches/|readline83-[0-9]{3}|s/readline83-0*/8.3./|8.3 and its patches
gwhich|`ver gwhich`|$G/which/|which-[0-9.]+\.tar\.gz|s/which-//;s/\.tar\.gz//|
gtime|`ver gtime`|$G/time/|time-[0-9.]+\.tar\.gz|s/time-//;s/\.tar\.gz//|
bison|`ver bison`|$G/bison/|bison-[0-9.]+\.tar\.xz|s/bison-//;s/\.tar\.xz//|
gcpio|`ver gcpio`|$G/cpio/|cpio-[0-9.]+\.tar\.gz|s/cpio-//;s/\.tar\.gz//|
rlwrap|`ver rlwrap`|$H/hanslub42/rlwrap/releases/latest|"tag_name": *"v[0-9.]+"|s/.*"v//;s/"//|
xxhash|`ver xxhash`|$H/Cyan4973/xxHash/releases/latest|"tag_name": *"v[0-9.]+"|s/.*"v//;s/"//|
sipcalc|`ver sipcalc`|http://www.routemeister.net/projects/sipcalc/download.html|sipcalc-[0-9.]+\.tar\.gz|s/sipcalc-//;s/\.tar\.gz//|
ldns|`ver ldns`|https://nlnetlabs.nl/downloads/ldns/|ldns-[0-9.]+\.tar\.gz|s/ldns-//;s/\.tar\.gz//|
autossh|`ver autossh`|https://www.harding.motd.ca/autossh/|autossh-[0-9.]+[a-z]*\.tgz|s/autossh-//;s/\.tgz//|
whois|`ver whois`|$H/rfc1036/whois/tags|"name": *"v[0-9.]+"|s/.*"v//;s/"//|
net-snmp|`ver net-snmp`|$H/net-snmp/net-snmp/tags|"name": *"v[0-9.]+"|s/.*"v//;s/"//|
flex|`ver flex`|$H/westes/flex/releases/latest|"tag_name": *"v[0-9.]+"|s/.*"v//;s/"//|2.6.4 kept: the 2.7 line is days old
pcre2|`ver pcre2`|$H/PCRE2Project/pcre2/releases/latest|"tag_name": *"pcre2-[0-9.]+"|s/.*"pcre2-//;s/"//|
tcpdump|`ver tcpdump`|https://www.tcpdump.org/release/|tcpdump-[0-9.]+\.tar\.xz|s/tcpdump-//;s/\.tar\.xz//|
libpcap|`sed -n 's/^PCAPVER=//p' "$R/tcpdump/build.sh"`|https://www.tcpdump.org/release/|libpcap-[0-9.]+\.tar\.xz|s/libpcap-//;s/\.tar\.xz//|inside the tcpdump depot
wget|`ver wget`|$G/wget/|wget-[0-9.]+\.tar\.gz|s/wget-//;s/\.tar\.gz//|
lynx|`ver lynx`|https://invisible-mirror.net/archives/lynx/tarballs/|lynx[0-9.]+\.tar\.bz2|s/lynx//;s/\.tar\.bz2//|
fping|`ver fping`|$H/schweikert/fping/releases/latest|"tag_name": *"v[0-9.]+"|s/.*"v//;s/"//|
ckermit|`ver ckermit`|https://www.kermitproject.org/ftp/kermit/test/tar/|cku[0-9]+-beta[0-9]+\.tar\.gz|s/cku\([0-9]*\)-beta\([0-9]*\)\.tar\.gz/10.0.\1b\2/|the test versions of 10.0
expect|`ver expect`|https://sourceforge.net/projects/expect/files/Expect/|/Expect/[0-9.]+/|s,/Expect/,,;s,/,,|
tcl|`sed -n 's/^TCLVER=//p' "$R/expect/build.sh"`|https://sourceforge.net/projects/tcl/files/Tcl/|/Tcl/8\.6\.[0-9]+/|s,/Tcl/,,;s,/,,|inside the expect depot, the 8.6 series
stunnel|`ver stunnel`|https://www.stunnel.org/downloads.html|stunnel-[0-9.]+\.tar\.gz|s/stunnel-//;s/\.tar\.gz//|
logrotate|`ver logrotate`|$H/logrotate/logrotate/releases/latest|"tag_name": *"[0-9.]+"|s/.*: *"//;s/"//|
popt|`sed -n 's/^POPTVER=//p' "$R/logrotate/build.sh"`|$H/rpm-software-management/popt/releases/latest|"tag_name": *"popt-[0-9.]+-release"|s/.*"popt-//;s/-release"//|inside the logrotate depot
libxml2|`ver libxml2`|https://download.gnome.org/sources/libxml2/cache.json|libxml2-[0-9]+\.[0-9]+\.[0-9]+\.tar\.xz|s/libxml2-//;s/\.tar\.xz//|
libxslt|`ver libxslt`|https://download.gnome.org/sources/libxslt/cache.json|libxslt-[0-9]+\.[0-9]+\.[0-9]+\.tar\.xz|s/libxslt-//;s/\.tar\.xz//|
autoconf|`ver autoconf`|https://ftp.gnu.org/gnu/autoconf/|autoconf-[0-9]+\.[0-9]+\.tar\.xz|s/autoconf-//;s/\.tar\.xz//|
gnupg|`ver gnupg`|https://gnupg.org/ftp/gcrypt/gnupg/|gnupg-1\.4\.[0-9]+\.tar\.bz2|s/gnupg-//;s/\.tar\.bz2//|1.4 series only
msmtp|`ver msmtp`|https://marlam.de/msmtp/download/|msmtp-[0-9]+\.[0-9]+\.[0-9]+\.tar\.xz|s/msmtp-//;s/\.tar\.xz//|
tig|`ver tig`|$H/jonas/tig/releases/latest|"tag_name": *"tig-[0-9.]+"|s/.*"tig-//;s/"//|
uctags|`ver uctags`|$H/universal-ctags/ctags/releases/latest|"tag_name": *"v[0-9.]+"|s/.*"v//;s/"//|the numbered releases, not the weekly p tags
automake|`ver automake`|https://ftp.gnu.org/gnu/automake/|automake-[0-9]+\.[0-9]+(\.[0-9]+)?\.tar\.xz|s/automake-//;s/\.tar\.xz//|
libtool|`ver libtool`|https://ftp.gnu.org/gnu/libtool/|libtool-[0-9]+\.[0-9]+(\.[0-9]+)?\.tar\.xz|s/libtool-//;s/\.tar\.xz//|
nrpe|`ver nrpe`|$H/NagiosEnterprises/nrpe/releases/latest|"tag_name": *"nrpe-[0-9.]+"|s/.*"nrpe-//;s/"//|
cscope|`ver cscope`|https://sourceforge.net/projects/cscope/files/cscope/|/cscope/v?[0-9.]+[a-z]?/|s,/cscope/v*,,;s,/,,|
texinfo|`ver texinfo`|https://ftp.gnu.org/gnu/texinfo/|texinfo-[0-9]+\.[0-9]+(\.[0-9]+)?\.tar\.xz|s/texinfo-//;s/\.tar\.xz//|
mutt|`ver mutt`|http://ftp.mutt.org/pub/mutt/|mutt-[0-9]+\.[0-9]+\.[0-9]+\.tar\.gz|s/mutt-//;s/\.tar\.gz//|
monplugins|`ver monplugins`|$H/monitoring-plugins/monitoring-plugins/releases/latest|"tag_name": *"v[0-9.]+"|s/.*"v//;s/"//|
diffstat|`ver diffstat`|https://invisible-island.net/archives/diffstat/|diffstat-[0-9]+\.[0-9]+\.tgz|s/diffstat-//;s/\.tgz//|
lzip|`ver lzip`|https://download.savannah.gnu.org/releases/lzip/|lzip-[0-9]+\.[0-9]+\.tar\.gz|s/lzip-//;s/\.tar\.gz//|
dialog|`ver dialog`|https://invisible-island.net/archives/dialog/|dialog-1\.[0-9]+-[0-9]+\.tgz|s/dialog-//;s/\.tgz//;s/-/./|
picocom|`ver picocom`|$H/npat-efault/picocom/tags|"name": *"[0-9]+\.[0-9]+"|s/.*"name": *"//;s/"//|
indent|`ver indent`|https://ftp.gnu.org/gnu/indent/|indent-[0-9]+\.[0-9]+(\.[0-9]+)?\.tar\.gz|s/indent-//;s/\.tar\.gz//|
gperf|`ver gperf`|https://ftp.gnu.org/gnu/gperf/|gperf-[0-9]+\.[0-9]+(\.[0-9]+)?\.tar\.gz|s/gperf-//;s/\.tar\.gz//|
cabextract|`ver cabextract`|https://www.cabextract.org.uk/|cabextract-[0-9]+\.[0-9]+\.tar\.gz|s/cabextract-//;s/\.tar\.gz//|
tcsh|`ver tcsh`|https://astron.com/pub/tcsh/|tcsh-[0-9]+\.[0-9]+\.[0-9]+\.tar\.gz|s/tcsh-//;s/\.tar\.gz//|
joe|`ver joe`|https://sourceforge.net/projects/joe-editor/rss?path=/JOE%20sources|joe-[0-9]+\.[0-9]+\.tar\.gz|s/joe-//;s/\.tar\.gz//|
groff|`ver groff`|https://ftp.gnu.org/gnu/groff/|groff-[0-9]+\.[0-9]+(\.[0-9]+)?\.tar\.gz|s/groff-//;s/\.tar\.gz//|
nmap|`ver nmap`|https://nmap.org/dist/|nmap-[0-9]+\.[0-9]+\.tar\.bz2|s/nmap-//;s/\.tar\.bz2//|
nginx|`ver nginx`|https://nginx.org/en/download.html|nginx-1\.[0-9]*[02468]\.[0-9]+\.tar\.gz|s/nginx-//;s/\.tar\.gz//|
parallel|`ver parallel`|https://ftp.gnu.org/gnu/parallel/|parallel-[0-9]{8}\.tar\.bz2|s/parallel-//;s/\.tar\.bz2//|
screen|`ver screen`|$G/screen/|screen-[0-9.]+\.tar\.gz|s/screen-//;s/\.tar\.gz//|
datamash|`ver datamash`|$G/datamash/|datamash-[0-9.]+\.tar\.gz|s/datamash-//;s/\.tar\.gz//|
lftp|`ver lftp`|https://lftp.yar.ru/ftp/|lftp-[0-9.]+\.tar\.gz|s/lftp-//;s/\.tar\.gz//|
EOF
  # The numbered packages of docs/NEXT-100.md and the eight beside them: the
  # version in Homebrew's formula, which is where their checksums come from.
  # name:formula where the two differ.
  for p in \
    pwgen par figlet pigz wdiff detox fdupes duff dtach abduco lrzsz \
    minicom cksfv rhash ncompress rzip lzo lzop brotli zopfli libdeflate \
    bzip3 pbzip2 ed vttest mawk nawk:awk unrtf html2text cmark discount \
    lowdown bbe nkf uchardet enca recode ispell aspell hunspell bvi \
    vbindiff vile help2man moreutils re2c ragel nasm yasm bmake remake \
    samurai cflow cdecl astyle uncrustify cppcheck splint global pmccabe \
    rcs cvs quilt gettext peg tcl:tcl-tk quickjs duktape mujs jimtcl \
    newlisp gforth yash ksh93 netcat ncftp axel dnstracer links tinyproxy \
    lighttpd haproxy dropbear iperf2:iperf nuttcp siege memcached redis \
    unbound nsd s-nail fetchmail ddrescue mtools stress gdbm calc remind \
    calcurse vifm byacc jo dash:dash-shell units:gnu-units patchutils \
    colordiff enscript hexedit
  do
    [ -f "$R/${p%%:*}/build.sh" ] || continue
    printf '%s|%s|https://formulae.brew.sh/api/formula/%s.json|%s|%s|\n' "${p%%:*}" "`ver "${p%%:*}"`" "${p##*:}" \
      '"versions": *\{"stable": *"[^"]+"' 's/.*"stable": *"//;s/"//'
  done
}

status=0
printf '%-10s %-10s %-10s %s\n' recipe builds upstream state
table | while IFS='|' read -r name have url re cut note; do
  if [ $# -gt 0 ]; then
    case " $* " in *" $name "*) ;; *) continue ;; esac
  fi
  if body=`get "$url"`; then
    new=`printf '%s\n' "$body" | grep -oE -e "$re" | sed -e "$cut" | sort -V -u | tail -1`
  else
    new=
  fi
  if [ -z "$new" ]; then
    state="NO LIST"; new='?'
  elif [ "$new" = "$have" ]; then
    state=current
  elif [ "`printf '%s\n%s\n' "$have" "$new" | sort -V | tail -1`" = "$new" ]; then
    state=BEHIND
  else
    state="ahead of the list"
  fi
  [ -z "$note" ] || state="$state ($note)"
  printf '%-10s %-10s %-10s %s\n' "$name" "$have" "$new" "$state"
done > "$tmp.out"
cat "$tmp.out"
grep -q ' BEHIND' "$tmp.out" && status=1
grep -q ' NO LIST' "$tmp.out" && status=2
rm -f "$tmp.out"
exit $status
