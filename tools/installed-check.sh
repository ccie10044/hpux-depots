#!/usr/bin/sh
# Use each depot that was swinstalled on 2026-12-24 once from its installed
# path: every program is started through its link in /usr/local/bin, and each
# check has one known answer. A version line alone proves little, so most
# checks give the program something to do. readline has no program: its check
# compiles and links one against /opt/readline with /opt/gcc95.
#   sh installed-check.sh
# Run as root on ama-hpux00. It reads and writes only a scratch directory of
# its own under /build/tmp, opens no network connection, and removes nothing:
# the directory is left in place and named in the last line but one.
# Prints "ok" or "FAIL" for each check, then the counts. The exit status is 1
# when a check failed.
PATH=/usr/local/bin:/usr/bin:/usr/sbin:/sbin
export PATH
V=/build/tmp/install-verify.$$
mkdir -p $V && cd $V || exit 1
HOME=$V
export HOME
ulimit -c 0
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
echo "$n checks, $bad failed; scratch $V"
echo VERIFY-DONE
[ $bad = 0 ]
