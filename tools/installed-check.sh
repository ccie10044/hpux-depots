#!/usr/bin/sh
# Use each depot that was swinstalled since 2026-12-24 once from its
# installed path: every program is started through its link in
# /usr/local/bin, and each check has one known answer. A version line alone proves little, so most
# checks give the program something to do. readline has no program: its check
# compiles and links one against /opt/readline with /opt/gcc95.
#   sh installed-check.sh
# Run as root on ama-hpux00. It reads and writes only a scratch directory of
# its own under /build/tmp and removes nothing: the directory is left in place
# and named in the last line but one. The only network traffic is to 127.0.0.1:
# two echo requests (fping, mtr), connections to port 1, where nothing listens,
# one between two ncat, one to an nginx on port 18099 and one between two iperf
# on port 18101.
# Prints "ok" or "FAIL" for each check, then the counts. The exit status is 1
# when a check failed.
PATH=/usr/local/bin:/usr/bin:/usr/sbin:/sbin
export PATH
V=/build/tmp/install-verify.$$
mkdir -p $V && cd $V || exit 1
HOME=$V
export HOME
ulimit -c 0
umask 022
n=0
bad=0
# name, the substring wanted, what came out
chk() {
  n=`expr $n + 1`
  case "$3" in
    *"$2"*) echo "ok   $1: $3" | head -1 | cut -c1-140 ;;
    *) bad=`expr $bad + 1`; echo "FAIL $1: got [$3], want [$2]" | head -3 | cut -c1-250 ;;
  esac
}
printf 'hello\n' > a.txt
printf 'hello\nworld\n' > b.txt

out=$(unzip -v 2>&1 | head -1)
chk unzip "UnZip 6.0" "$out"
out=$(zip -q t.zip a.txt && unzip -p t.zip a.txt)
chk zip+unzip "hello" "$out"
out=$(lz4 -c a.txt 2> /dev/null | lz4 -dc 2> /dev/null)
chk lz4 "hello" "$out"
out=$(zstd -qc a.txt | zstd -dqc)
chk zstd "hello" "$out"
out=$(tree --version 2>&1 | head -1)
chk tree "v2.3.2" "$out"
out=$(echo 'eval(6*7)' | gm4)
chk gm4 "42" "$out"
printf '%%%%\ns: %s ;\n%%%%\n' "'a'" > t.y
out=$(bison -o t.tab.c t.y 2>&1; head -1 t.tab.c)
chk bison "GNU Bison 3.8.2" "$out"
printf '%%%%\na   ;\n%%%%\n' > t.l
chk flex "1 flex 2.6.4" "`flex -o lex.c t.l 2>&1; grep -c 'define YY_FLEX_SUBMINOR_VERSION 4' lex.c` `flex --version`"
out=$(sqlite3 :memory: 'select sqlite_version(), 6*7;')
chk sqlite3 "3.55.0|42" "$out"
# By a name without a directory, and through a link to a longer name.
out=$(sqlite3 a-new-database-file.db 'create table t(a); insert into t values(8); select a from t;' 2>&1)
ln -s "$V/a-new-database-file.db" sqlite-link.db
chk sqlite3-names "8 8" "$out $(sqlite3 "$V/sqlite-link.db" 'select a from t;' 2>&1)"
out=$(nano --version 2>&1 | head -1)
chk nano "version 9.4" "$out"
cp a.txt a2.txt
out=$(vim -e -s -u NONE -i NONE -c '%s/hello/HELLO/' -c wq a2.txt < /dev/null; cat a2.txt)
chk vim "HELLO" "$out"
out=$(vim --version 2>&1 | head -1)
chk vim-version "9.2" "$out"
out=$(xxd a.txt)
chk xxd "6865 6c6c" "$out"
out=$(iperf3 --version 2>&1 | head -1)
chk iperf3 "iperf 3.22.2" "$out"
out=$(netperf -V 2>&1 | head -1)
chk netperf "2.7.0" "$out"
out=$(socat -u OPEN:a.txt - 2>&1)
chk socat "hello" "$out"
out=$(socat -V 2>&1 | sed -n 2p)
chk socat-version "1.8.1.3" "$out"
out=$(printf 'caf\351\n' | giconv -f ISO-8859-1 -t UTF-8 | wc -c | tr -d ' ')
chk giconv "6" "$out"
out=$(pv -q a.txt)
chk pv "hello" "$out"
out=$(echo '2^64' | gbc)
chk gbc "18446744073709551616" "$out"
out=$(echo '2 64 ^ p' | gdc)
chk gdc "18446744073709551616" "$out"
out=$(unix2dos < a.txt | wc -c | tr -d ' ')
chk unix2dos "7" "$out"
out=$(unix2dos < a.txt | dos2unix | wc -c | tr -d ' ')
chk dos2unix "6" "$out"
out=$(lua -e 'io.write(_VERSION, " ", string.format("%d", 2^53), "\n")' 2>&1)
chk lua "Lua 5.5 9007199254740992" "$out"
chk lua-popen "3 lines" "$(printf '1\n2\n3\n' | lua -e 'local n = 0 for l in io.lines() do io.popen("echo " .. l):close() n = n + 1 end print(n .. " lines")' 2>&1)"
out=$(gfile /usr/bin/ls 2>&1)
chk gfile "PA-RISC" "$out"
out=$(mandoc -Tascii /usr/local/man/man1/mandoc.1 2>&1 | head -1)
chk mandoc "MANDOC(1)" "$out"
out=$(mksh -c 'echo $KSH_VERSION' 2>&1)
chk mksh "R59" "$out"
out=$(pkgconf --version 2>&1)
chk pkgconf "3.0.11" "$out"
out=$(PKG_CONFIG_PATH=/opt/readline/lib/pkgconfig pkgconf --libs --static readline 2>&1)
chk pkgconf+readline "-lreadline" "$out"
out=$(echo '{"a":[1,2,3]}' | jq -c '.a|add' 2>&1)
chk jq "6" "$out"
out=$(ncdu -v 2>&1 | head -1)
chk ncdu "ncdu 1.22" "$out"
cat > rl.c << 'EOF'
#include <stdio.h>
#include <readline/readline.h>
int main(void) { printf("readline %s\n", rl_library_version); return 0; }
EOF
out=$(/opt/gcc95/bin/gcc -I/opt/readline/include rl.c -L/opt/readline/lib -lreadline -ltermcap -o rl 2>&1 && ./rl)
chk readline "readline 8.3" "$out"
out=$(rlwrap -v 2>&1 | head -1)
chk rlwrap "rlwrap 0.48" "$out"
out=$(gwhich gsed 2>&1)
chk gwhich "/usr/local/bin/gsed" "$out"
out=$(gtime -f '%e elapsed' true 2>&1)
chk gtime "elapsed" "$out"
out=$(echo a.txt | gcpio -o 2> /dev/null | gcpio -t 2> /dev/null)
chk gcpio "a.txt" "$out"
out=$(gawk 'BEGIN { printf "%d\n", 2^53 }' 2>&1)
chk gawk "9007199254740992" "$out"
out=$(gsed 's/l/X/g' a.txt 2>&1)
chk gsed "heXXo" "$out"
out=$(ggrep -o 'el*' a.txt 2>&1)
chk ggrep "ell" "$out"
out=$(gfind . -name a.txt | gxargs echo)
chk gfind+gxargs "./a.txt" "$out"
out=$(gdiff -u a.txt b.txt | tail -1)
chk gdiff "+world" "$out"
out=$(gcmp -s a.txt a.txt && echo same)
chk gcmp "same" "$out"
out=$(llmc -V 2>&1)
chk llmc "llmc 1.0" "$out"
out=$(git --version 2>&1)
chk git-version "git version 2.98.0" "$out"
out=$(git hash-object a.txt 2>&1)
chk git-hash "ce013625030ba8dba906f756967f9e9ca394464a" "$out"
git init -q repo > git.out 2>&1
cp a.txt repo/a.txt
cd repo
git add a.txt >> ../git.out 2>&1
git -c user.name=test -c user.email=test@example.invalid commit -q -m first >> ../git.out 2>&1
commits=`git log --oneline 2>> ../git.out | wc -l | tr -d ' '`
cd $V
chk git-commit "1 commit, 0 lines of complaint" "$commits commit, `wc -l < git.out | tr -d ' '` lines of complaint"
out=$(cd repo && git fsck --full 2>&1 | grep -v -c '^Checking')
chk git-fsck "0" "$out"
# HP's fflush(NULL) drops what was read from a pipe; git calls it before a filter.
out=$(cd repo && git config filter.up.clean 'tr a-z A-Z' && echo 'f* filter=up' > .gitattributes && for f in f1 f2 f3; do echo $f > $f; done && ls f? | git hash-object --stdin-paths | wc -l | tr -d ' ')
chk git-pipe "3" "$out"
out=$(xxhsum a.txt > x.sum 2> /dev/null && xxhsum -c x.sum 2>&1)
chk xxhsum "a.txt: OK" "$out"
out=$(sipcalc 192.0.2.0/24 2>&1 | grep 'Broadcast address')
chk sipcalc "192.0.2.255" "$out"
out=$(drill -v 2>&1 | head -1)
chk drill "drill version 1.9.2" "$out"
out=$(ldns-nsec3-hash -t 12 -s aabbccdd example 2>&1)
chk ldns-nsec3-hash "0p9mhaveqvm6t7vbl5lop2u3t2rp3tom." "$out"
out=$(autossh -V 2>&1)
chk autossh "autossh 1.4g" "$out"

