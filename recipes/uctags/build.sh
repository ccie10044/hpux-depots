#!/usr/bin/sh
# Universal Ctags 6.2.1 for HP-UX 11.11 (PA-RISC, 32-bit), built with GCC
# 9.5.0: the programs ctags, readtags and optscript, 42 manual pages, the
# license and a README.hpux, under /opt/uctags.
# Run three times on 2026-12-25 and 26 (queue jobs 276, 282 and 287); the
# third built the depot. Both stops before it were the smoke test's own:
# it wanted an empty stderr where ctags 6.2.1 always prints two warnings,
# and then left the file with those two lines behind.
#
# HP-UX has a ctags of its own (/usr/bin/ctags, /usr/ccs/bin/ctags and
# ctags(1)), and they stay as they are: the links the depot makes are
# /usr/local/bin/uctags and /usr/local/bin/readtags, and uctags.1 and
# readtags.1 in /usr/local/man/man1 (recipes/uctags/uctags.configure).
#
# Source: https://github.com/universal-ctags/ctags/releases/download/v6.2.1/universal-ctags-6.2.1.tar.gz
#   sha256 2c63efe9e0e083dc50e6fdd8c5414781cc8873d8c8940cf553c01870ed962f8c
#   3122094 bytes, cksum 3339575126
# v6.2.1 (2025-10-25) is the newest release. It has no signature and no
# checksum file of the maintainers. The sha256 is the "digest" that the
# GitHub release API gives for this asset, and the file fetched on
# 2026-12-25 has it: the file is the one GitHub stores for the release, and
# that is all it shows. It is the release archive (with configure and the
# generated manual pages), not the archive GitHub makes of the tag.
#
# What is built, and what each "no" takes away:
# - Static: the programs load libc.2 and libdld.2 (and libm.2 when
#   configure finds isnan() there) and nothing else. Not --enable-static,
#   which is "-static" for the whole link and would take the libc archive.
# - --disable-xml: no libxml2. Gone are the nine parsers of XML_PARSER_LIST
#   (main/parsers_p.h:16): DBusIntrospect, Glade, Maven2, PlistXML, RelaxNG,
#   SVG, XRC, XML and XSLT, and the feature "xpath".
# - --disable-yaml: no libyaml. Gone are Yaml, AnsiblePlaybook,
#   I18nRubyGem, OpenAPI and YamlFrontMatter (YAML_PARSER_LIST), and the
#   feature "yaml".
# - --disable-json: no jansson. Gone are --output-format=json and the
#   interactive mode (--_interactive), features "json" and "interactive".
# - --disable-pcre2: gone are the {pcre2} flag of --regex-<LANG> (a
#   warning then: main/lregex.c:1513) and the one parser written with it,
#   RDoc (OPTLIB2C_PCRE2_PARSER_LIST).
# - --disable-seccomp: the sandbox of the interactive mode, Linux only.
# - --disable-threads: ctags starts no thread, and gnulib then asks for no
#   thread library and compiles its locks to nothing (as recipes/wget).
# - iconv: yes, GNU libiconv, linked from its archive. It is what
#   --input-encoding and --output-encoding convert with. The archive is
#   copied into a directory of its own under /build/src, so that -liconv
#   can find nothing but an archive, and the build needs no patch for it:
#   configure's first test (configure.ac:909, iconv_open() with -liconv)
#   passes with <iconv.h> of /opt/libiconv/include. Not the libc iconv: it
#   faults on the call that main/mbcs.c:99 makes after every line (README,
#   tools/depot-iconv.sh). The smoke test converts a line.
# - 150 languages: the 144 of PARSER_LIST, the 5 of PEG_PARSER_LIST
#   (Varlink, Kotlin, Thrift, Elm, TOML) and "Unknown", the fallback parser
#   (main/parse.c:138). The recipe counts the two lists in the source and
#   the smoke test compares with --list-languages.
#
# What the source wants of the host, and what the recipe does about it:
# - packcc. The five PEG parsers are generated at build time by
#   misc/packcc/src/packcc.c, which "make" compiles with one command and no
#   library (Makefile.in:7955). On this host that program needs two things
#   it would not get: a vsnprintf() that returns the length for a null
#   buffer (packcc.c:868; the 11.11 libc returns -1 and packcc ends with
#   "Internal error") and strnlen() (packcc.c:391). The recipe compiles
#   packcc itself, before configure, with the printf shim and the strnlen
#   below, tries it on peg/varlink.peg, and checks afterwards that "make"
#   did not compile it again.
# - Nothing else under misc/ runs in the build. misc/optlib2c and
#   misc/txt2cstr are perl and would rewrite the optlib/*.c and dsl/*.c the
#   release ships (Makefile.in:7962-7968, when configure finds a perl):
#   ac_cv_prog_perl_found=no keeps the shipped files. rst2man, rst2html and
#   pegof are switched off by name. The man directory is not entered at
#   all: its "all" writes ../docs/man/*.rst with a sed expression that is
#   "[[:<:]]" for any sed but GNU's (man/GNUmakefile.in:1093), and it
#   builds no page without rst2man anyway. So the recipe runs "make" in
#   gnulib and then "make all-am" at the top, which is what "make all" does
#   without the third directory.
# - strnlen(). The libc has none. recipes/uctags/strnlen.c says who calls
#   it; the function is in libuctagscompat.a at the end of LIBS and its
#   declaration in the forced header, as a libc that has it would give it.
# - printf. The sources take lengths from vsnprintf() (main/mio.c:786 with
#   a one-byte buffer, main/options.c:675 for its own asprintf, packcc as
#   above) and gnulib and the generated parsers have %zu. So everything is
#   compiled with the printf names of tools/hpuxc99.h and linked with
#   libhpuxc99.a, and tools/depot-printf.sh -t looks at every object. The
#   header's last line, "#define iconv hpux_iconv", is left out: it is for
#   the libc iconv, and GNU libiconv's <iconv.h> has a #define iconv of its
#   own. main/gcc-attr.h:18 says __attribute__((format (printf, ...))),
#   which the #define turns into "hpux_printf": GCC answers each with the
#   warning "'hpux_printf' is an unrecognized format function type" and
#   checks no format there. The recipe counts those apart.
# - Regular expressions: gnulib's, with --with-included-regex (configure
#   then defines regcomp to rpl_regcomp). Not the libc regcomp(): it counts
#   bytes unless LC_COLLATE is a UTF-8 locale (README), and ctags gives
#   --regex-<LANG> patterns to it. The feature list then has gnulib_regex,
#   and the recipe looks for rpl_regcomp among the symbols of the program
#   and for regcomp among its imports.
# - fnmatch: gnulib's, with gl_cv_func_fnmatch_posix=no (--exclude and the
#   file name patterns of the language maps, main/strlist.c:234). The libc
#   one is wrong outside the C locale (tools/depot-fnmatch.sh). ctags never
#   calls setlocale(), so it would not meet that fault today; the gnulib
#   one costs nothing and the gate can then be a plain "none imports it".
# - Sorting: --disable-external-sort. The default is system("sort -u ...")
#   on the tags file (main/sort.c:139), with HP's sort from PATH. That call
#   is the only place in main/, parsers/, dsl/, libreadtags/, optlib/, peg/
#   and gnulib/ where the program starts another one, and with this switch
#   it is not compiled: the recipe checks that none of the three programs
#   imports system, popen, fork, vfork or an exec function. (acutest.h of
#   utiltest forks; that program is built and not shipped.)
# - Temporary files: mkstemp() on $TMPDIR/tags.XXXXXX, or on the directory
#   compiled in (main/routines.c:890, tempFileFP). They are made for tags
#   written to standard output, for -x and for -e. configure compiles in
#   the TMPDIR of the build unless it is told: --enable-tmpdir=/tmp. Every
#   run of the smoke test has TMPDIR in its scratch directory.
# - 64-bit offsets: AC_SYS_LARGEFILE puts _FILE_OFFSET_BITS 64 into
#   config.h. The sources use fseek/ftell, fgetpos/fsetpos, truncate() and
#   ftruncate() and nothing with "64" in its name, no fseeko, no pread.
#   recipes/uctags/probe.c tries those calls and scandir() with the 64-bit
#   struct dirent, and tools/make-implicit.sh reads both make outputs.
# - File names: FILENAME_MAX and NAME_MAX (14 in HP's headers) appear only
#   in main/portable-dirent_p.h, the directory code for Windows. Paths are
#   kept in strings that grow; getcwd() gets PATH_MAX (main/routines.c:429).
#   The smoke test runs in a directory and on a file with longer names.
# - What ctags reads at start (main/options.c:3811, preload_path_list):
#   every *.ctags file under $XDG_CONFIG_HOME/ctags or $HOME/.config/ctags,
#   $HOME/.ctags.d, ./.ctags.d and ./ctags.d. No file with a compiled-in
#   name: that would be CUSTOM_CONFIGURATION_FILE, which only
#   --enable-custom-config defines; the recipe checks config.h and the
#   feature list for it. Every ctags of the smoke test has "--quiet
#   --options=NONE" first, which skips them all, but one, which reads an
#   option file from a HOME the test wrote. recipes/uctags/run.pl gives
#   each program an environment made from nothing.
# - No 64-bit multiplication by a constant: tools/src-mul64.sh lists none
#   in main/, parsers/, dsl/, extra-cmds/, libreadtags/, optlib/, gnulib/,
#   peg/*.h and packcc.c (run on the workstation; the five generated
#   parsers are not there to read before the build), so GCC 9.5 should not
#   sit on a file for a minute per multiply.
#
# The manual pages. The release has them as man/*.in, written by rst2man.
# recipes/uctags/manfix.pl takes out what HP's nroff cannot read (the three
# macro definitions at the top, with names longer than two characters) and
# fills in the three names; tools/man-hpux.pl -s does the quotes. 42 of the
# 43 pages are in the depot. ctags-lang-i18nrubygem.7 is not: its parser
# needs libyaml and its examples are Japanese text.
#
# Not run: the package's own tests. recipes/uctags/check.sh runs the three
# parts that fit this host and says why the others do not.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/uctags-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=6.2.1
SRC=/build/src/universal-ctags-${VER}
STAGE=/build/pkg/uctags-${VER}
DEPOT=/build/depots/uctags-${VER}
PSF=/build/src/uctags.psf
P="$STAGE/opt/uctags"
X="$P/bin/ctags"
# The printf shim, as tools/hpuxc99.sh builds it.
C99=/build/src/uctags-c99
# The forced header, the two archives ctags is linked with, and the
# converted manual pages.
K=/build/src/uctags-kit
# Longer than 14 characters, as is the name of the C file of the test.
T=/build/tmp/uctags-smoke-check.$$
ICONV=/opt/libiconv
R=/sd/xfer/recipes
RUN=$R/uctags-run.pl
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar
# configure stops without a pkg-config program, whatever is switched off
# (configure:22219, "pkg-config not found").
PKGC=/opt/pkgconf/bin/pkg-config
# Part 10 of the smoke test, when it is installed.
VIM=/opt/vim/bin/vim
# The pages of the depot: man/<name>.in of the release.
PAGES="ctags.1 readtags.1 tags.5 ctags-json-output.5
  ctags-client-tools.7 ctags-faq.7 ctags-incompatibilities.7 ctags-optlib.7
  ctags-lang-asm.7 ctags-lang-autoit.7 ctags-lang-automake.7
  ctags-lang-c++.7 ctags-lang-c.7 ctags-lang-clojure.7 ctags-lang-cuda.7
  ctags-lang-elm.7 ctags-lang-emacslisp.7 ctags-lang-fortran.7
  ctags-lang-gdscript.7 ctags-lang-iPythonCell.7 ctags-lang-inko.7
  ctags-lang-javascript.7 ctags-lang-julia.7 ctags-lang-kconfig.7
  ctags-lang-ldscript.7 ctags-lang-lex.7 ctags-lang-lisp.7
  ctags-lang-make.7 ctags-lang-markdown.7 ctags-lang-meson.7
  ctags-lang-powershell.7 ctags-lang-python.7 ctags-lang-r.7
  ctags-lang-rmarkdown.7 ctags-lang-scheme.7 ctags-lang-scss.7
  ctags-lang-sql.7 ctags-lang-systemtap.7 ctags-lang-tcl.7
  ctags-lang-terraform.7 ctags-lang-verilog.7 ctags-lang-vim.7"

eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks in
# /wrk/pa20_32-4.6.1/lib. The other recipes make that link when it is
# missing; this one writes nothing outside /build and says so instead.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
# The depot goes to /sd/out at the end. The other recipes mount it when it
# is not mounted; mount writes /etc/mnttab, so this one asks first and stops.
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# One order for sort and one language for messages, whoever starts this.
LANG=C
LC_ALL=C
export LANG LC_ALL
umask 022

# What the build, the smoke test and the packaging take from other depots,
# from the system and from the staging share, asked for before the compile.
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$GTAR" /usr/contrib/bin/gzip \
    /usr/ccs/bin/nm /usr/ccs/bin/odump /usr/bin/env /usr/sbin/swpackage \
    /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for c in tbl neqn nroff col cksum awk ar cmp diff find sort printf; do
  if ! type "$c" > /dev/null 2>&1; then
    echo "REFUSE: no $c in $PATH"
    exit 1
  fi
done
for f in /sd/xfer/src/universal-ctags-${VER}.tar.gz \
    $R/uctags-probe.c $R/uctags-strnlen.c $R/uctags-run.pl \
    $R/uctags-manfix.pl $R/uctags.psf $R/uctags.configure \
    $R/uctags.unconfigure \
    /sd/xfer/tools/hpuxc99.sh /sd/xfer/tools/hpuxc99.c \
    /sd/xfer/tools/hpuxc99.h /sd/xfer/tools/hpuxc99-iconv.c \
    /sd/xfer/tools/hpuxc99-test.c /sd/xfer/tools/man-hpux.pl \
    /sd/xfer/tools/make-implicit.sh /sd/xfer/tools/depot-deps.sh \
    /sd/xfer/tools/depot-printf.sh /sd/xfer/tools/depot-pread.sh \
    /sd/xfer/tools/depot-iconv.sh /sd/xfer/tools/depot-fnmatch.sh \
    /sd/xfer/tools/depot-pstat.sh \
    "$ICONV/lib/libiconv.a" "$ICONV/include/iconv.h"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: no $f (staged files are /sd/xfer/..., the rest is the libiconv depot)"
    exit 1
  fi
done
if [ ! -x "$PKGC" ]; then
  echo "REFUSE: no $PKGC. configure of Universal Ctags stops without a pkg-config; install the pkgconf depot first."
  exit 1
fi
for f in run.pl manfix.pl; do
  "$PERL" -c "$R/uctags-$f" || { echo "REFUSE: perl -c of $R/uctags-$f failed"; exit 1; }
done

# The archive is the one whose checksum was compared (sha256 above).
eq "$(cksum < /sd/xfer/src/universal-ctags-${VER}.tar.gz | awk '{ print $1, $2 }')" "3339575126 3122094" \
  "cksum and size of universal-ctags-${VER}.tar.gz"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' \
  /sd/xfer/src/universal-ctags-${VER}.tar.gz 2> /dev/null) || sum=
eq "$sum" "2c63efe9e0e083dc50e6fdd8c5414781cc8873d8c8940cf553c01870ed962f8c" \
  "sha256 of universal-ctags-${VER}.tar.gz"

# What configure and make would take from the environment of whoever
# started this. None of these is a name this recipe sets.
unset CONFIG_SITE CFLAGS CPPFLAGS LDFLAGS LIBS CPP AR RANLIB CC_FOR_BUILD \
  CFLAGS_FOR_BUILD CPPFLAGS_FOR_BUILD LDFLAGS_FOR_BUILD PYTHON GIT RST2MAN \
  RST2HTML PEGOF MAKEFLAGS MFLAGS MAKELEVEL XDG_CONFIG_HOME POSIXLY_CORRECT \
  CTAGS ETAGS TMP TEMP || true

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT" "$C99" "$K"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# Everything the checks write is in a directory of its own, and every
# program that can crash is started from there.
mkdir -p "$T" "$K/lib" "$K/man"
# The compiler's temporary files stay under /build. configure would compile
# this name into ctags as the default; --enable-tmpdir below says /tmp.
TMPDIR=/build/tmp
export TMPDIR
# In two steps: a pipeline would hide a failure of gzip (README).
/usr/contrib/bin/gzip -dc /sd/xfer/src/universal-ctags-${VER}.tar.gz > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure Makefile.in COPYING README.md main/parsers_p.h \
    main/options.c misc/packcc/src/packcc.c peg/varlink.peg \
    gnulib/Makefile.in man/ctags.1.in; do
  [ -f "$SRC/$f" ] || { echo "the archive did not unpack to $SRC: no $f"; exit 1; }
done
cd "$T"
ulimit -c 0

# mancheck <page> <last section heading> <phrase>...: the page as HP's man
# would format it. No line on stderr, the last heading is there (nroff
# stops printing at what it cannot read), and each phrase is in the text.
mancheck() {
  page=$1
  last=$2
  shift 2
  cp /dev/null man.err
  tbl -TX "$page" 2>> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
  if [ -s man.err ]; then
    head -n 20 man.err
    echo "SMOKE FAIL: tbl, neqn or nroff complained about $page"
    exit 1
  fi
  grep "^ *$last *\$" man.txt > /dev/null || {
    echo "SMOKE FAIL: no heading '$last' in the formatted $page"
    exit 1
  }
  "$PERL" -e 'local $/; $_ = <STDIN>; $_ = join(" ", split); for my $w (@ARGV) { index($_, $w) >= 0 or die "SMOKE FAIL: the formatted manual page does not say [$w]\n" }' "$@" < man.txt
}
# manone <file> <name of the page>: one page of the depot. The three pages
# people read have a fixed last heading and phrases that are one unfilled
# line each (no line break can fall into one), with quotes, backslashes and
# a dollar sign among them. For the others the last heading is the last
# .SH line of the page itself.
manone() {
  case "$2" in
    ctags.1)
      mancheck "$1" "CREDITS" "| grep -E '^(#|C\\+\\+ .* local)'" \
        'main hello.c /^main(int argc, char **argv)$/;" f line:3 end:6' \
        "\$ ctags --fields='{line}{end}' -o - hello.c" ;;
    readtags.1)
      mancheck "$1" "CREDITS" '$ readtags -p -ne - myvar' \
        "\$ readtags -p -Q '(eq? \$language \"Python\")' - myfunc" ;;
    tags.5)
      mancheck "$1" "SEE ALSO" 'main main.c /^main(argc, argv)$/;"any additional text' \
        'DEBUG defines.c 89;"any additional text' ;;
    *)
      heading=$(awk '/^\.SH / { h = substr($0, 5) } END { print h }' "$1")
      if [ -z "$heading" ]; then
        echo "SMOKE FAIL: no .SH line in $1"
        exit 1
      fi
      mancheck "$1" "$heading" ;;
  esac
}
# same <got> <want> <what>: two files, byte for byte.
same() {
  if ! cmp -s "$1" "$2"; then
    echo "SMOKE FAIL: $3; want on the left, got on the right"
    diff "$2" "$1" || true
    exit 1
  fi
}
# gate <tool> <arguments>: a gate of tools/. Status 1 is something it
# reported, status 2 is nothing to look at; neither is a pass.
gate() {
  tool=$1
  shift
  rc=0
  sh "/sd/xfer/tools/$tool" "$@" || rc=$?
  if [ "$rc" != 0 ]; then
    echo "FAIL: tools/$tool $* ended with status $rc (1: it reported the lines above; 2: it had nothing to look at)"
    exit 1
  fi
}

