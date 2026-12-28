#!/usr/bin/sh
# suite.sh <ragel> <directory of *.rl> <gcc> <g++>: the C and C++ tests of
# Ragel, as a table (-T0) and as code (-G2). test/runtests of the package
# needs bash, sed of GNU and compilers for six languages.
RAGEL=$1 CC=$3 CXX=$4
cd "$2" || exit 2
n=0 bad=0
for t in *.rl; do
  root=${t%.rl}
  [ "$(sed -n '/@IGNORE:/s/^.*: *//p' $t)" != yes ] || continue
  case $(sed -n '/@LANG:/s/^.*: *//p' $t | tr -d ' \r') in
    c) src=$root.c comp=$CC lang=-C flags="-pedantic -ansi -O2" ;;
    c++) src=$root.cpp comp=$CXX lang=-C flags="-pedantic -ansi -O2 -static-libstdc++ -static-libgcc" ;;
    *) continue ;;
  esac
  more=$(sed -n '/@CFLAGS:/s/^.*: *//p' $t)
  # The styles of code a test is meant for, if it names them (xml.rl as -G2 is
  # one function that keeps the compiler busy for more than six minutes).
  allow=$(sed -n '/@ALLOW_GENFLAGS:/s/^.*: *//p' $t)
  for gen in -T0 -G2; do
    case " ${allow:--T0 -G2} " in *" $gen "*) ;; *) continue ;; esac
    n=$((n + 1))
    ok=no
    $RAGEL $lang $gen -o $src $t > $root.err 2>&1 && $comp $flags $more -o $root.bin $src >> $root.err 2>&1 && {
      ./$root.bin > $root.got 2>> $root.err
      sed -e '1,/_____OUTPUT_____/d' -e '$d' $t > $root.want
      cmp -s $root.want $root.got && ok=yes
    }
    [ $ok = yes ] || { bad=$((bad + 1)); echo "differs: $t $gen"; tail -n 3 $root.err; }
  done
done
echo "suite.sh: $n tests, $bad differ"
[ $n -gt 0 ] && [ $bad = 0 ]
