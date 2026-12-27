#!/usr/bin/sh
# check.sh <dash> <empty directory>: what a POSIX shell has to do, one line of
# script per check, with the answer it must give. dash has no test suite of
# its own. Leaves the directory empty. HP-UX and Linux.
X=$1 T=$2
n=0 bad=0
mkdir "$T/w"
# t <what> <script> <answer>: standard output and the exit status.
t() {
  n=$((n + 1))
  rc=0
  got=$(cd "$T/w" && "$X" -c "$2" 2> "$T/err") || rc=$?
  if [ "$got|$rc" != "$3" ]; then
    echo "differs: $1: got [$got|$rc], want [$3]"
    sed -n 1,3p "$T/err"
    bad=$((bad + 1))
  fi
}
t "a word" 'echo one' 'one|0'
t "exit status" 'exit 7' '|7'
t "quotes" 'a="x  y"; echo $a "$a" '\''$a'\''' 'x y x  y $a|0'
t "default" 'echo ${u-d} ${u:=e} $u ${u:+f}' 'd e e f|0'
t "unset variable is an error" 'echo ${u?gone}; echo no' '|2'
t "length and cutting" 'v=/usr/local/bin; echo ${#v} ${v##*/} ${v%/*} ${v#/usr}' '14 bin /usr/local /local/bin|0'
t "arithmetic in 64 bits" 'echo $((4294967296 * 2 + 1)) $((0x10 + 010)) $((-7 / 2)) $((1 << 40))' '8589934593 24 -3 1099511627776|0'
t "arithmetic with a variable" 'i=5; i=$((i * i)); echo $i $((i > 24 && i < 26 ? 1 : 0))' '25 1|0'
t "assignment in arithmetic" ': $((x = 3)); echo $((x += 4)) $x' '7 7|0'
t "command in a command" 'echo $(echo $(echo in)) `echo old`' 'in old|0'
t "a for loop" 'for i in a b c; do [ $i = b ] && continue; echo $i; done' 'a
c|0'
t "a while loop" 'i=0; while :; do i=$((i + 1)); [ $i -lt 5 ] || break; done; echo $i' '5|0'
t "case" 'case foo.tar.gz in *.zip) echo z;; *.tar.*|*.tgz) echo t;; esac' 't|0'
t "case, a bracket" 'case b in [!a-c]) echo out;; [a-c]) echo in;; esac' 'in|0'
t "a function and local" 'f() { local a=in; echo $a $1; return 3; }; a=out; f x; echo $? $a' 'in x
3 out|0'
t "arguments" 'set -- a "b c" d; echo $# "$2"; shift; echo "$@"; for i; do echo "<$i>"; done' '3 b c
b c d
<b c>
<d>|0'
t "getopts" 'set -- -a -b val rest; while getopts ab: o; do echo $o $OPTARG; done; shift $((OPTIND - 1)); echo $1' 'a
b val
rest|0'
t "a here-document" 'v=1; cat << E
a $v $((v + 1))
E
cat << "E"
b $v
E' 'a 1 2
b $v|0'
t "a long here-document" 'cat << E | wc -c | tr -d " "
$(i=0; while [ $i -lt 3000 ]; do echo 0123456789; i=$((i + 1)); done)
E' '33000|0'
t "a pipeline" 'printf "b\na\n" | sort | tr -d "\n"; echo; false | true; echo $?' 'ab
0|0'
t "files and descriptors" 'echo 1 > f; echo 2 >> f; exec 3< f; read a <&3; read b <&3; exec 3<&-; echo $a$b; rm -f f' '12|0'
t "standard error" '{ echo o; echo e >&2; } 2>&1 | sort | tr -d "\n"' 'eo|0'
t "set -C" 'set -C; echo 1 > f; (echo 2 > f) 2> /dev/null; echo $?; cat f; rm -f f' '2
1|0'
t "names of files" '> b.c; > a.c; > a.h; echo *.c [!a]*.c ?.h *.none; rm -f a.c b.c a.h' 'a.c b.c b.c a.h *.none|0'
t "names of directories" 'mkdir d e; > f; > d/x; echo */; echo */x; rm -f f d/x; rmdir d e' 'd/ e/
d/x|0'
t "a link to a directory" 'mkdir d; ln -s d l; ln -s none m; echo */; echo ?; rm -f l m; rmdir d' 'd/ l/
d l m|0'
t "a file that starts with a dot" '> .x; > y; echo *; echo .[!.]*; rm -f .x y' 'y
.x|0'
t "a trap at the end" 'trap "echo bye" EXIT; echo hi; exit 4' 'hi
bye|4'
t "a trap for a signal" 'trap "echo got" TERM; kill -TERM $$; echo after' 'got
after|0'
t "a background job" '(exit 5) & wait $!; echo $?' '5|0'
t "a job ended by a signal" 'sleep 20 & kill $!; wait $!; echo $?' '143|0'
t "set -e" 'set -e; false; echo no' '|1'
t "set -e and ||" 'set -e; false || echo yes; ! true; echo on' 'yes
on|0'
t "set -u" 'set -u; echo $nothere; echo no' '|2'
t "a subshell keeps its variables" 'a=1; (a=2; echo $a); echo $a' '2
1|0'
t "a variable for one command" 'A=5 sh -c "echo \$A"; echo "[$A]"' '5
[]|0'
t "eval and IFS" 'IFS=:; v=a:b::c; set -- $v; echo $#; eval "x=\$2"; echo $x' '4
b|0'
t "read" 'printf "one two three\\\\x\n" | { read a b; echo "$a,$b"; }' 'one,two threex|0'
t "read -r" 'printf "a\\\\tb\n" | { read -r a; printf "%s\n" "$a"; }' 'a\tb|0'
t "printf" 'printf "%s %05d %x %o %c|%-4s|%.2f\n" s 42 255 8 xyz ab 1.005' 's 00042 ff 10 x|ab  |1.00|0'
t "printf with a large number" 'printf "%d %u\n" 4294967297 5000000000' '4294967297 5000000000|0'
t "test" '[ 5 -gt 3 ] && [ ! a = b ] && [ -d / ] && [ -z "" ] && [ 4294967297 -gt 1 ] && echo ok' 'ok|0'
t "test, newer files" '> old; touch -t 202001010000 old; > new; [ new -nt old ] && [ old -ot new ] && echo ok; rm -f old new' 'ok|0'
t "a command that is not there" 'nosuchcommand 2> /dev/null; echo $?' '127|0'
t "a file that may not run" 'echo x > f; ./f 2> /dev/null; echo $?; rm -f f' '126|0'
t "command -v" 'command -v cd; command -v nosuch; echo $?' 'cd
127|0'
t "an alias" 'alias e="echo aliased"
e now' 'aliased now|0'
t "cd and pwd" 'mkdir d; cd d; case $(pwd) in */d) echo ok;; esac; cd ..; rmdir d' 'ok|0'
t "umask" 'umask 027; umask; > f; ls -l f | cut -c1-10; rm -f f' '0027
-rw-r-----|0'
t "LINENO" 'echo $LINENO
echo $LINENO' '1
2|0'
rm -f "${T:?}/err"
rmdir "$T/w"
echo "$n checks, $bad failed"
[ "$bad" = 0 ]