# Four cheap steps nobody has seen on this host come before the compile.
#
# 1. The manual pages: all 42, converted and formatted. The archive has 43
# man/*.in pages; a release with another number gets read first. A page
# that manfix.pl or man-hpux.pl -s refuses stops the build with the line.
echo "== manual pages: $(date)"
eq "$(ls "$SRC"/man/*.[157].in | wc -l | tr -d ' ')" "43" "manual pages man/*.in in the archive"
eq "$(echo $PAGES | wc -w | tr -d ' ')" "42" "pages in the list of this recipe"
for p in $PAGES; do
  [ -f "$SRC/man/$p.in" ] || { echo "FAIL: no man/$p.in in the archive"; exit 1; }
  "$PERL" "$R/uctags-manfix.pl" "$VER" "$SRC/man/$p.in" > "$T/page.fixed" || {
    echo "FAIL: recipes/uctags/manfix.pl refused man/$p.in"
    exit 1
  }
  "$PERL" /sd/xfer/tools/man-hpux.pl -s < "$T/page.fixed" > "$K/man/$p" || {
    echo "FAIL: tools/man-hpux.pl refused man/$p.in"
    exit 1
  }
  manone "$K/man/$p" "$p"
done
echo "42 pages converted and formatted"

# 2. The printf shim, the forced header, strnlen() and the archive of
# libiconv. tools/hpuxc99.sh compiles the shim and runs its own test.
echo "== shim: $(date)"
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
grep -v '^#define iconv' "$C99/hpuxc99.h" > "$K/uctags-hpux.h" || {
  echo "FAIL: $C99/hpuxc99.h has no line but the iconv one"
  exit 1
}
cat >> "$K/uctags-hpux.h" << 'EOF'
/* HP-UX 11.11 has no strnlen(): recipes/uctags/strnlen.c, libuctagscompat.a. */
extern __SIZE_TYPE__ strnlen (const char *, __SIZE_TYPE__);
EOF
eq "$(grep -c '^#define ' "$K/uctags-hpux.h" || true)" "8" "defines in uctags-hpux.h"
eq "$(grep -c '^#define v*f*s*n*printf' "$K/uctags-hpux.h" || true)" "8" "printf defines in uctags-hpux.h"
eq "$(grep -c 'hpux_iconv' "$K/uctags-hpux.h" || true)" "0" "lines that name hpux_iconv in uctags-hpux.h"
eq "$(grep -c '#include' "$K/uctags-hpux.h" || true)" "0" "#include lines in uctags-hpux.h"
"$CC" -O2 -c -o "$K/strnlen.o" "$R/uctags-strnlen.c" || { echo "FAIL: recipes/uctags/strnlen.c does not compile"; exit 1; }
ar cr "$K/lib/libuctagscompat.a" "$K/strnlen.o" || { echo "FAIL: ar could not write libuctagscompat.a"; exit 1; }
# -L$K/lib is to find two archives and nothing ld likes better.
cp "$ICONV/lib/libiconv.a" "$K/lib/libiconv.a"
eq "$(ls "$K/lib" | tr '\n' ' ')" "libiconv.a libuctagscompat.a " "files in $K/lib"

# 3. recipes/uctags/probe.c: the calls the head of this file lists, with
# the flags of the build (-std=gnu99 and -Wall are the EXTRA_CFLAGS and
# WARNING_CFLAGS of configure.ac:585) and the offsets config.h will ask
# for. A line that is not the expected one stops the build here.
# What each line stands for, and the cure when it differs:
#   off_t, uint64_t   AC_SYS_LARGEFILE works, and GCC has a <stdint.h>
#                     (HP has none; main/htable.h includes it in libutil,
#                     which is compiled without gnulib's)
#   vsnprintf, formats  the shim is in the link and returns C99 lengths
#   strnlen           libuctagscompat.a
#   mkstemp ... truncate  a temporary file as main/routines.c makes one,
#                     read back, cut with both calls under a 64-bit off_t
#   scandir           the option directories ($HOME/.ctags.d); if it
#                     differs, ac_cv_func_scandir=no on the configure line
#                     makes ctags take its own, main/portable-scandir.c:136
#   isnan, isinf      dsl/es.c:2588. The probe is linked without -lm
#                     first: when that fails and -lm cures it, ctags needs
#                     libm for the two, and the recipe then wants to see
#                     -lm in the LIBS configure writes (it adds it when it
#                     finds isnan() there, configure.ac:988)
#   libiconv, iconv   GNU libiconv through <iconv.h>, ISO-8859-1 to UTF-8,
#                     and the reset call that the libc iconv faults on
#   posix_timer_macros  extra-cmds/acutest.h:294 would call
#                     clock_gettime(), which is in librt, and utiltest is
#                     linked without it; "no" because <time.h> here has no
#                     CLOCK_MONOTONIC (recipes/fping)
echo "== probe: $(date)"
needm=no
if ! "$CC" -O2 -std=gnu99 -Wall -D_FILE_OFFSET_BITS=64 \
    -include "$K/uctags-hpux.h" -I"$ICONV/include" -o "$T/probe" "$R/uctags-probe.c" \
    -L"$C99" -L"$K/lib" -liconv -lhpuxc99 -luctagscompat > probe.out 2>&1; then
  cat probe.out
  echo "the probe does not link without -lm; with it:"
  needm=yes
  # HP's ld leaves its output behind, without the execute bits, when a
  # symbol is missing.
  rm -f "${T:?}/probe"
  "$CC" -O2 -std=gnu99 -Wall -D_FILE_OFFSET_BITS=64 \
    -include "$K/uctags-hpux.h" -I"$ICONV/include" -o "$T/probe" "$R/uctags-probe.c" \
    -L"$C99" -L"$K/lib" -liconv -lhpuxc99 -luctagscompat -lm > probe.out 2>&1 || {
    cat probe.out
    echo "FAIL: recipes/uctags/probe.c does not compile and link: ctags would not either"
    exit 1
  }
fi
cat probe.out
echo "the probe needs -lm: $needm"
cp /dev/null "$T/uctags-probe-file-with-long-name"
rc=0
"$PERL" "$RUN" 60 "$T" "$T" "$T/probe" "$T" uctags-probe-file-with-long-name > probe.txt 2> probe.err || rc=$?
cat probe.txt probe.err
if [ "$rc" != 0 ]; then
  echo "FAIL: the probe ended with status $rc"
  exit 1
fi
grep -v '^note ' probe.txt > probe.got || true
cat > probe.want << 'EOF'
off_t=8 uint64_t=8
vsnprintf=6,6
formats=[42 -7]
strnlen=3,5
mkstemp=ok
fgetpos=ok
ftruncate=5
truncate=2
scandir=found
isnan=1,0 isinf=1,0
libiconv=yes
iconv=c3a978 left=0
iconv_reset=ok
posix_timer_macros=no
EOF
if ! cmp -s probe.got probe.want; then
  echo "FAIL: the probe; want on the left, got on the right (the cures are in the comment above this step)"
  diff probe.want probe.got || true
  exit 1
fi
eq "$(ls "$T" | grep -c '^tags\.' || true)" "0" "temporary files the probe left in $T"

# 4. packcc, compiled here and not by make (the head of this file). The
# flags are those of the rule in Makefile.in:7955 (CFLAGS, CPPFLAGS,
# -fsigned-char, LDFLAGS) with the two libraries behind the source file,
# where the rule has no place for one. (The rule's -DPCC_USE_SYSTEM_STRNLEN
# is read under MinGW only, packcc.c:47-49.) Then one grammar of the five,
# into the scratch directory: a header and a parser with the names the
# grammar asks for (peg/varlink.peg:57, %prefix "pvarlink").
echo "== packcc: $(date)"
"$CC" -O2 -fsigned-char -include "$K/uctags-hpux.h" -I"$ICONV/include" \
  -o "$SRC/packcc" "$SRC/misc/packcc/src/packcc.c" \
  -L"$C99" -L"$K/lib" -lhpuxc99 -luctagscompat > packcc.out 2>&1 || {
  cat packcc.out
  echo "FAIL: misc/packcc/src/packcc.c does not compile and link"
  exit 1
}
cat packcc.out
rc=0
"$PERL" "$RUN" 120 "$T" "$T" "$SRC/packcc" -o "$T/pegprobe" "$SRC/peg/varlink.peg" > peg.out 2> peg.err || rc=$?
cat peg.out peg.err
eq "$rc" "0" "exit status of packcc on peg/varlink.peg"
for f in pegprobe.c pegprobe.h; do
  [ -s "$T/$f" ] || { echo "FAIL: packcc wrote no $f"; exit 1; }