# The 25 depots of 2026-12-26.
PERL=/opt/perl/bin/perl
out=$(gsha256sum a.txt 2>&1)
chk gsha256sum "5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03" "$out"
out=$(gdate -u -d @86400 +%F 2>&1)
chk gdate "1970-01-02" "$out"
out=$(mwhois -h 127.0.0.1 -p 1 example 2>&1; echo "exit $?")
chk mwhois "refused|exit 2" "$(echo "$out" | tr '\n' '|')"
out=$(snmptranslate -On SNMPv2-MIB::sysDescr.0 2>&1)
chk snmptranslate ".1.3.6.1.2.1.1.1.0" "$out"
out=$(echo 'abc123def' | pcre2grep -o '(?<=c)\d+' 2>&1)
chk pcre2grep "123" "$out"
# one packet in a capture file of link type 101 (raw IP)
$PERL -e 'print pack("H*", join("",
  "a1b2c3d4", "00020004", "00000000", "00000000", "0000ffff", "00000065",
  "00000000", "00000000", "0000001c", "0000001c",
  "4500001c000000004001f6ddc0000201c0000202", "0800f7fd00010001"))' > icmp.cap
out=$(tcpdump -n -r icmp.cap 2>/dev/null)
chk tcpdump "IP 192.0.2.1 > 192.0.2.2: ICMP echo request, id 1, seq 1, length 8" "$out"
out=$(wget --version 2>&1 | head -1)
chk wget-version "GNU Wget 1.25.0" "$out"
out=$(wget -q -t 1 -O - http://127.0.0.1:1/ 2>&1; echo "exit $?")
chk wget "exit 4" "$out"
echo '<html><body><p>one &amp; <b>two</b></p></body></html>' > page.html
out=$(lynx -dump "file://localhost$V/page.html" 2>&1 | grep one)
chk lynx "one & two" "$out"
out=$(fping 127.0.0.1 2>&1)
chk fping "127.0.0.1 is alive" "$out"
# Not --version, which prints 10.0, nor \v(version), which is 1000415 in the
# source of 10.0.416 (ck_l_ver in ckcmai.c).
out=$(ckermit -Y -C 'echo {\v(fullversion) \feval(6*7)}, exit' < /dev/null 2>&1 | tail -1)
chk ckermit "10.0.416 Beta.12 42" "$out"
out=$(echo 'puts [expr {2**64}]' | tclsh8.6 2>&1)
chk tclsh8.6 "18446744073709551616" "$out"
out=$(expect -c 'log_user 0; spawn cat; send "ping\r"; expect -re "ping\r\nping\r\n" { puts matched }' 2>&1)
chk expect "matched" "$out"
echo 'first' > app.log
printf '%s {\n  rotate 2\n  create\n}\n' "$V/app.log" > rotate.conf
out=$(logrotate -f -s "$V/rotate.state" rotate.conf 2>&1; cat app.log.1; wc -c < app.log | tr -d ' ')
chk logrotate "first|0|" "$(echo "$out" | tr '\n' '|')"
out=$(stunnel -version 2>&1 | grep '^stunnel ')
chk stunnel "stunnel 5.83 on " "$out"
echo '<a><b>1</b><b>2</b></a>' > a.xml
out=$(xmllint --xpath 'sum(//b)' a.xml 2>&1)
chk xmllint "3" "$out"
cat > a.xsl << 'EOF'
<xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform">
<xsl:output method="text"/>
<xsl:template match="/"><xsl:value-of select="count(//b)"/> elements</xsl:template>
</xsl:stylesheet>
EOF
out=$(xsltproc a.xsl a.xml 2>&1)
chk xsltproc "2 elements" "$out"
mkdir gnupg.home
chmod 700 gnupg.home
out=$(gpg --homedir "$V/gnupg.home" --no-options --batch --with-colons --print-md SHA256 a.txt 2>&1)
chk gpg "5891B5B522D5DF086D0FF0B110FBD9D21BB4FC7163AF34D08286A2E846F6BE03" "$out"
out=$(msmtp -C /dev/null --pretend --host=127.0.0.1 --port=1 --from=a@example.invalid b@example.invalid < a.txt 2>&1 | grep -E '^(host|port) ')
chk msmtp "host = 127.0.0.1|port = 1|" "$(echo "$out" | tr '\n' '|')"
# a small project taken through aclocal, autoconf, automake and configure
mkdir proj
cd proj
printf 'AC_INIT([hello],[1.0])\nAM_INIT_AUTOMAKE([foreign])\nAC_CONFIG_FILES([Makefile])\nAC_OUTPUT\n' > configure.ac
printf 'dist_data_DATA = a.txt\n' > Makefile.am
cp ../a.txt a.txt
out=$(aclocal 2>&1 && autoconf 2>&1 && automake --add-missing --copy 2>&1; sh ./configure --version 2>&1 | head -2 | tr '\n' '|')
chk autoconf "hello configure 1.0|generated by GNU Autoconf 2.73|" "$out"
out=$(head -1 Makefile.in 2>&1)
chk automake "Makefile.in generated by automake 1.20 from Makefile.am." "$out"
cd $V
echo 'int f(int a) { return a + 1; }' > f.c
out=$(libtool --mode=compile /opt/gcc95/bin/gcc -c f.c 2>&1 | tail -1; sed -n "s/^pic_object=//p" f.lo)
chk libtool "'.libs/f.o'" "$out"
out=$(uctags -f - f.c 2>&1)
chk uctags "f	f.c	/^int f(int a)" "$out"
uctags -f f.tags f.c 2> /dev/null
out=$(readtags -t f.tags f 2>&1)
chk readtags "f	f.c	/^int f(int a)" "$out"
out=$(cscope -b -k f.c rl.c 2>&1 < /dev/null; cscope -d -k -L -1 main 2>&1 < /dev/null)
# "(void )": cscope prints a blank behind a keyword of its table.
chk cscope "rl.c main 3 int main(void ) {" "$out"
out=$(check_nrpe -V 2>&1 | grep '^Version')
chk check_nrpe-version "Version: 4.2.0" "$out"
out=$(check_nrpe -n -H 127.0.0.1 -p 1 -t 10 2>&1)
chk check_nrpe "refused" "$out"
# tig on a terminal of its own (expect gives it one), with the repository made
# above. An expect block has to begin with a new line: written on one line,
# expect takes all of it for one pattern.
cat > tig.exp << 'EOF'
log_user 0
set timeout 30
set env(TERM) vt100
cd repo
spawn tig
expect {
  -re "first" {
    send "q"
    expect {
      eof { puts "commit shown, ended" }
      timeout { puts "no end" }
    }
  }
  timeout { puts "no commit on the screen" }
  eof { puts "ended early" }
}
EOF
out=$(expect tig.exp 2>&1)
chk tig "commit shown, ended" "$out"
printf '@settitle T\n@node Top\n@top T\n@itemize\n@item one\n@end itemize\n@bye\n' > t.texi
out=$(makeinfo --plaintext t.texi 2>&1 | grep one)
chk makeinfo "one" "$out"
makeinfo --no-split -o t.info t.texi > makeinfo.out 2>&1
out=$(info -f ./t.info -o - 2>/dev/null | grep -c one)
chk info "1" "$out"
out=$(mutt -v 2>&1 | head -1)
chk mutt-version "Mutt 2.5.0" "$out"
# mutt opens a mailbox of one message, read-only, on a terminal of its own.
# The terminal gets a size: mutt 2.5.0 with ncurses 6.6 refuses one that
# reports 0 by 0, on any system (it calls use_env(0)). With a hostname in its
# configuration it asks no name service.
printf 'set hostname="mutt.example.invalid"\nset folder="%s"\n' "$V" > mutt.rc
cat > inbox << 'EOF'
From sender@example.invalid Sat Dec 19 10:00:00 2026
Date: Sat, 19 Dec 2026 10:00:00 +0000
From: Sender Example <sender@example.invalid>
To: reader@example.invalid
Subject: installed check
Message-ID: <installed-check@example.invalid>

hello

EOF
cat > mutt.exp << 'EOF'
log_user 0
set timeout 30
set env(TERM) vt100
set stty_init "rows 24 columns 80"
spawn mutt -n -F mutt.rc -R -f inbox
expect {
  -re "installed check" {
    send "x"
    expect {
      eof { puts "message shown, ended" }
      timeout { puts "no end" }
    }
  }
  timeout { puts "no message on the screen" }
  eof { puts "ended early" }
}
EOF
out=$(expect mutt.exp 2>&1)
chk mutt "message shown, ended" "$out"
# ncat serves a file once on 127.0.0.1 and a second ncat reads it. The scans
# are connect() scans: --unprivileged keeps nmap and nping from opening the
# network card, which they do as root.
ncat -n -l 127.0.0.1 40311 < b.txt > ncat.out 2>&1 &
sleep 2
out=$(ncat -n --recv-only 127.0.0.1 40311 < /dev/null 2>&1 | tr '\n' ' ')
wait
chk ncat "hello world" "$out"
out=$(nmap --unprivileged -n -Pn -sT -p 1 127.0.0.1 2>&1 | grep '^1/tcp')
chk nmap "1/tcp closed" "$out"
out=$(nmap --unprivileged -n -Pn -sT -p 1 --script-help banner 2>&1 | grep -c '^https://nmap.org/nsedoc/scripts/banner.html')
chk nmap-scripts "1" "$out"
out=$(nping --unprivileged --tcp-connect -c 1 -p 1 127.0.0.1 2>&1 | grep '^TCP connection attempts')
chk nping "attempts: 1" "$out"
out=$(less --version | head -1)
chk less-version "less 710" "$out"
out=$(less b.txt | tr '\n' ' ')
chk less "hello world" "$out"
printf 'a one\0b two\0' > names0
out=$(gxargs -0 -n 1 echo got < names0 | tr '\n' ' ')
chk gxargs "got a one got b two" "$out"
out=$(mtr -n -r -c 1 127.0.0.1 2>&1 | grep '127\.0\.0\.1')
chk mtr "127.0.0.1" "$out"
out=$(mtr --version)
chk mtr-version "mtr 0.97" "$out"
# The ncurses that zsh and tmux load, asked for two capabilities of a terminal
# that has them.
out=$(ncursesw6-config --version)
chk ncurses "6.6" "$out"
out=$(TERM=vt100 /opt/zsh/bin/zsh -f -c 'zmodload zsh/terminfo && echo cols $terminfo[cols] lines $terminfo[lines]' 2>&1)
chk ncurses-zsh "cols 80 lines 24" "$out"
out=$(/usr/local/bin/tmux -V)
chk ncurses-tmux "tmux 3" "$out"
# A page whose tail HP's man lost until 2026-12-26: its last heading.
out=$(tbl -TX /opt/git/share/man/man1/git-reset.1 2>&1 | neqn 2>&1 | nroff -h -man 2>&1 | col -bx | grep -c '^ *GIT *$')
chk git-page "1" "$out"
# Until 2026-12-26 gdf -l and gdu took vxfs for a file system of another host.
out=$(gdf -l --output=fstype 2>&1 | grep -c '^vxfs')
chk gdf-local "[$(awk '$3 == "vxfs" { n++ } END { print n + 0 }' /etc/mnttab)]" "[$out]"
out=$(printf 'b\na\n' | gsort | gsha256sum | cut -c1-16)
chk gsort+gsha256sum "911169ddaaf146af" "$out"
mkdir -p rs/src rs/dst
cp a.txt b.txt rs/src/
out=$(rsync -a --stats rs/src/ rs/dst/ 2>&1 | grep 'files transferred'; cmp rs/src/b.txt rs/dst/b.txt && echo same)
chk rsync "transferred: 2
same" "$out"
# --iconv: the first depot of rsync ended with a memory fault here. The name
# is an e-acute in ISO 8859-1, and the "remote shell" runs the command here.
printf '#!/usr/bin/sh\nshift\nexec "$@"\n' > rs/rsh.sh
chmod 755 rs/rsh.sh
N=$(printf 'caf\351.txt')
cp a.txt "rs/src/$N"
out=$(rsync -a -e "$V/rs/rsh.sh" --rsync-path=/opt/rsync/bin/rsync --iconv=iso88591 rs/src/ "localhost:$V/rs/dst/" 2>&1; echo "status $?"; cmp "rs/src/$N" "rs/dst/$N" && echo same)
chk rsync-iconv "status 0
same" "$out"
# The last third of rsync.1 was missing until 2026-12-26: its last heading.
out=$(tbl -TX /opt/rsync/share/man/man1/rsync.1 2>&1 | neqn 2>&1 | nroff -h -man 2>&1 | col -bx | grep -c '^ *AUTHOR')
chk rsync-page "1" "$out"
# Three things that zsh 5.9 got wrong: a \u escape, unset of the array of a
# tied pair (a memory fault), and modules that were not linked in.
out=$(zsh --version)
chk zsh "zsh 5.9.3" "$out"
out=$(LC_ALL=en_US.utf8 zsh -f -c 'print -n "\u00e9"' 2>&1 | od -An -tx1 | tr -cd '0-9a-f')
chk zsh-escape "[c3a9]" "[$out]"
out=$(zsh -f -c 'typeset -T FOO foo; foo=(a b); unset foo; print alive' 2>&1; echo "status $?")
chk zsh-tied "alive
status 0" "$out"
out=$(zsh -f -c 'zmodload zsh/mathfunc zsh/zpty && zmodload -F zsh/stat b:zstat && print $((int(sqrt(16)))) $(zstat +size a.txt)' 2>&1)
chk zsh-modules "4 6" "$out"
# nginx in the foreground as one process, with its files in the scratch
# directory: it serves one file on 127.0.0.1 and is told to end. root has to
# name an account: the default is nginx, which the depot does not create.
mkdir -p ng/html ng/tmp
echo "served by nginx" > ng/html/index.html
cat > ng/nginx.conf << EOF
daemon off;
master_process off;
user bin bin;
worker_rlimit_nofile 256;
error_log $V/ng/error.log;
pid $V/ng/nginx.pid;
lock_file $V/ng/nginx.lock;
events { worker_connections 100; use poll; }
http {
  access_log off;
  client_body_temp_path $V/ng/tmp/c;
  proxy_temp_path $V/ng/tmp/p;
  fastcgi_temp_path $V/ng/tmp/f;
  uwsgi_temp_path $V/ng/tmp/u;
  scgi_temp_path $V/ng/tmp/s;
  server { listen 127.0.0.1:18099; location / { root $V/ng/html; } }
}
EOF
nginx -e $V/ng/error.log -c $V/ng/nginx.conf > ng/out 2>&1 &
ngpid=$!
i=0
while [ ! -s ng/nginx.pid ] && [ $i -lt 10 ]; do sleep 1; i=`expr $i + 1`; done
out=$(/opt/curl/bin/curl -s -m 10 http://127.0.0.1:18099/index.html 2>&1)
nginx -e $V/ng/error.log -c $V/ng/nginx.conf -s quit >> ng/out 2>&1
wait $ngpid
chk nginx "served by nginx, status 0" "$out, status $?"
# groff formats a page with a table. HP's man goes on using HP's nroff and tbl.
printf '.TH T 1\n.SH NAME\nt \\- a page\n.TS\nl l.\nred\tblue\n.TE\n' > g.1
out=$(groff -man -t -Tascii -P-c g.1 2>&1 | col -bx | tr '\t\n' '  ' | tr -s ' ')
chk groff "NAME t - a page red blue" "$out"
out=$(type nroff tbl neqn soelim col | sed 's/.* //' | tr '\n' ' ')
chk groff-names "/usr/bin/nroff /usr/bin/tbl /usr/bin/neqn /usr/bin/soelim /usr/bin/col" "$out"
# datamash: groups with a sum and a median. decorate: IP addresses in order.
out=$(printf 'a 1\nb 10\na 4\nb 20\na 2.5\n' | datamash -s -W -g 1 sum 2 median 2 | tr '\t\n' ' |')
chk datamash "a 7.5 2.5|b 30 15|" "$out"
out=$(printf '192.0.2.10\n192.0.2.9\n' | decorate -k1,1:ipv4 | tr '\n' ' ')
chk decorate "192.0.2.9 192.0.2.10" "$out"
# GNU Parallel: jobs in the order given, and parsort, which starts bash.
out=$(parallel -j2 -k 'echo {}-{#}' ::: a 'b c' 2>&1 | tr '\n' '|')
chk parallel "a-1|b c-2|" "$out"
out=$(printf 'pear\napple\nfig\n' | parsort 2>&1 | tr '\n' ' ')
chk parsort "apple fig pear" "$out"
# GNU Screen: a detached session of its own socket directory, listed and ended.
mkdir screen-dir && chmod 700 screen-dir
SCREENDIR=$V/screen-dir; export SCREENDIR
screen -c /dev/null -dmS verify /usr/bin/sh -c 'echo "in a window, TERM $TERM" > screen.txt; sleep 60' 2>&1
i=0
while [ ! -s screen.txt ] && [ $i -lt 20 ]; do sleep 1; i=$((i + 1)); done
out="$(cat screen.txt 2>&1) $(screen -ls | grep -c '\.verify')"
screen -S verify -X quit
i=0
while screen -ls | grep '\.verify' > /dev/null && [ $i -lt 20 ]; do sleep 1; i=$((i + 1)); done
chk screen "in a window, TERM screen 1 0" "$out $(screen -ls | grep -c '\.verify')"
unset SCREENDIR
# lftp: a copy through its file:// protocol, and the libraries it loads.
mkdir lftp-home lftp-from
echo "a line for lftp" > lftp-from/source.txt
LFTP_HOME=$V/lftp-home lftp -c "open file://$V/lftp-from; get source.txt -o $V/lftp-copy.txt" 2>&1 < /dev/null
chk lftp "a line for lftp" "$(cat lftp-copy.txt 2>&1)"
chk lftp-libs 0 "$(/usr/ccs/bin/odump -sllibloadlist /opt/lftp/bin/lftp | grep '\^' | grep -v -c '/usr/lib/')"
# Monitoring Plugins: called by their full path, there are no links.
MP=/opt/monplugins/libexec
out=$($MP/check_dummy 2 "text of the check" 2>&1); rc=$?
chk monplugins "CRITICAL: text of the check 2" "$out $rc"
$MP/check_disk -w 1 -c 1 -p /build > disk.txt 2>&1; rc=$?
chk monplugins-disk "0 1" "$rc $(grep -c "'/build'=[0-9]*B" disk.txt)"
chk monplugins-setuid 0 "$(find /opt/monplugins/libexec -type f \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')"
printf 'one\ntwo\n' > ds1.txt
printf 'one\n2\n3\n' > ds2.txt
diff -c ds1.txt ds2.txt > ds.patch
chk diffstat " 1 file changed, 3 modifications(!)" "$(diffstat ds.patch 2>&1 | tail -n 1)"
chk lzip "hello" "$(echo hello | lzip -9 2>&1 | lzip -dc 2>&1)"
chk dialog "Version: 1.3-20260721" "$(dialog --version 2>&1)"
# picocom: no serial port is opened.
chk picocom "picocom v3.1" "$(picocom --help 2>&1 | head -n 1)"
chk indent "    return 0;" "$(echo 'int main(void){return 0;}' | indent -kr -st 2>&1 | grep return)"
printf '%s\n' %% switch router %% > words.gperf
chk gperf 1 "$(gperf -L ANSI-C words.gperf 2>&1 | grep -c '^in_word_set ')"
# cabextract: a cabinet with one stored file, written here byte by byte.
perl -e 'print pack("H*", join("", @ARGV))' \
  4d5343460000000050000000000000002c000000000000000301010001000000000000004200000001000000 \
  060000000000000000009b5b00602000612e74787400000000000600060068656c6c6f0a > a.cab
chk cabextract "hello" "$(cabextract -q -p a.cab 2>&1)"
chk tcsh "8589934592 b a" "$(tcsh -f -c '@ n = 2147483648 * 4; set l = (a b); echo $n $l[2] $l[1]' 2>&1)"
chk joe "Editor v4.8" "$(TERM=vt100 joe --version 2>&1 < /dev/null)"
# The numbered packages of docs/NEXT-100.md, and byacc, jo, dash and units.
out=$(pwgen -1 -s 20 3 2>&1)
chk pwgen "3 20 20 20" "$(echo "$out" | sort -u | wc -l | tr -d ' ') $(echo "$out" | awk '{ printf "%d ", length($0) }')"
chk lzop "hello" "$(lzop -c a.txt 2>/dev/null | lzop -dc 2>&1)"
chk ged "hallo" "$(printf 's/e/a/\np\nq\nq\n' | ged -s a.txt 2>&1)"
chk libdeflate "hello" "$(libdeflate-gzip -c a.txt 2>&1 | gzip -dc)"
chk vttest "VT100 test program" "$(vttest -V 2>&1)"
chk cmark "<h1>x</h1>" "$(printf '# x\n' | cmark 2>&1)"
printf '%%%%\ns : %s ;\n' "'a'" > g.y
chk byacc "y.tab.c" "$(byacc g.y 2>&1; ls y.tab.c)"
chk jo '{"a":1,"b":[true,"x"]}' "$(jo a=1 b="$(jo -a true x)" 2>&1)"
chk abduco "abduco-0.6" "$(abduco -v 2>&1)"
chk cksfv "363A3020" "$(cksfv a.txt 2>&1 | tail -n 1)"
chk figlet "|_| |_|_|" "$(figlet hi 2>&1)"
chk dtach "dtach - version 0.9" "$(dtach --version 2>&1 | head -n 1)"
chk brotli "hello" "$(brotli -c a.txt 2>/dev/null | brotli -dc 2>&1)"
mkdir -p twins
cp a.txt twins/one
cp a.txt twins/two
chk duff "twins/two" "$(duff twins/* 2>&1 | sort | tail -n 1)"
printf '{\\rtf1 {\\b bold} text}\n' > r.rtf
chk unrtf "<b>bold</b> text" "$(unrtf --html r.rtf 2>&1 | grep bold)"
chk help2man ".TH TREE" "$(help2man -N tree 2>&1 | grep '^.TH')"
# A program or a test that writes to a device HP-UX lacks (/dev/full) leaves a
# regular file there when root runs it. null2 has been there since 2026-12-16.
chk dev-files "[]" "[$(find /dev -type f ! -name null2)]"
echo 'print([1, 2, 3].join("-"), 0.1 + 0.2);' > dk.js
chk duktape "1-2-3 0.30000000000000004" "$(duk dk.js 2>&1)"
chk stress "successful run completed" "$(stress -c 1 -t 1 2>&1)"
chk bzip3 "hello" "$(bzip3 -c a.txt 2>/dev/null | bzip3 -dc 2>&1)"
# The server ends after one client (-P 1), or after 40 seconds.
/opt/perl/bin/perl -e 'alarm 40; exec @ARGV' /usr/local/bin/iperf -s -B 127.0.0.1 -p 18101 -P 1 > iperf-s.out 2>&1 &
srv=$!
sleep 3
chk iperf2 "1.00 MBytes" "$(/opt/perl/bin/perl -e 'alarm 30; exec @ARGV' /usr/local/bin/iperf -c 127.0.0.1 -p 18101 -n 1M -f M 2>&1 | tail -n 1)"
wait $srv
chk links "one two" "$(echo '<p>one <b>two</b>' > l.html; links -dump l.html 2>&1)"
chk bbe "hallo" "$(bbe -e 's/ello/allo/' a.txt 2>&1)"
chk nkf "UTF-8" "$(printf '\343\201\202\n' | nkf -g 2>&1)"
chk mawk "3 5" "$(mawk 'BEGIN { print length("abc"), index("hello", "o") }' 2>&1)"
chk fetchmail "This is fetchmail release 6.6" "$(fetchmail -V -f /dev/null 2>&1 | sed -n 2p)"
chk dash "4 bc" "$(dash -c 'a=abc; echo $((1 + 3)) ${a#a}' 2>&1)"
chk units "* 0.3048" "$(units ft m 2>&1 | head -n 1 | tr -d '\t')"
chk par "aa bb|cc|" "$(printf 'aa\nbb cc\n' | par w5 2>&1 | tr '\n' '|')"
chk dnstracer "DNSTRACER version" "$(dnstracer 2>&1 | head -n 1)"
printf '#include <lzo/lzoconf.h>\n#include <stdio.h>\nint main(void) { printf("%%s %%d\\n", lzo_version_string(), lzo_init()); return 0; }\n' > lz.c
chk lzo "2.10 0" "$(/opt/gcc95/bin/gcc -o lz lz.c -I/opt/lzo/include /opt/lzo/lib/liblzo2.a 2>&1; ./lz)"
chk lighttpd "lighttpd/1.4" "$(lighttpd -v 2>&1 | head -n 1)"
chk memcached "memcached 1" "$(memcached -V 2>&1)"
printf 'A= b c\nall:\n.for i in ${A}\n\t@echo x$i\n.endfor\n' > mk.bsd
chk bmake "xb xc" "$(bmake -f mk.bsd 2>&1 | tr '\n' ' ')"
mkdir qu; cp a.txt qu/f
chk quilt "+hallo" "$(cd qu && quilt new p.diff 2>&1 && quilt add f 2>&1 && echo hallo > f && quilt refresh 2>&1 && grep '^+hallo' patches/p.diff)"
chk recode "&eacute;" "$(printf '\303\251\n' | recode u8..h 2>&1)"
printf 'server:\n  directory: "%s"\n  username: ""\n  chroot: ""\n' "$V" > ub.conf
chk unbound "no errors in ub.conf" "$(unbound-checkconf ub.conf 2>&1)"
chk gforth "42" "$(gforth -e '6 7 * . cr bye' 2>&1)"
printf '$TTL 60\n@ IN SOA ns.example.invalid. h.example.invalid. 1 2 3 4 5\n IN NS ns.example.invalid.\n' > z.zone
chk nsd "zone example.invalid is ok" "$(nsd-checkzone example.invalid z.zone 2>&1)"
printf 'From a@example.invalid Mon Dec 27 10:00:00 2026\nFrom: a@example.invalid\nSubject: first one\n\nx\n' > s.mbox
chk s-nail "first one" "$(MAILRC=/dev/null s-nail -n -S folder= -RHf s.mbox 2>&1)"
chk vifm "Version: 0" "$(vifm --version 2>&1 | head -n 1)"
chk haproxy "HAProxy version 3" "$(haproxy -v 2>&1 | head -n 1)"
printf 'msgid "a"\nmsgstr "b"\n' > m.po
chk gettext 'msgstr "b"' "$(msgfmt -o m.mo m.po 2>&1; msgunfmt m.mo 2>&1)"
chk ncompress "hello" "$(ncompress -c a.txt | uncompress -c 2>&1)"
chk tcl "9.1.0 1267650600228229401496703205376" "$(echo 'puts "[info patchlevel] [expr {2**100}]"' | tclsh9.1 2>&1)"
printf 'int f(void) { int a[2]; a[2] = 0; return a[0]; }\n' > cp.c
chk cppcheck "arrayIndexOutOfBounds" "$(cppcheck -q cp.c 2>&1)"
chk pigz "hello" "$(pigz -p 2 -c a.txt 2>&1 | gzip -dc)"
chk hexedit "usage: hexedit" "$(hexedit --help 2>&1 | head -n 1)"
chk wdiff "a [-b-] {+x+} c" "$(echo a b c > w1; echo a x c > w2; wdiff w1 w2 2>&1)"
mkdir detox-dir; echo x > "detox-dir/a b&c"
detox detox-dir/* 2>&1
chk detox "a_b" "$(ls detox-dir)"
chk zopfli "hello" "$(zopfli -c a.txt 2>&1 | gzip -dc)"
chk colordiff "+world" "$(colordiff --color=no -u a.txt b.txt 2>&1)"
chk enscript "%!PS-Adobe" "$(enscript -q -p - a.txt 2>&1 | head -n 1)"
cp b.txt rz.txt
chk rzip "hello world" "$(rzip rz.txt 2>&1; rzip -d rz.txt.rz 2>&1; tr '\n' ' ' < rz.txt)"
printf -- '--- a/x\n+++ b/x\n@@ -1 +1 @@\n-hello\n+hallo\n' > pu.diff
chk patchutils "! a/x" "$(lsdiff -s pu.diff 2>&1)"
printf 'int f(int a) { if (a) return 1; return 0; }\n' > pm.c
chk pmccabe "f" "$(pmccabe pm.c 2>&1 | grep '^2')"
chk uchardet "UTF-8" "$(printf '\303\251t\303\251 \303\240 la fran\303\247aise\n' | uchardet 2>&1)"
mkdir -p twins; cp a.txt twins/one; cp a.txt twins/two; cp b.txt twins/three
chk fdupes "twins/one twins/two" "$(fdupes -1 -o name twins 2>&1)"
chk lrzsz "lrz" "$(rz --version 2>&1 | head -n 1) $(sz --version 2>&1 | head -n 1)"
chk rhash "b1946ac92492d2347c6235b4d2611184" "$(rhash --md5 a.txt 2>&1)"
chk enca "UTF-8" "$(printf 'p\305\231\303\255li\305\241 \305\276lu\305\245ou\304\215k\303\275\n' | enca -L cs 2>&1 | tr '\n' ' ')"
chk bvi "not from a terminal" "$(bvi a.txt < /dev/null 2>&1 | head -n 1)"
chk vbindiff "VBinDiff 3.0_beta5" "$(vbindiff --version 2>&1 | tr "\n" " ")"
printf '%%%%{ machine m; main := "a"; }%%%%\n%%%% write data;\n' > r.rl
chk ragel "m_start" "$(ragel -o r.rl.c r.rl 2>&1; grep m_start r.rl.c)"
printf '/*!re2c re2c:yyfill:enable = 0; re2c:define:YYCTYPE = char; "a" { return 1; } * { return 0; } */\n' > r.re
chk re2c "yych" "$(re2c r.re 2>&1 | grep yych | head -n 1)"
printf 'mov ax, 1\nret\n' > n.asm
chk nasm "B80100" "$(nasm -f bin -o n.bin n.asm 2>&1; ndisasm n.bin | head -n 1)"
chk lowdown "<em>x</em>" "$(printf '*x*\n' | lowdown 2>&1)"
printf 'mov ax, 1\nret\n' > y.asm
chk yasm "B80100" "$(yasm -f bin -o y.bin y.asm 2>&1; perl -0777 -ne 'print uc unpack("H*", $_)' y.bin)"
printf 'void b(void) { }\nint main(void) { b(); return 0; }\n' > cf.c
chk cflow "main() <int main (void) at cf.c:2>" "$(/opt/cflow/bin/cflow cf.c 2>&1)"
chk astyle "    return 0;" "$(printf 'int f()\n{\nreturn 0;\n}\n' | astyle 2>&1)"
printf 'int f(int a) { if (a = 1) { return 1; } return 0; }\n' > sp.c
chk splint "Test expression for if" "$(splint sp.c 2>&1)"
chk redis "v=8" "$(redis-server --version 2>&1) $(redis-cli --version 2>&1)"
echo 'print([1, 2, 3].join("-"), 0.1 + 0.2);' > mj.js
chk mujs "1-2-3 0.30000000000000007" "$(mujs mj.js 2>&1)"
chk ksh93 "0.5 b" "$(ksh93 -c 'typeset -A m=([a]=b); echo $((1.0 / 2)) ${m[a]}' 2>&1)"
printf 's <- [0-9]+ .*\n' > p.peg
chk peg "yyparse" "$(peg p.peg 2>&1 | grep YYPARSE)"
chk gdbm "b" "$(printf 'store a b\nfetch a\n' | gdbmtool -n -q t.gdbm 2>&1)"
chk jimtcl "42 cba" "$(jimsh -e 'list [expr {6 * 7}] [string reverse abc]' 2>&1)"
chk ddrescue "hello" "$(ddrescue -q a.txt dr.out dr.map 2>&1; cat dr.out)"
chk html2text "one two" "$(printf '<p>one <i>two</i></p>\n' | html2text 2>&1 | tr -d '_\010' | tr '\n' ' ')"
cp a.txt rc.txt
chk rcs "hello" "$(gci -q -u -t-x -mx rc.txt 2>&1; gco -q -p rc.txt 2>&1)"
printf 'rule c\n  command = cp $in $out\nbuild sam.out: c a.txt\n' > build.ninja
chk samurai "hello" "$(samu 2>&1 > /dev/null; cat sam.out)"
echo 'REM 27 Dec 2026 MSG a day' > re.rem
chk remind "a day" "$(remind re.rem 27 Dec 2026 2>&1)"
chk discount "<h1>x</h1>" "$(printf '# x\n' | markdown 2>&1)"
chk ispell "helllo" "$(echo 'helllo world' | ispell -l 2>&1)"
chk minicom "minicom version 2" "$(TERM=vt100 minicom -v 2>&1 | head -n 1)"
chk calc "1267650600228229401496703205376" "$(calc '2^100' 2>&1)"
chk hunspell "Hunspell 1" "$(hunspell -v 2>&1 | head -n 1)"
mkdir gt; printf 'int fun(void) { return 0; }\n' > gt/g.c
chk global "g.c" "$(cd gt && gtags 2>&1 && global fun 2>&1)"
perl -e 'open F, ">", "fl.img" or die; truncate F, 1474560'
chk mtools "hello" "$(mformat -i fl.img -f 1440 :: 2>&1; mcopy -i fl.img a.txt ::A.TXT 2>&1; mtype -i fl.img ::A.TXT 2>&1)"
mkdir cvsroot
chk cvs "RCS file" "$(cvs -d "$V/cvsroot" init 2>&1; mkdir cvw; cp a.txt cvw/; (cd cvw && cvs -d "$V/cvsroot" -Q import -m x mod v r) 2>&1; cvs -d "$V/cvsroot" -Q rlog mod 2>&1 | grep 'RCS file')"
chk netcat "netcat" "$(netcat --help 2>&1 | head -n 1)"
cp a.txt sp.txt
tr h j < sp.txt | sponge sp.txt 2>&1
chk moreutils "jello" "$(cat sp.txt) $(isutf8 a.txt 2>&1)"
chk axel "Axel 2" "$(axel --version 2>&1 | head -n 1)"
chk aspell "@(#) International Ispell" "$(aspell -v 2>&1)"
chk aspell "apple" "$(printf 'apple\napplet\n' | /opt/aspell/bin/prezip -z 2>&1 | /opt/aspell/bin/prezip -d 2>&1)"
chk tinyproxy "tinyproxy 1" "$(tinyproxy -v 2>&1)"
chk cdecl "pointer to function" "$(cdecl explain 'int (*f)(void)' 2>&1)"
printf 'all: # say it\n\t@echo made\n' > mk.re
chk remake "made" "$(remake -f mk.re 2>&1)"
chk quickjs "[ 1, 4, 9 ] 1e+21" "$(qjs -e 'print([1, 2, 3].map(x => x * x), 1e21)' 2>&1)"
chk ncftp "NcFTP" "$(ncftpget -v 2>&1 | head -n 1) $(ncftp -h 2>&1 | grep NcFTP)"
chk yash "a b 3" "$(yash -c 'x=(a b c); echo ${x[1]} ${x[2]} ${x[#]}' 2>&1)"
chk vile "vile version 9" "$(vile -V 2>&1 | head -n 1)"
chk newlisp "(1 4 9)" "$(newlisp -n -e '(map (fn (x) (* x x)) (list 1 2 3))' 2>&1)"
chk pbzip2 "hello" "$(pbzip2 -p2 -c a.txt 2>&1 | bzip2 -dc)"
chk nuttcp "nuttcp-" "$(nuttcp -V 2>&1)"
chk nawk "3 5" "$(nawk 'BEGIN { print length("abc"), index("hello", "o") }' 2>&1)"
chk dropbear "Dropbear v20" "$(dbclient -V 2>&1) $(dropbear -V 2>&1)"
chk uncrustify "Uncrustify-0" "$(uncrustify --version 2>&1)"
mkdir cc; printf '12/27/2026 @ 10:00 -> 12/27/2026 @ 11:00 |a meeting\n' > cc/apts
chk calcurse "a meeting" "$(calcurse -D cc -q -a -d 12/27/2026 2>&1)"
# Berlin in July is two hours before UTC; the libc does not know the name.
mkdir cz; printf 'BEGIN:VCALENDAR\nVERSION:2.0\nBEGIN:VEVENT\nDTSTART;TZID=Europe/Berlin:20270701T120000\nDURATION:PT1H\nSUMMARY:a zone\nEND:VEVENT\nEND:VCALENDAR\n' > z.ics
TZ=UTC0 calcurse -D cz -q -i z.ics > /dev/null 2>&1
chk calcurse-zone "07/01/2027 @ 10:00" "$(cat cz/apts)"
chk siege "SIEGE 4" "$(siege -V 2>&1 | grep SIEGE)"
echo "$n checks, $bad failed; scratch $V"
echo VERIFY-DONE
[ $bad = 0 ]