done
n=$(grep -c 'pvarlink_parse' "$T/pegprobe.h" || true)
[ "$n" -ge 1 ] || { echo "FAIL: pegprobe.h of packcc does not declare pvarlink_parse"; exit 1; }
n=$(grep -c 'pvarlink_parse' "$T/pegprobe.c" || true)
[ "$n" -ge 1 ] || { echo "FAIL: pegprobe.c of packcc does not define pvarlink_parse"; exit 1; }
echo "packcc: $(wc -l < "$T/pegprobe.c" | tr -d ' ') lines of C from peg/varlink.peg"

cd "$SRC"
# The parsers of this build, counted in the source: the names of the two
# lists that are compiled in. --list-languages of the smoke test has to
# print that many lines and one more, for the fallback parser "Unknown"
# (main/parse.c:138; CTagsParser and CTagsSelfTestParser beside it are
# invisible, main/parse.c:5591 and 5996).
npar=$("$GAWK" '/^#define PARSER_LIST/ { on = 1; next } on && NF == 0 { on = 0 } on && /Parser/ { n++ } END { print n + 0 }' main/parsers_p.h)
npeg=$("$GAWK" '/^#define PEG_PARSER_LIST/ { on = 1; next } on && /^#/ { on = 0 } on && /Parser/ { n++ } END { print n + 0 }' main/parsers_p.h)
echo "parsers in main/parsers_p.h: $npar in PARSER_LIST, $npeg in PEG_PARSER_LIST"
eq "$npar $npeg" "144 5" "parsers counted in main/parsers_p.h"

# - The switches for libraries, sort, threads and the temporary directory:
#   the head of this file.
# - --without-rst2man, --without-rst2html, --without-pegof: configure is
#   not to find one on some path. man_MANS is empty without rst2man.
# - gl_cv_func_fnmatch_posix=no: gnulib's fnmatch.
# - ac_cv_prog_perl_found=no: the shipped optlib/*.c and dsl/*.c stay.
# - CPPFLAGS, LDFLAGS and LIBS: the printf shim and strnlen(), and the
#   header and archive of GNU libiconv. configure copies CFLAGS, CPPFLAGS
#   and LDFLAGS to the _FOR_BUILD names of the packcc rule.
# - gawk for config.status (README). pkg-config has to exist and is asked
#   for nothing: every library it could find is switched off.
echo "== configure: $(date)"
CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $K/uctags-hpux.h -I$ICONV/include" \
  LDFLAGS="-L$C99 -L$K/lib" LIBS="-lhpuxc99 -luctagscompat" AWK="$GAWK" \
  PKG_CONFIG="$PKGC" \
  ./configure --prefix=/opt/uctags --disable-xml --disable-json \
  --disable-yaml --disable-seccomp --disable-pcre2 --disable-external-sort \
  --enable-tmpdir=/tmp --with-included-regex --disable-threads \
  --without-rst2man --without-rst2html --without-pegof \
  --disable-dependency-tracking \
  gl_cv_func_fnmatch_posix=no ac_cv_prog_perl_found=no > configure.out 2>&1 || {
  tail -n 60 configure.out
  echo "FAIL: configure"
  exit 1
}
cat configure.out
# A switch this configure does not know is only a warning to it.
if grep 'unrecognized options' configure.out; then
  echo "FAIL: configure does not know an option of this recipe"
  exit 1
fi

# What configure settled, against the list this recipe expects. First the
# lines, for the log.
grep -E '^# *define (_FILE_OFFSET_BITS|TMPDIR|EXTERNAL_SORT|HAVE_ICONV|ICONV_USE_LIB_PREFIX|_REGEX_INCLUDE_LIMITS_H|USE_GNULIB_FNMATCH|HAVE_LIBXML|HAVE_JANSSON|HAVE_LIBYAML|HAVE_SECCOMP|HAVE_PCRE2|CUSTOM_CONFIGURATION_FILE|MACROS_USE_PATTERNS|CASE_INSENSITIVE_FILENAMES|HAVE_DECL_STRNLEN|HAVE_SCANDIR|HAVE_DIRENT_H|HAVE_MKSTEMP|HAVE_TRUNCATE|HAVE_FTRUNCATE|HAVE_ASPRINTF|HAVE_MBLEN|HAVE_LIBM|NEED_PROTO_[A-Z]*|regcomp|regexec|USE_POSIX_THREADS|USE_ISOC_THREADS)( |$)' config.h || true
grep -E '^(CC|CFLAGS|CPPFLAGS|LDFLAGS|LIBS|ICONV_LIBS|LIBPTHREAD|GNULIB_LIBS|EXTRA_CFLAGS|EXTRA_CPPFLAGS|WARNING_CFLAGS|CC_FOR_BUILD|CFLAGS_FOR_BUILD|CPPFLAGS_FOR_BUILD|LDFLAGS_FOR_BUILD|PACKCC_CPPFLAGS_FOR_BUILD|PERL|RST2MAN|PEGOF) = ' Makefile || true
# cfg <count> <name and value, an ERE> <what>
cfg() {
  eq "$(grep -c -E "^# *define $2( |\$)" config.h || true)" "$1" "$3 in config.h"
}
cfg 1 '_FILE_OFFSET_BITS 64' "_FILE_OFFSET_BITS 64"
cfg 1 'TMPDIR "/tmp"' "the default temporary directory /tmp"
cfg 0 'EXTERNAL_SORT' "EXTERNAL_SORT (the sort program)"
cfg 1 'HAVE_ICONV 1' "HAVE_ICONV"
cfg 0 'ICONV_USE_LIB_PREFIX' "ICONV_USE_LIB_PREFIX (configure's first iconv test is the one to pass)"
cfg 1 '_REGEX_INCLUDE_LIMITS_H 1' "_REGEX_INCLUDE_LIMITS_H (gnulib's regex)"
cfg 1 'regcomp rpl_regcomp' "regcomp as rpl_regcomp"
cfg 1 'USE_GNULIB_FNMATCH 1' "USE_GNULIB_FNMATCH"
cfg 0 '(HAVE_LIBXML|HAVE_JANSSON|HAVE_LIBYAML|HAVE_SECCOMP|HAVE_PCRE2)' "an optional library"
cfg 0 'CUSTOM_CONFIGURATION_FILE' "CUSTOM_CONFIGURATION_FILE (an option file with a compiled-in name)"
cfg 0 'CASE_INSENSITIVE_FILENAMES' "CASE_INSENSITIVE_FILENAMES"
cfg 0 'NEED_PROTO_[A-Z]*' "a NEED_PROTO_ macro (stat, lstat, truncate or ftruncate not found in the headers)"
cfg 1 'HAVE_DECL_STRNLEN 1' "HAVE_DECL_STRNLEN (the declaration of the forced header)"
cfg 1 'HAVE_SCANDIR 1' "HAVE_SCANDIR"
cfg 1 'HAVE_DIRENT_H 1' "HAVE_DIRENT_H (the feature option-directory)"
cfg 1 'HAVE_MKSTEMP 1' "HAVE_MKSTEMP"
cfg 1 'HAVE_TRUNCATE 1' "HAVE_TRUNCATE"
eq "$(grep -c '^ICONV_LIBS = *-liconv *$' Makefile || true)" "1" "ICONV_LIBS = -liconv in Makefile"
eq "$(grep '^LIBPTHREAD = ' Makefile | tr -d ' ')" "LIBPTHREAD=" "LIBPTHREAD in Makefile (no thread library)"
# -lm is there when configure found isnan() in libm (configure.ac:988).
libs=$(grep '^LIBS = ' Makefile | tr -s ' ')
case "$libs" in
  "LIBS = -lhpuxc99 -luctagscompat"|"LIBS = -lhpuxc99 -luctagscompat "|"LIBS = -lm -lhpuxc99 -luctagscompat"|"LIBS = -lm -lhpuxc99 -luctagscompat ") ;;
  *) echo "FAIL: LIBS of Makefile is not what this recipe gave, with or without -lm: $libs"; exit 1 ;;
esac
# The probe could not be linked without libm: ctags cannot either.
if [ "$needm" = yes ]; then
  case "$libs" in
    "LIBS = -lm "*) ;;
    *) echo "FAIL: the probe needs -lm for isnan() and isinf(), and configure did not add it to LIBS: $libs"; exit 1 ;;
  esac
fi
# The rules that would run misc/optlib2c and misc/txt2cstr are commented out.
eq "$(grep -c '^\.ctags\.c:' Makefile || true)" "0" "the rule .ctags.c of Makefile (perl would rewrite optlib/*.c)"
eq "$(grep -c '^\.ps\.c:' Makefile || true)" "0" "the rule .ps.c of Makefile (perl would rewrite dsl/*.c)"
# The rules for a tree that is no git repository: an empty main/repoinfo.h.
eq "$(grep -c '^\$(REPOINFO_HEADS):$' Makefile || true)" "1" "the rule for main/repoinfo.h outside a git repository"
# packcc is newer than its source, so make leaves it alone.
[ -x packcc ] || { echo "FAIL: configure removed packcc"; exit 1; }

# Two runs, which are "make all" without the man directory (the head of
# this file). V=1: the rules are silent otherwise.
echo "== make gnulib: $(date)"
"$MAKE" -j1 V=1 -C gnulib > make-gnulib.out 2>&1 || { tail -n 40 make-gnulib.out; echo "FAIL: make in gnulib"; exit 1; }
echo "== make: $(date)"
"$MAKE" -j1 V=1 main/repoinfo.h all-am > make.out 2>&1 || { tail -n 40 make.out; echo "FAIL: make all-am"; exit 1; }
echo "== make done: $(date)"
# A function nobody declared is a function the libc may not have, or one
# whose 64-bit or floating-point value is passed as an int. The gate lists
# the names and stops for the second kind.
gate make-implicit.sh make-gnulib.out make.out
# The warnings, by kind, and then every line that is not the one this
# build makes itself (the head of this file, printf).
grep 'warning:' make-gnulib.out make.out > "$T/warnings.txt" || true
echo "warnings of the two make runs: $(wc -l < "$T/warnings.txt" | tr -d ' '), by kind:"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' "$T/warnings.txt" | sort | uniq -c
grep -v 'is an unrecognized format function type' "$T/warnings.txt" > "$T/warnings-other.txt" || true
echo "of them not \"unrecognized format function type\": $(wc -l < "$T/warnings-other.txt" | tr -d ' ')"
cat "$T/warnings-other.txt"
# make ran packcc and did not build it.
eq "$(grep -c 'packcc\.c' make.out || true)" "0" "lines of make.out that name packcc.c (the recipe built packcc)"
for f in varlink kotlin thrift elm toml; do
  for e in c h; do
    [ -s "peg/$f.$e" ] || { echo "FAIL: make left no peg/$f.$e"; exit 1; }
  done
done
echo "compiles in make.out with the forced header: $(grep -c -e "-include $K/uctags-hpux.h" make.out || true)"
for x in ctags readtags optscript utiltest mini-geany; do
  [ -x "$x" ] || { echo "FAIL: make left no $x"; tail -n 40 make.out; exit 1; }
done
# Every printf call goes to hpuxc99.c: no object of the tree calls the libc
# family by its own name.
gate depot-printf.sh -t "$SRC"

# "make install" is not run: the depot gets the three programs, the
# converted manual pages and three files of text.
echo "== stage: $(date)"
mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/man/man5" "$P/share/man/man7" "$P/share/doc/uctags"
for x in ctags readtags optscript; do
  cp "$x" "$P/bin/$x"
  chmod 755 "$P/bin/$x"
done
for p in $PAGES; do
  cp "$K/man/$p" "$P/share/man/man${p##*.}/$p"
  chmod 644 "$P/share/man/man${p##*.}/$p"
done
cp COPYING README.md "$P/share/doc/uctags/"
cat > "$P/share/doc/uctags/README.hpux" << EOF
Universal Ctags ${VER} for HP-UX 11.11 (PA-RISC, 32-bit)

Names. HP-UX has a ctags of its own, /usr/bin/ctags with ctags(1), and
both stay as they are. This depot installs under /opt/uctags and makes
four links:

    /usr/local/bin/uctags           /opt/uctags/bin/ctags
    /usr/local/bin/readtags         /opt/uctags/bin/readtags
    /usr/local/man/man1/uctags.1    /opt/uctags/share/man/man1/ctags.1
    /usr/local/man/man1/readtags.1  /opt/uctags/share/man/man1/readtags.1

The manual pages say "ctags"; type "uctags". /opt/uctags/bin/optscript,
the interpreter for the optscript language of option files, has no link.
The other 40 pages (tags(5), ctags-optlib(7), ctags-lang-python(7), ...)
are read with

    MANPATH=/opt/uctags/share/man man 7 ctags-optlib

Vim. In the top directory of a source tree,

    uctags -R

writes the file ./tags. Vim reads that file as it is: its 'tags' option
begins with "./tags,tags" unless a vimrc changed it, so ":tag name",
CTRL-] on a name and "vim -t name" work in that directory with no
setting at all. The depot changes nothing in Vim's configuration. For a
tags file that is somewhere else, ":set tags=/path/to/tags".

What this build has ("uctags --list-features"):

  - 150 languages ("uctags --list-languages").
  - Sorting inside the program. It starts no sort(1) and no other
    program.
  - The regular expressions of gnulib for --regex-<LANG> and --langdef,
    and gnulib's fnmatch for --exclude.
  - --input-encoding and --output-encoding, with GNU libiconv linked in.
  - Option files: every *.ctags file in \$XDG_CONFIG_HOME/ctags (or
    \$HOME/.config/ctags), \$HOME/.ctags.d, ./.ctags.d and ./ctags.d is
    read at start. "--options=NONE" as the first option skips them. There
    is no system-wide option file.
  - Temporary files (for "-f -", -x and -e) in \$TMPDIR, or in /tmp.

What it has not:

  - The XML parsers (they need libxml2): DBusIntrospect, Glade, Maven2,
    PlistXML, RelaxNG, SVG, XML, XRC, XSLT.
  - The YAML parsers (libyaml): Yaml, AnsiblePlaybook, I18nRubyGem,
    OpenAPI, YamlFrontMatter.
  - JSON output (jansson): --output-format=json and the interactive
    mode. ctags-json-output(5) describes a format this build cannot
    write.
  - PCRE2: the {pcre2} flag of --regex-<LANG>, and the RDoc parser.
  - The page ctags-lang-i18nrubygem(7), whose parser is not here.

The programs are the release archive universal-ctags-${VER}.tar.gz,
compiled without a patch (recipes/uctags of the hpux-depots repository).
The build adds strnlen(), which the 11.11 libc has not, and a printf
that knows the C99 formats. The manual pages are the release's, with the
macros of their generator written as requests HP's nroff knows.

License: GPL version 2 or later, in COPYING beside this file. README.md
is upstream's.
EOF
chmod 644 "$P/share/doc/uctags/COPYING" "$P/share/doc/uctags/README.md" \
  "$P/share/doc/uctags/README.hpux"
# No setuid and no setgid bit anywhere in the depot.
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "files with a setuid or setgid bit"
# 3 programs, 2 + 2 + 38 pages, 3 files of text.
eq "$(find "$STAGE" -type f -print | wc -l | tr -d ' ')" "48" "files in the stage"
eq "$(ls "$P/share/man/man7" | wc -l | tr -d ' ')" "38" "pages in man7"
# The programs load libc and libdld, libm when configure took it, and
# nothing else: not libiconv, not a library of the compiler.
for x in ctags readtags optscript; do
  /usr/ccs/bin/odump -sllibloadlist "$P/bin/$x" | grep -E '^ +[1-9][0-9]* ' || true
  # An odump that printed no list would pass the count below.
  eq "$(/usr/ccs/bin/odump -sllibloadlist "$P/bin/$x" | grep -c '/usr/lib/libc\.2$' || true)" "1" "libc.2 in the load list of $x"
  eq "$(/usr/ccs/bin/odump -sllibloadlist "$P/bin/$x" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld|libm)\.2$')" "0" \
    "other libraries than libc.2, libdld.2 and libm.2 in the load list of $x"
done
# Which regex, fnmatch and iconv are in ctags: gnulib's and GNU
# libiconv's by their names in the program, and none of the libc ones
# among its imports. And no program of the depot can start another one.
/usr/ccs/bin/nm "$X" > "$T/nm.txt" 2> /dev/null || true
for s in rpl_regcomp rpl_regexec rpl_fnmatch libiconv_open hpux_vsnprintf; do
  n=$(grep -c "$s" "$T/nm.txt" || true)
  echo "symbols of ctags that name $s: $n"
  [ "$n" -ge 1 ] || { echo "FAIL: ctags has no symbol $s"; exit 1; }
done
for x in ctags readtags optscript; do
  /usr/ccs/bin/nm -u "$P/bin/$x" > "$T/nmu.txt" 2> /dev/null || true
  n=$(wc -l < "$T/nmu.txt" | tr -d ' ')
  echo "imports of $x: $n"
  [ "$n" -ge 5 ] || { echo "FAIL: nm -u lists no imports of $x"; cat "$T/nmu.txt"; exit 1; }
  for s in regcomp regexec fnmatch iconv iconv_open system popen fork vfork \
      execl execle execlp execv execve execvp; do
    eq "$(awk -v s="$s" '$1 == s' "$T/nmu.txt" | wc -l | tr -d ' ')" "0" "imports of $s in $x"
  done
done

# Smoke test. Every program is started by recipes/uctags/run.pl: from $T,
# with HOME and TMPDIR there, LC_ALL=C, TZ=UTC0 and nothing else of this
# shell's environment, standard input from /dev/null, and an alarm that
# ends a run which does not end by itself. Every ctags has "--quiet
# --options=NONE" first: no option file is read and the notice about that
# is not printed. The one run without it (part 7) has a HOME the test
# wrote. The tests start no program in the background and open no socket.
echo "== smoke test: $(date)"
cd "$T"
# run <status> <what> <program> <arguments>: out.txt and err.txt, and the
# exit status has to be the given one.
run() {
  want=$1
  what=$2
  shift 2
  rc=0
  "$PERL" "$RUN" 60 "$T" "$T" "$@" > out.txt 2> err.txt || rc=$?
  if [ "$rc" != "$want" ]; then
    cat out.txt
    cat err.txt
    echo "SMOKE FAIL: $what: exit $rc, want $want"
    exit 1
  fi
}
# uct <status> <what> <arguments of ctags>
uct() {
  want=$1
  what=$2
  shift 2
  run "$want" "$what" "$X" --quiet --options=NONE "$@"
}
# empty <file> <what>
empty() {
  if [ -s "$1" ]; then
    cat "$1"
    echo "SMOKE FAIL: $2 is not empty"
    exit 1
  fi
}
# tagf <what> <tags file> <arguments of ctags>: a tags file with the sort
# order, the form of the addresses and the fields fixed on the command
# line (--excmd=pattern: the default is "mixed", line numbers for macros,
# main/options.c:142), nothing on stderr, and <tags file>.body, the file
# without its header lines.
tagf() {
  twhat=$1
  tout=$2
  shift 2
  uct 0 "$twhat" --sort=yes --excmd=pattern --fields=Kn -f "$tout" "$@"
  empty err.txt "stderr of $twhat"
  grep -v '^!_TAG_' "$tout" > "$tout.body" || true
}
# column2 <tags body>: the file names of a tags file, each once.
column2() {
  awk 'BEGIN { FS = "\t" } { print $2 }' "$1" | sort -u
}

# 0. The helper itself: the environment it gives a program is these five
# names, and the status and both streams of the program come through.
run 0 "env under run.pl" /usr/bin/env
sort out.txt > env.txt
cat > env.want << EOF
HOME=$T
LC_ALL=C
PATH=$PATH
TMPDIR=$T
TZ=UTC0
EOF
same env.txt env.want "the environment run.pl gives a program"
empty err.txt "stderr of env under run.pl"
run 3 "sh -c 'exit 3' under run.pl" /usr/bin/sh -c 'echo to-stdout; echo to-stderr >&2; exit 3'
eq "$(cat out.txt)" "to-stdout" "stdout through run.pl"
eq "$(cat err.txt)" "to-stderr" "stderr through run.pl"

# 1. The program says what it is, and its feature list is the configured
# one, no more and no less (main/options.c:555, the table Features; the
# first line is main/options.c:1611 with the names of main/ctags.h:44-51).
uct 0 "ctags --version" --version
cat out.txt
empty err.txt "stderr of ctags --version"
eq "$(sed -n 1p out.txt)" "Universal Ctags ${VER}, Copyright (C) 2015-2025 Universal Ctags Team" \
  "the first line of ctags --version"
eq "$(grep '^  Optional compiled features: ' out.txt)" \
  "  Optional compiled features: +wildcards, +regex, +gnulib_fnmatch, +gnulib_regex, +internal-sort, +iconv, +option-directory, +packcc, +optscript" \
  "the features in ctags --version"
uct 0 "ctags --list-features" --list-features
cat out.txt
empty err.txt "stderr of ctags --list-features"
grep -v '^#' out.txt | awk '{ print $1 }' > features.txt
cat > features.want << 'EOF'
gnulib_fnmatch
gnulib_regex
iconv
internal-sort
option-directory
optscript
packcc
regex
wildcards
EOF
same features.txt features.want "the names in ctags --list-features"

# 2. Every manual page as it is in the depot.
for p in $PAGES; do
  manone "$P/share/man/man${p##*.}/$p" "$p"
done
echo "42 staged pages formatted"

# 3. The languages: eight by name, and as many lines as the source has
# parsers for this build.
uct 0 "ctags --list-languages" --list-languages
empty err.txt "stderr of ctags --list-languages"
cp out.txt languages.txt
for l in C C++ Sh Perl Python Make Tcl Vim; do
  eq "$(awk -v l="$l" '$0 == l' languages.txt | wc -l | tr -d ' ')" "1" "lines \"$l\" in ctags --list-languages"
done
nl=$(wc -l < languages.txt | tr -d ' ')
echo "languages listed: $nl; in the source: $npar in PARSER_LIST + $npeg in PEG_PARSER_LIST + the fallback parser = $((npar + npeg + 1))"
eq "$nl" "$((npar + npeg + 1))" "lines of ctags --list-languages against the parser lists of the source"

# 4. Five small files and the tags of everything in them, byte for byte.
# The kinds are the long names of the parsers' tables (parsers/cxx/cxx_tag.c,
# sh.c:85, perl.c:52, python.c, make.c); the pattern of a macro ends after
# the name and one more character and has no "$" (parsers/cpreprocessor.c:
# 1014, truncateLineAfterTag; main/entry.c:919); the lines are in strcmp()
# order (main/sort.c:204).
cat > smoke_sample_source.c << 'EOF'
#define SMOKE_LIMIT 10
typedef int smoke_count;
enum smoke_color { SMOKE_RED, SMOKE_BLUE };
struct smoke_point {
  int px;
  int py;
};
int smoke_add(int a, int b)
{
  return a + b + SMOKE_LIMIT;
}
EOF
cat > first.sh << 'EOF'
first_func() {
  echo one
}
function second_func {
  echo two
}
EOF
cat > sample.pl << 'EOF'
package Smoke::Sample;
sub first_sub {
    return 1;
}
sub second_sub {
    return 2;
}
1;
EOF
cat > sample.py << 'EOF'
class SmokeBox:
    def first_method(self):
        return 1

    def second_method(self):
        return 2
EOF
cat > Makefile << 'EOF'
SMOKE_VAR = one
all: first_target
first_target:
EOF
# The tabs of the tags file are written as "|" here.
cat > want.raw << 'EOF'
SMOKE_BLUE|smoke_sample_source.c|/^enum smoke_color { SMOKE_RED, SMOKE_BLUE };$/;"|enumerator|line:3
SMOKE_LIMIT|smoke_sample_source.c|/^#define SMOKE_LIMIT /;"|macro|line:1
SMOKE_RED|smoke_sample_source.c|/^enum smoke_color { SMOKE_RED, SMOKE_BLUE };$/;"|enumerator|line:3
SMOKE_VAR|Makefile|/^SMOKE_VAR = one$/;"|macro|line:1
Smoke::Sample|sample.pl|/^package Smoke::Sample;$/;"|package|line:1
SmokeBox|sample.py|/^class SmokeBox:$/;"|class|line:1
all|Makefile|/^all: first_target$/;"|target|line:2
first_func|first.sh|/^first_func() {$/;"|function|line:1
first_method|sample.py|/^    def first_method(self):$/;"|member|line:2
first_sub|sample.pl|/^sub first_sub {$/;"|subroutine|line:2
first_target|Makefile|/^first_target:$/;"|target|line:3
px|smoke_sample_source.c|/^  int px;$/;"|member|line:5
py|smoke_sample_source.c|/^  int py;$/;"|member|line:6
second_func|first.sh|/^function second_func {$/;"|function|line:4
second_method|sample.py|/^    def second_method(self):$/;"|member|line:5
second_sub|sample.pl|/^sub second_sub {$/;"|subroutine|line:5
smoke_add|smoke_sample_source.c|/^int smoke_add(int a, int b)$/;"|function|line:8
smoke_color|smoke_sample_source.c|/^enum smoke_color { SMOKE_RED, SMOKE_BLUE };$/;"|enum|line:3
smoke_count|smoke_sample_source.c|/^typedef int smoke_count;$/;"|typedef|line:2
smoke_point|smoke_sample_source.c|/^struct smoke_point {$/;"|struct|line:4
EOF
tr '|' '\011' < want.raw > tags.want
tagf "ctags on the five sample files" tags.out smoke_sample_source.c first.sh sample.pl sample.py Makefile
same tags.out.body tags.want "the tags of the five sample files"
# The header lines name the program and the release (main/ptag.c:62-80),
# say that the file is sorted, and where it was made (the name of the
# scratch directory, wherever /build really is).
eq "$(awk 'BEGIN { FS = "\t" } $1 == "!_TAG_PROGRAM_NAME" && $2 == "Universal Ctags" { n++ } END { print n + 0 }' tags.out)" "1" \
  "the header line !_TAG_PROGRAM_NAME of the tags file"
eq "$(awk -v v="$VER" 'BEGIN { FS = "\t" } $1 == "!_TAG_PROGRAM_VERSION" && $2 == v { n++ } END { print n + 0 }' tags.out)" "1" \
  "the header line !_TAG_PROGRAM_VERSION of the tags file"
eq "$(awk 'BEGIN { FS = "\t" } $1 == "!_TAG_FILE_SORTED" && $2 == "1" { n++ } END { print n + 0 }' tags.out)" "1" \
  "the header line !_TAG_FILE_SORTED of the tags file"
eq "$(awk -v d="${T##*/}" 'BEGIN { FS = "\t" } $1 == "!_TAG_PROC_CWD" && index($2, d) > 0 { n++ } END { print n + 0 }' tags.out)" "1" \
  "the header line !_TAG_PROC_CWD of the tags file"

# 5. -x, in the columns "ctags --help" gives for it (main/options.c:283
# and main/writer-xref.c:99, "%-16N %-10K %4n %-16F %C": name, kind, line,
# file, source line), and -e, a TAGS file whose section header has the file
# name and the size of the section in bytes (main/writer-etags.c:75).
uct 0 "ctags -x" --sort=yes -x smoke_sample_source.c
cat out.txt
empty err.txt "stderr of ctags -x"
eq "$(awk '$4 == "smoke_sample_source.c" { n++ } END { print n + 0 }' out.txt)" "9" "lines of ctags -x for the C file"
eq "$(awk '$1 == "px" && $2 == "member" && $3 == "5" && $4 == "smoke_sample_source.c" && $5 == "int" && $6 == "px;" && NF == 6 { n++ } END { print n + 0 }' out.txt)" "1" \
  "the line of px in ctags -x"
xwant=$(printf '%-16s %-10s %4s %-16s %s' smoke_add function 8 smoke_sample_source.c 'int smoke_add(int a, int b)')
eq "$(grep '^smoke_add ' out.txt)" "$xwant" "the line of smoke_add in ctags -x"
uct 0 "ctags -e" -e -f TAGS.out smoke_sample_source.c
empty err.txt "stderr of ctags -e"
run 0 "the check of the TAGS file" "$PERL" -e '
  my ($tags, $src) = @ARGV;
  local $/;
  open my $f, "<", $tags or die "$tags: $!\n";
  binmode $f;
  my $t = <$f>;
  close $f;
  open my $s, "<", $src or die "$src: $!\n";
  binmode $s;
  my $c = <$s>;
  close $s;
  $t =~ /\A\f\n([^,\n]+),([0-9]+)\n(.*)\z/s or die "no section header at the start of $tags\n";
  my ($name, $size, $body) = ($1, $2, $3);
  $name eq $src or die "the section is for [$name], not for [$src]\n";
  $size == length($body) or die "the header says $size bytes, the section has " . length($body) . "\n";
  my $off = index($c, "int smoke_add(");
  my $want = "int smoke_add(int a, int b)\x7fsmoke_add\x018,$off\n";
  index($body, $want) >= 0 or die "no entry for smoke_add at line 8 and offset $off\n";
  my $n = () = $body =~ /\x7f/g;
  $n == 9 or die "$n entries in the section, not 9\n";
  print "TAGS: section $name, $size bytes, $n entries, smoke_add at line 8 and offset $off\n";
' TAGS.out smoke_sample_source.c
cat out.txt
empty err.txt "stderr of the check of the TAGS file"

# 6. A tree. -R finds every file, --exclude drops one by name and two by a
# pattern with "?" (gnulib's fnmatch), --languages=C leaves the C files,
# "-f -" writes the same tags to standard output, -L reads a list.
mkdir smoke-tree-directory smoke-tree-directory/sub
for f in smoke_sample_source.c first.sh sample.pl sample.py Makefile; do
  cp "$f" "smoke-tree-directory/$f"
done
cat > smoke-tree-directory/sub/deeper_file.c << 'EOF'
int deeper_func(void) { return 5; }
EOF
tagf "ctags -R" rec.tags -R smoke-tree-directory
eq "$(wc -l < rec.tags.body | tr -d ' ')" "21" "tags of ctags -R"
column2 rec.tags.body > files.got
cat > files.want << 'EOF'
smoke-tree-directory/Makefile
smoke-tree-directory/first.sh
smoke-tree-directory/sample.pl
smoke-tree-directory/sample.py
smoke-tree-directory/smoke_sample_source.c
smoke-tree-directory/sub/deeper_file.c
EOF
same files.got files.want "the files ctags -R found"
tagf "ctags -R --exclude=sample.py" ex.tags -R --exclude=sample.py smoke-tree-directory
eq "$(wc -l < ex.tags.body | tr -d ' ')" "18" "tags of ctags -R --exclude=sample.py"
eq "$(column2 ex.tags.body | grep -c 'sample\.py' || true)" "0" "sample.py in the tags of ctags -R --exclude=sample.py"
tagf "ctags -R --exclude='*.p?'" ex.tags -R '--exclude=*.p?' smoke-tree-directory
eq "$(wc -l < ex.tags.body | tr -d ' ')" "15" "tags of ctags -R --exclude='*.p?'"
eq "$(column2 ex.tags.body | tr '\n' ' ')" \
  "smoke-tree-directory/Makefile smoke-tree-directory/first.sh smoke-tree-directory/smoke_sample_source.c smoke-tree-directory/sub/deeper_file.c " \
  "the files of ctags -R --exclude='*.p?'"
# A language list turns every parser off first (main/options.c:1946,
# enableLanguages(false)), and enableLanguage() in main/parse.c warns about
# the TOML and the Cargo parser whenever it is called for them, on or off.
# So these two lines are the stderr of every run with --languages=<list>,
# on any system; the first run of this recipe (queue job 276) wanted an
# empty stderr here and stopped. They are compared whole.
uct 0 "ctags -R --languages=C" --sort=yes --excmd=pattern --fields=Kn -f ex.tags -R --languages=C smoke-tree-directory
cat > languages.err.want << 'EOF'
ctags: Warning: Enabling Cargo subparser may enable TOML parser.
ctags: Warning: The current implementation of the TOML parser is broken.
EOF
same err.txt languages.err.want "stderr of ctags -R --languages=C"
grep -v '^!_TAG_' ex.tags > ex.tags.body || true
eq "$(wc -l < ex.tags.body | tr -d ' ')" "10" "tags of ctags -R --languages=C"
eq "$(column2 ex.tags.body | tr '\n' ' ')" \
  "smoke-tree-directory/smoke_sample_source.c smoke-tree-directory/sub/deeper_file.c " \
  "the files of ctags -R --languages=C"
uct 0 "ctags -R -f -" --sort=yes --excmd=pattern --fields=Kn -R -f - smoke-tree-directory
empty err.txt "stderr of ctags -R -f -"
grep -v '^!_TAG_' out.txt > stdout.body || true
same stdout.body rec.tags.body "the tags of ctags -R -f - on standard output against those in a file"
cat > list.txt << 'EOF'
first.sh
sample.pl
EOF
tagf "ctags -L" ex.tags -L list.txt
eq "$(wc -l < ex.tags.body | tr -d ' ')" "5" "tags of ctags -L"
eq "$(column2 ex.tags.body | tr '\n' ' ')" "first.sh sample.pl " "the files of ctags -L"

# 7. A language of the user's own: --langdef, --langmap and one --regex
# with a character class and a group that the name is taken from (gnulib's
# regex). Two of the five lines match. Then the same three options from an
# option file with a long name in $HOME/.ctags.d, read at start because
# this one run has no --options=NONE: the directory scan of
# main/portable-scandir.c:238.
cat > notes-for-regex.uctq << 'EOF'
item alpha_one=1
item beta_two=2
other gamma=3
item Delta=4
item epsilon=x
EOF
cat > want.raw << 'EOF'
alpha_one|notes-for-regex.uctq|/^item alpha_one=1$/;"|item|line:1
beta_two|notes-for-regex.uctq|/^item beta_two=2$/;"|item|line:2
EOF
tr '|' '\011' < want.raw > smk.want
tagf "ctags --langdef --langmap --regex" smk.tags --langdef=Smoke --langmap=Smoke:.uctq \
  '--regex-Smoke=/^item[ ]+([a-z_]+)=[[:digit:]]+$/\1/i,item/' notes-for-regex.uctq
same smk.tags.body smk.want "the tags of the language defined on the command line"
mkdir optionhome optionhome/.ctags.d
cat > optionhome/.ctags.d/smoke-language-definition.ctags << 'EOF'
--langdef=Smoke
--langmap=Smoke:.uctq
--regex-Smoke=/^item[ ]+([a-z_]+)=[[:digit:]]+$/\1/i,item/
EOF
rc=0
"$PERL" "$RUN" 60 "$T" "$T/optionhome" "TMPDIR=$T" "$X" --quiet --sort=yes --excmd=pattern --fields=Kn \
  -f smk2.tags notes-for-regex.uctq > out.txt 2> err.txt || rc=$?
cat out.txt err.txt
eq "$rc" "0" "exit status of ctags with an option file in \$HOME/.ctags.d"
empty err.txt "stderr of ctags with an option file in \$HOME/.ctags.d"
grep -v '^!_TAG_' smk2.tags > smk2.tags.body || true
same smk2.tags.body smk.want "the tags of the language defined in \$HOME/.ctags.d"
# Without that file the same command finds nothing in the notes.
tagf "ctags on the notes without the language" ex.tags notes-for-regex.uctq
eq "$(wc -l < ex.tags.body | tr -d ' ')" "0" "tags of the notes when no language is defined"

# 8. readtags on the tags file of part 4 (extra-cmds/readtags-cmd.c,
# extra-cmds/printtags.c: name, file and address of each tag). -l
# lists all, a name finds one, -p takes a prefix, -e adds the fields and
# -n the line number (printtags.c prints "line:" only with it). The
# manual page gives no exit status; the source does: 0 for a name that is
# not in the file, with nothing printed (readtags-cmd.c:447), and 1 with
# "cannot open tag file" for a file that is not there (readtags-cmd.c:634).
awk 'BEGIN { FS = "\t" } { print $1 "\t" $2 "\t" substr($3, 1, length($3) - 2) }' tags.want > readtags.want
run 0 "readtags -l" "$P/bin/readtags" -t tags.out -l
empty err.txt "stderr of readtags -l"
same out.txt readtags.want "the list of readtags -l"
run 0 "readtags smoke_add" "$P/bin/readtags" -t tags.out smoke_add
empty err.txt "stderr of readtags smoke_add"
awk 'BEGIN { FS = "\t" } $1 == "smoke_add"' readtags.want > one.want
same out.txt one.want "the line readtags finds for smoke_add"
run 0 "readtags -p smoke_" "$P/bin/readtags" -t tags.out -p smoke_
empty err.txt "stderr of readtags -p smoke_"
eq "$(awk 'BEGIN { FS = "\t" } { print $1 }' out.txt | tr '\n' ' ')" "smoke_add smoke_color smoke_count smoke_point " \
  "the names readtags -p smoke_ finds"
run 0 "readtags -e -n smoke_add" "$P/bin/readtags" -t tags.out -e -n smoke_add
empty err.txt "stderr of readtags -e -n smoke_add"
eq "$(awk 'BEGIN { FS = "\t" } $1 == "smoke_add" && $2 == "smoke_sample_source.c" && /kind:function/ && /line:8/ { n++ } END { print n + 0 }' out.txt)" "1" \
  "the line of readtags -e -n for smoke_add, with kind and line"
run 0 "readtags with a name that is not in the file" "$P/bin/readtags" -t tags.out no_such_tag_name
empty out.txt "stdout of readtags for a name that is not in the file"
empty err.txt "stderr of readtags for a name that is not in the file"
run 1 "readtags with a tags file that is not there" "$P/bin/readtags" -t no-such-tags-file -l
empty out.txt "stdout of readtags without a tags file"
grep 'cannot open tag file' err.txt > /dev/null || {
  cat err.txt
  echo "SMOKE FAIL: readtags without a tags file does not say \"cannot open tag file\""
  exit 1
}

# 9. Odd input. A line of more than 5000 characters and a NUL byte: status
# 0, the tag in front of them, the tag on the long line and the tags of
# the sample file that follows on the command line are there. (What comes
# after a NUL on its line is not read, main/read.c:1260; the tags found
# behind it are printed, not judged.) Then a file that does not exist:
# the manual page gives no status for it; the source has a warning on
# stderr and goes on (main/main.c:213), so the status is 0 and the tags
# of the other file are written.
run 0 "the writer of the odd file" "$PERL" -e '
  open my $f, ">", "odd_input_file.c" or die "odd_input_file.c: $!\n";
  binmode $f;
  print $f "int before_long(void) { return 1; }\n";
  print $f "int long_line_func(void) { return 2; } /* ", "x" x 5000, " */\n";
  print $f "int nul_line_func(void) { return 3; }\0 after the nul\n";
  print $f "int after_nul(void) { return 4; }\n";
  close $f or die "odd_input_file.c: $!\n";
'
empty err.txt "stderr of the writer of the odd file"
uct 0 "ctags on a 5000-character line and a NUL byte" --sort=yes --excmd=pattern --fields=Kn -f odd.tags \
  odd_input_file.c smoke_sample_source.c
cat err.txt
for n in before_long long_line_func smoke_add smoke_point; do
  eq "$(awk -v n="$n" 'BEGIN { FS = "\t" } $1 == n { c++ } END { print c + 0 }' odd.tags)" "1" "the tag $n beside a long line and a NUL byte"
done
echo "tags found on and after the line with the NUL byte: $(awk 'BEGIN { FS = "\t" } $1 == "nul_line_func" || $1 == "after_nul" { printf "%s ", $1 }' odd.tags)"
uct 0 "ctags on a file that does not exist" --sort=yes --excmd=pattern --fields=Kn -f miss.tags \
  no-such-input-file.c smoke_sample_source.c
cat err.txt
empty out.txt "stdout of ctags on a file that does not exist"
grep 'ctags: Warning: cannot open input file "no-such-input-file.c"' err.txt > /dev/null || {
  echo "SMOKE FAIL: no warning on stderr for a file that does not exist"
  exit 1
}
eq "$(wc -l < err.txt | tr -d ' ')" "1" "lines on stderr for a file that does not exist"
eq "$(grep -v -c '^!_TAG_' miss.tags || true)" "9" "tags of the file that does exist"

# 10. Vim, when it is installed: no terminal, no vimrc, no viminfo, no
# swap file (as the smoke test of recipes/vim). It is given the tags file
# of part 4 and asked for the C function; where it lands goes into a file.
if [ -x "$VIM" ]; then
  cat > tag.vim << EOF
set tags=$T/tags.out
try
  tag smoke_add
  call writefile([expand('%:t') . ' ' . line('.')], 'vim.out')
catch
  call writefile(['error: ' . v:exception], 'vim.out')
endtry
qa!
EOF
  run 0 "vim -es with :tag smoke_add" TERM=dumb "$VIM" -u NONE -i NONE -N -n -es -S "$T/tag.vim"
  cat out.txt err.txt
  [ -f vim.out ] || { echo "SMOKE FAIL: vim wrote no vim.out"; exit 1; }
  eq "$(cat vim.out)" "smoke_sample_source.c 8" "the file and line vim lands on with :tag smoke_add"
  echo "vim: :tag smoke_add lands on $(cat vim.out)"
else
  echo "vim: no $VIM on this host, part 10 of the smoke test was not run"
fi

# 11. optscript: the first line of upstream's own test
# (Tmain/optscript.d/arithmetic.ps and the first two lines of
# arithmetic.expected).
cat > sum.ps << 'EOF'
(3 5 add) 3 5 add pstack clear
EOF
run 0 "optscript sum.ps" "$P/bin/optscript" sum.ps
empty err.txt "stderr of optscript"
cat > sum.want << 'EOF'
8
(3 5 add)
EOF
same out.txt sum.want "the answer of optscript"

# 12. Encodings, the reason libiconv is in the link: a line with the
# ISO-8859-1 byte for e-acute becomes UTF-8 in the pattern of its tag
# (main/read.c:1351), and stays as it is without the two options.
run 0 "the writer of the ISO-8859-1 file" "$PERL" -e '
  open my $f, ">", "latin_one_sample.c" or die "latin_one_sample.c: $!\n";
  binmode $f;
  print $f "const char *enc_text = \"caf\xe9\";\n";
  close $f or die "latin_one_sample.c: $!\n";
'
tagf "ctags --input-encoding=ISO-8859-1 --output-encoding=UTF-8" enc.tags \
  --input-encoding=ISO-8859-1 --output-encoding=UTF-8 latin_one_sample.c
run 0 "the check of the converted tag" "$PERL" -e '
  local $/;
  open my $f, "<", "enc.tags.body" or die "enc.tags.body: $!\n";
  binmode $f;
  my $t = <$f>;
  my $want = "enc_text\tlatin_one_sample.c\t/^const char *enc_text = \"caf\xc3\xa9\";\$/;\"\tvariable\tline:1\n";
  $t eq $want or die "the tag is not the line in UTF-8\n";
  print "converted: caf+c3a9\n";
'
cat out.txt
tagf "ctags without an encoding" enc.tags latin_one_sample.c
run 0 "the check of the tag that was not converted" "$PERL" -e '
  local $/;
  open my $f, "<", "enc.tags.body" or die "enc.tags.body: $!\n";
  binmode $f;
  my $t = <$f>;
  my $want = "enc_text\tlatin_one_sample.c\t/^const char *enc_text = \"caf\xe9\";\$/;\"\tvariable\tline:1\n";
  $t eq $want or die "the tag is not the line as it is in the file\n";
  print "not converted: caf+e9\n";
'
cat out.txt

# Every file the checks wrote, by name, and the four directories.
for f in smoke_sample_source.c first.sh sample.pl sample.py Makefile; do
  rm -f "${T:?}/smoke-tree-directory/$f"
done
rm -f "${T:?}/smoke-tree-directory/sub/deeper_file.c"
rmdir "$T/smoke-tree-directory/sub"
rmdir "$T/smoke-tree-directory"
rm -f "${T:?}/optionhome/.ctags.d/smoke-language-definition.ctags"
rmdir "$T/optionhome/.ctags.d"
rmdir "$T/optionhome"
for f in page.fixed man.err man.txt probe probe.out probe.txt probe.err \
    probe.got probe.want uctags-probe-file-with-long-name packcc.out \
    pegprobe.c pegprobe.h peg.out peg.err warnings.txt warnings-other.txt \
    nm.txt nmu.txt out.txt err.txt env.txt env.want features.txt \
    features.want languages.txt languages.err.want smoke_sample_source.c \
    first.sh sample.pl \
    sample.py Makefile want.raw tags.want tags.out tags.out.body TAGS.out \
    rec.tags rec.tags.body files.got files.want ex.tags ex.tags.body \
    stdout.body list.txt notes-for-regex.uctq smk.want smk.tags \
    smk.tags.body smk2.tags smk2.tags.body readtags.want one.want \
    odd_input_file.c odd.tags miss.tags tag.vim vim.out sum.ps sum.want \
    latin_one_sample.c enc.tags enc.tags.body; do
  rm -f "${T:?}/$f"
done
rm -f "${K:?}/strnlen.o"
cd /build/tmp
# Anything else in there is a file the test did not expect: a temporary
# file ctags left, a core.
rmdir "$T" || { echo "SMOKE FAIL: the smoke test left files behind:"; ls -la "$T"; exit 1; }

# The programs may not load a library from outside /usr/lib: not from the
# build tree, and not from the compiler's own directory.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# The programs hold "%top{" and "^%token" (main/selectors.c:332,
# optlib/yacc.c:37), which look like C99 formats to the gate; they are
# linked with hpuxc99.c, which is what it then asks. No "%lc".
gate depot-printf.sh "$P"
# No 32-bit pread or pwrite beside the 64-bit file calls; no iconv, no
# fnmatch and no pstat_getproc of the libc among the imports. The depot has
# no script, so tools/depot-names.sh has nothing to read.
gate depot-pread.sh "$P"
gate depot-iconv.sh "$P"
gate depot-fnmatch.sh "$P"
gate depot-pstat.sh "$P"

cp "$R/uctags.psf" "$PSF"
for cs in uctags.configure uctags.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/uctags-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/uctags-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/uctags-build.status
trap - EXIT
