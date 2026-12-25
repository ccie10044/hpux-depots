#!/usr/bin/sh
# Tests for llmc against mock.pl on 127.0.0.1. No gateway is called.
#   test.sh /path/to/llmc [/path/to/perl]
# Prints one line a test; the exit status is 1 when one failed.
LLMC=$1
PERL=${2:-/opt/perl/bin/perl}
HERE=`dirname "$0"`
MOCK=$HERE/mock.pl
[ -f "$MOCK" ] || MOCK=$HERE/llmc-mock.pl	# its name on the staging share
[ -f "$LLMC" ] || { echo "usage: test.sh /path/to/llmc [/path/to/perl]" >&2; exit 2; }
LC_ALL=C; export LC_ALL
T=${TMPDIR:-/var/tmp}/llmc-test.$$
mkdir -m 700 "$T" || exit 1
mkdir "$T/home"
HOME=$T/home; export HOME
LLMC_CONF=/dev/null; export LLMC_CONF
LLMC_429_WAIT=1; export LLMC_429_WAIT
unset LLMC_MODEL LLMC_API_KEY LLMC_CACERT LLMC_CACHE
fails=0
n=0
mockpid=

# Starts a mock with an empty directory $M and a fresh model cache.
mock() {
	[ -z "$mockpid" ] || { kill $mockpid 2>/dev/null; wait $mockpid 2>/dev/null; }
	n=`expr $n + 1`
	M=$T/m$n
	mkdir "$M"
	rm -f "$T"/home/.llmc/models-*.json
	"$PERL" "$MOCK" "$M" &
	mockpid=$!
	i=0
	while [ ! -f "$M/port" ]; do
		i=`expr $i + 1`
		[ $i -lt 100 ] || { echo "the mock did not start"; exit 1; }
		"$PERL" -e 'select(undef, undef, undef, 0.1)'
	done
	LLMC_BASE_URL=http://127.0.0.1:`cat "$M/port"`/v1; export LLMC_BASE_URL
}
# Runs llmc with the settings in $E and standard input from $IN; both are then
# set back. A setting written in front of a shell function would stay set in
# HP's sh. The alarm ends an llmc that hangs, so that the tests go on.
E=
IN=/dev/null
ALARM='alarm 120; exec @ARGV; exit 127'
run() {
	env $E "$PERL" -e "$ALARM" "$PERL" "$LLMC" "$@" < "$IN" > "$M/out" 2> "$M/err"
	rc=$?; E=; IN=/dev/null
}
ok() { echo "ok $n - $1"; }
bad() {
	echo "NOT OK $n - $1"
	sed 's/^/    out: /' "$M/out" | head -5
	sed 's/^/    err: /' "$M/err" | head -5
	fails=`expr $fails + 1`
}
# check DESCRIPTION CONDITION...: the conditions are shell commands
check() {
	d=$1; shift
	if eval "$@"; then ok "$d"; else bad "$d"; fi
}
models() {	# models FILE ID...
	f=$1; shift
	{ echo "200 OK"; echo "Content-Type: application/json"; echo
	  printf '{"object":"list","data":['
	  sep=
	  for id in "$@"; do printf '%s{"id":"%s","object":"model"}' "$sep" "$id"; sep=,; done
	  echo ']}'; } > "$f"
}
answer() {	# answer FILE TEXT
	{ echo "200 OK"; echo "Content-Type: application/json"; echo
	  printf '{"choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"%s"}}],"usage":{"prompt_tokens":11,"completion_tokens":7}}\n' "$2"; } > "$1"
}
status() {	# status FILE "CODE TEXT" BODY [HEADER]
	{ echo "$2"; echo "Content-Type: application/json"; [ -z "$4" ] || echo "$4"; echo; echo "$3"; } > "$1"
}
# The Nth request of a kind: prints its file name.
req() {	# req KIND N
	"$PERL" -e '
		my ($dir, $kind, $want) = @ARGV; my $k = 0;
		my %re = (models => qr{/models$}, pool => qr{/pool\.json$}, chat => qr{/chat/completions$});
		for (my $i = 1; -e "$dir/req.$i"; $i++) {
			open my $h, "<", "$dir/req.$i" or next; my $t = <$h>; my $l = <$h>; close $h;
			my ($p) = $l =~ m{^\S+ (\S+)};
			next unless $p =~ $re{$kind};
			if (++$k == $want) { print "$dir/req.$i\n"; exit 0 }
		}
		exit 1' "$M" "$1" "$2"
}
count() {
	i=0
	while :; do
		j=`expr $i + 1`
		req "$1" $j > /dev/null || break
		i=$j
	done
	echo $i
}
# Seconds between the arrival of two requests of a kind, as an integer of tenths.
gap() {	# gap KIND N1 N2
	"$PERL" -e 'my @t = map { open my $h, "<", $_ or die; my $t = <$h>; $t } @ARGV; printf "%d\n", ($t[1] - $t[0]) * 10' \
		`req "$1" "$2"` `req "$1" "$3"`
}
body_has() { grep -F -e "$2" "`req chat $1`" > /dev/null; }
# The request is valid JSON, and its text has lost what clean() takes out.
clean_req() {
	"$PERL" -MJSON::PP -e '
		open my $h, "<", $ARGV[0] or die; local $/; my $r = <$h>; $r =~ s/^.*?\n\n//s;
		my $c = JSON::PP->new->utf8->decode($r)->{messages}[-1]{content};
		exit($c =~ /red and/ && $c !~ /\e/ && $c !~ /\0/ && $c =~ /caf\x{fffd}/ && $c !~ /\r/ ? 0 : 1)' "$1"
}

# 1
mock; models "$M/models.default" test-7b bge-large; answer "$M/chat.default" "hello from the model"
E="LLMC_MODEL=test-7b"; run ask What is this
check "ask prints the answer" '[ $rc = 0 ] && [ "`cat $M/out`" = "hello from the model" ] && body_has 1 "\"model\":\"test-7b\"" && body_has 1 "What is this" && body_has 1 "\"temperature\":0"'

# 2
mock; models "$M/models.default" test-7b; answer "$M/chat.default" "after the wait"
status "$M/chat.1" "429 Too Many Requests" '{"error":{"message":"rate limit"}}' "Retry-After: 2"
E="LLMC_MODEL=test-7b"; run ask hi
check "429 with Retry-After: 2 waits 2 s and then answers" '[ $rc = 0 ] && [ "`cat $M/out`" = "after the wait" ] && [ `gap chat 1 2` -ge 20 ] && grep "429 from the gateway" $M/err > /dev/null'

# 3
mock; models "$M/models.default" test-7b; answer "$M/chat.default" "after the date"
# In its own line: HP's sh ends a quoted string at a quote inside backticks.
when=`"$PERL" -MPOSIX -e 'print POSIX::strftime("%a, %d %b %Y %H:%M:%S GMT", gmtime(time + 4))'`
status "$M/chat.1" "429 Too Many Requests" '{}' "Retry-After: $when"
E="LLMC_MODEL=test-7b"; run ask hi
check "429 with a date in Retry-After waits until then" '[ $rc = 0 ] && [ "`cat $M/out`" = "after the date" ] && [ `gap chat 1 2` -ge 28 ] && grep "^Retry-After: [A-Z][a-z][a-z], [0-9]" $M/chat.1 > /dev/null'

# 4
mock; models "$M/models.default" test-7b; answer "$M/chat.default" "after the default"
status "$M/chat.1" "429 Too Many Requests" '{}'
# 3 s, because the 0 to 2 s that llmc adds to every wait must not pass for it.
E="LLMC_MODEL=test-7b LLMC_429_WAIT=3"; run ask hi
check "429 without Retry-After waits the default time" '[ $rc = 0 ] && [ `gap chat 1 2` -ge 30 ]'

# 5
mock; models "$M/models.default" test-7b
status "$M/chat.default" "429 Too Many Requests" '{}' "Retry-After: 0"
E="LLMC_MODEL=test-7b LLMC_429_RETRIES=2"; run ask hi
check "429 every time stops after the given number of waits" '[ $rc = 1 ] && [ `count chat` = 3 ] && grep "still answers 429 after 2 waits" $M/err > /dev/null'

# 6
mock; models "$M/models.default" test-7b; answer "$M/chat.default" "through at last"
for i in 1 3 5; do status "$M/chat.$i" "429 Too Many Requests" '{}' "Retry-After: 0"; done
for i in 2 4; do status "$M/chat.$i" "500 Internal Server Error" '{"error":{"message":"boom"}}'; done
E="LLMC_MODEL=test-7b LLMC_ERR_RETRIES=2"; run ask hi
check "three 429s do not use up the two tries a 5xx gets" '[ $rc = 0 ] && [ "`cat $M/out`" = "through at last" ] && [ `count chat` = 6 ]'

# 7
mock; models "$M/models.default" test-7b
status "$M/chat.default" "503 Service Unavailable" '{"error":{"message":"down"}}'
E="LLMC_MODEL=test-7b LLMC_ERR_RETRIES=1"; run ask hi
check "5xx every time stops after the given number of tries" '[ $rc = 1 ] && [ `count chat` = 2 ] && grep "HTTP 503" $M/err > /dev/null'

# 8
mock; models "$M/models.1" old-7b bge-large; models "$M/models.default" tiny-1b big-32b other-8b bge-large
status "$M/chat.1" "404 Not Found" '{"error":{"message":"The model `old-7b` does not exist.","type":"NotFoundError"}}'
answer "$M/chat.default" "from the other model"
E="LLMC_MODEL=old-7b"; run ask hi
check "a model that is gone (404) is replaced by the next size up" '[ $rc = 0 ] && [ "`cat $M/out`" = "from the other model" ] && body_has 2 "\"model\":\"other-8b\"" && grep "model old-7b (7B) is not served; using other-8b (8B)" $M/err > /dev/null && [ `count models` = 2 ]'

# 9
mock; models "$M/models.1" old-7b; models "$M/models.default" other-8b
status "$M/chat.1" "401 Unauthorized" '{"error":{"message":"key not allowed to access model. Tried to access old-7b","type":"key_model_access_denied","param":"model","code":"401"}}'
answer "$M/chat.default" "from the other model"
E="LLMC_MODEL=old-7b"; run ask hi
check "LiteLLM 401 key_model_access_denied is a model that is gone" '[ $rc = 0 ] && body_has 2 "\"model\":\"other-8b\""'

# 10
mock; models "$M/models.default" test-7b other-8b
status "$M/chat.default" "401 Unauthorized" '{"error":{"message":"Authentication Error, invalid key","type":"auth_error","code":"401"}}'
E="LLMC_MODEL=test-7b"; run ask hi
check "a refused key stops at once: no other model, no second try" '[ $rc = 1 ] && [ `count chat` = 1 ] && [ `count models` = 1 ] && grep "refused the key (HTTP 401)" $M/err > /dev/null'

# 11
mock; models "$M/models.default" old-7b
status "$M/chat.default" "404 Not Found" '{"error":{"message":"The model `old-7b` does not exist."}}'
E="LLMC_MODEL=old-7b"; run ask hi
check "a 404 for a model the new list still has is an error, not a change" '[ $rc = 1 ] && [ `count chat` = 1 ] && grep "HTTP 404" $M/err > /dev/null'

# 12
mock; models "$M/models.default" llama-70b qwen-7b llama-32b qwen-32b bge-large; answer "$M/chat.default" "x"
E="LLMC_MODEL=qwen3-30b-a3b"; run ask hi
check "a model missing from the list: closest size at or above, same family first" '[ $rc = 0 ] && body_has 1 "\"model\":\"qwen-32b\"" && grep "model qwen3-30b-a3b (30B) is not served; using qwen-32b (32B)" $M/err > /dev/null'

# 13
mock; models "$M/models.default" a-7b embed-900b b-70b; answer "$M/chat.default" "x"
E="LLMC_MODEL=huge-500b"; run ask hi
check "no model that large: the largest chat model, never an embedding model" '[ $rc = 0 ] && body_has 1 "\"model\":\"b-70b\""'

# 14
mock; models "$M/models.default" small-600m zeta-9b pool-chat bge-large; answer "$M/chat.default" "x"
status "$M/pool.default" "200 OK" '{"workers":{"chat":{"model":"pool-chat","ready":1},"embed":{"model":"bge-large","ready":1}}}'
run ask hi
check "no model configured: the chat model of the pool page" '[ $rc = 0 ] && body_has 1 "\"model\":\"pool-chat\""'

# 15
mock; models "$M/models.default" test-7b
answer "$M/chat.default" 'ld: undefined symbol: bar\nmake: *** [Makefile:9: foo.o] Error 1\n- make: [all] Error 2\nThe file nothere.c is missing.'
printf 'cc -c foo.c\nfoo.c line 3\nld: undefined   symbol: bar\nmake: *** [all] Error 2\n' > "$M/in"
E="LLMC_MODEL=test-7b"; run digest -q "What failed?" "$M/in"
{ echo '| ld: undefined symbol: bar'
  echo 'make: *** [Makefile:9: foo.o] Error 1'
  echo '| make: *** [all] Error 2'
  echo 'The file nothere.c is missing.'
  echo '[llmc: 2 of 4 lines are lines of the input, printed from the input; they start with "| ". The other lines are the model'"'"'s words; of their names and numbers, 2 were looked for and 2 are NOT in the input: foo.o, nothere.c.]'
} > "$M/want"
check "digest marks the lines that are in the input, and names what is not" '[ $rc = 0 ] && cmp -s "$M/out" "$M/want" && body_has 1 "What failed?" && body_has 1 "cc -c foo.c"'

# 16
mock; models "$M/models.default" test-7b
status "$M/pool.default" "200 OK" '{"workers":{"chat":{"model":"test-7b","ready":1,"max_model_len":1500}}}'
answer "$M/chat.1" "note one"; answer "$M/chat.2" "NONE"; answer "$M/chat.3" "note three"; answer "$M/chat.default" "merged answer"
"$PERL" -e 'for my $i (1 .. 120) { printf "line %04d of the input, padded out to forty chars\n", $i }' > "$M/in"
E="LLMC_MODEL=test-7b"; run digest -t 100 "$M/in"
check "a long input is read in parts and the notes are merged" '[ $rc = 0 ] && [ "`head -1 $M/out`" = "merged answer" ] && [ `count chat` = 4 ] && body_has 1 "line 0001" && body_has 3 "line 0120" && body_has 4 "note one" && body_has 4 "note three" && ! body_has 4 "NONE"'

# 17
mock; models "$M/models.default" test-7b; answer "$M/chat.default" "part answer"
status "$M/chat.1" "400 Bad Request" '{"error":{"message":"litellm.ContextWindowExceededError: This model'"'"'s maximum context length is 1400 tokens. However, your prompt contains at least 1401 input tokens"}}'
answer "$M/chat.5" "merged after the split"
"$PERL" -e 'for my $i (1 .. 120) { printf "line %04d of the input, padded out to forty chars\n", $i }' > "$M/in"
E="LLMC_MODEL=test-7b"; run digest -t 100 "$M/in"
check "an input too long for the model is cut down to the size the error names" '[ $rc = 0 ] && [ "`head -1 $M/out`" = "merged after the split" ] && [ `count chat` = 5 ]'

# 18
mock; models "$M/models.default" test-7b; answer "$M/chat.default" "fine"
"$PERL" -e 'print "caf\xe9 \xff bad bytes\n\e[31mred\e[0m and \0 nul\r\nlast\n"' > "$M/in"
E="LLMC_MODEL=test-7b"; run digest "$M/in"
check "bytes that are not UTF-8, colour sequences and NULs still make a valid request" '[ $rc = 0 ] && clean_req "`req chat 1`"'

# 19
mock; models "$M/models.default" test-7b; answer "$M/chat.default" "with a key"
E="LLMC_MODEL=test-7b LLMC_API_KEY=k-test-123"; run ask hi
check "a key is sent as a bearer token" '[ $rc = 0 ] && grep "^Authorization: Bearer k-test-123" "`req chat 1`" > /dev/null'

# 20
mock; models "$M/models.default" test-7b bge-large
status "$M/pool.default" "200 OK" '{"workers":{"chat":{"model":"test-7b","ready":1,"max_model_len":32768}}}'
run models
check "models lists what is served and marks the one in use" '[ $rc = 0 ] && grep "^\* test-7b  *chat  *7B  *context 32768" $M/out > /dev/null && grep "^  bge-large  *other" $M/out > /dev/null'

# 21
mock; models "$M/models.default" test-7b; answer "$M/chat.default" "x"
printf 'max_input_kb = 1\n' > "$M/conf"
"$PERL" -e 'print "x" x 79, "\n" for 1 .. 30' > "$M/in"
E="LLMC_CONF=$M/conf LLMC_MODEL=test-7b"; run digest "$M/in"
check "an input above max_input_kb is refused before any request" '[ $rc = 1 ] && [ `count chat` = 0 ] && grep "longer than 1 KB" $M/err > /dev/null'

# 22
mock
E="LLMC_BASE_URL="; run ask hi
r1=$rc; e1=`cat $M/err`
run frobnicate
check "no gateway address is an error, and an unknown command is a usage error" '[ $r1 = 1 ] && [ $rc = 2 ] && echo "$e1" | grep "no base_url" > /dev/null'

# 23
mock; models "$M/models.default" test-7b; answer "$M/chat.default" "did not wait"
mkfifo "$M/fifo"
env LLMC_MODEL=test-7b "$PERL" -e 'alarm 30; exec @ARGV; exit 127' "$PERL" "$LLMC" ask hi <> "$M/fifo" > "$M/out" 2> "$M/err"; rc=$?
check "ask with words does not wait for a standard input that never ends" '[ $rc = 0 ] && [ "`cat $M/out`" = "did not wait" ]'

# 24
mock; models "$M/models.default" test-7b; answer "$M/chat.default" "read it"
echo "a question from a pipe" > "$M/in"
E="LLMC_MODEL=test-7b"; IN=$M/in; run ask
check "ask without words reads the question from standard input" '[ $rc = 0 ] && [ "`cat $M/out`" = "read it" ] && body_has 1 "a question from a pipe"'

# 25
mock; models "$M/models.default" test-7b; answer "$M/chat.default" "with the key file"
echo 'header = "Authorization: Bearer k-file-456"' > "$M/key.conf"
E="LLMC_MODEL=test-7b LLMC_KEY_FILE=$M/key.conf"; run ask hi
check "a key file is handed to curl, which sends the key" '[ $rc = 0 ] && grep "^Authorization: Bearer k-file-456" "`req chat 1`" > /dev/null && grep "^Authorization: Bearer k-file-456" "`req models 1`" > /dev/null'

# 26
mock; models "$M/models.default" test-7b
answer "$M/chat.default" "<think>the plan, step by step</think>The answer."
E="LLMC_MODEL=test-7b"; run ask hi
check "the think block of a reasoning model is not printed" '[ $rc = 0 ] && [ "`cat $M/out`" = "The answer." ]'

# 27
mock; models "$M/models.default" test-7b; answer "$M/chat.default" "two files"
echo "first file" > "$M/in"; echo "second file" > "$M/in2"
E="LLMC_MODEL=test-7b"; run digest "$M/in" "$M/in2"
check "more than one file: each is named in the input" '[ $rc = 0 ] && body_has 1 "==> $M/in <==" && body_has 1 "==> $M/in2 <==" && body_has 1 "second file"'

# 28
mock; models "$M/models.default" test-7b
answer "$M/chat.1" "note one"; answer "$M/chat.2" "note two"; answer "$M/chat.3" "note three"; answer "$M/chat.default" "merged by context"
printf 'context = 1500\n' > "$M/conf"
"$PERL" -e 'for my $i (1 .. 120) { printf "line %04d of the input, padded out to forty chars\n", $i }' > "$M/in"
E="LLMC_CONF=$M/conf LLMC_MODEL=test-7b"; run digest -t 100 "$M/in"
check "the context named in the configuration sets the size of a part" '[ $rc = 0 ] && [ "`head -1 $M/out`" = "merged by context" ] && [ `count chat` = 4 ]'

# 29
mock; models "$M/models.default" test-7b; answer "$M/chat.default" "no curlrc"
echo 'proxy = "http://127.0.0.1:1"' > "$HOME/.curlrc"
E="LLMC_MODEL=test-7b LLMC_ERR_RETRIES=0"; run ask hi
rm -f "$HOME/.curlrc"
check "a .curlrc in the home directory is not read" '[ $rc = 0 ] && [ "`cat $M/out`" = "no curlrc" ]'

# 30
mock; models "$M/models.default" test-7b; answer "$M/chat.default" "after the cap"
status "$M/chat.1" "429 Too Many Requests" '{}' "Retry-After: 3600"
E="LLMC_MODEL=test-7b LLMC_429_CAP=2"; run ask hi
check "a Retry-After of an hour is cut to the longest wait" '[ $rc = 0 ] && [ "`cat $M/out`" = "after the cap" ] && [ `gap chat 1 2` -ge 20 ] && [ `gap chat 1 2` -lt 100 ]'

# 31
mock; models "$M/models.default" test-7b
answer "$M/chat.default" 'alpha line one\nalpha line one\nbeta line two\nalpha line one\ngamma line three'
printf 'alpha line one\nbeta line two\ngamma line three\n' > "$M/in"
E="LLMC_MODEL=test-7b"; run digest -n 2 "$M/in"
{ echo '| alpha line one'
  echo '| beta line two'
  echo '[llmc: 1 more lines of the answer are not shown; -n shows more.]'
  echo '[llmc: 2 of 2 lines are lines of the input, printed from the input; they start with "| ".]'
} > "$M/want"
check "a line that comes again is printed once, and -n is the most lines printed" '[ $rc = 0 ] && cmp -s "$M/out" "$M/want"'

# 32
mock; models "$M/models.default" test-7b
answer "$M/chat.default" 'TOTAL: 33\nFAIL: 1\nError 2\n\"PASS:  26\"'
printf '# TOTAL: 33\n# PASS:  26\n# XFAIL: 1\n# FAIL:  0\nmake[2]: *** [Makefile:1101: check-recursive] Error 2\n' > "$M/in"
E="LLMC_MODEL=test-7b"; run digest "$M/in"
{ echo '| # TOTAL: 33'
  echo 'FAIL: 1'
  echo 'Error 2'
  echo '| # PASS: 26'
  echo '[llmc: 2 of 4 lines are lines of the input, printed from the input; they start with "| ". The other lines are the model'"'"'s words.]'
} > "$M/want"
check "a line with a mark is a whole line of the input: not a part of a word, not a few words of a long line" '[ $rc = 0 ] && cmp -s "$M/out" "$M/want"'

# 33
mock; models "$M/models.default" test-7b
status "$M/pool.default" "200 OK" '{"workers":{"chat":{"model":"test-7b","ready":1,"max_model_len":1500}}}'
answer "$M/chat.1" "note one"; answer "$M/chat.default" "merged answer"
status "$M/chat.2" "200 OK" '{"choices":[{"index":0,"finish_reason":"length","message":{"role":"assistant","content":"","reasoning_content":"thinking about it"}}],"usage":{"prompt_tokens":11,"completion_tokens":100}}'
"$PERL" -e 'for my $i (1 .. 120) { printf "line %04d of the input, padded out to forty chars\n", $i }' > "$M/in"
E="LLMC_MODEL=test-7b"; run digest -t 100 "$M/in"
check "a part that the model gave no text for stops the digest: it is not read as nothing found" '[ $rc = 1 ] && [ ! -s "$M/out" ] && [ `count chat` = 2 ] && grep "no answer text" "$M/err" > /dev/null'

# 34
mock; models "$M/models.default" test-7b
status "$M/pool.default" "200 OK" '{"workers":{"chat":{"model":"test-7b","ready":1,"max_model_len":1500}}}'
answer "$M/chat.default" "NONE"
"$PERL" -e 'for my $i (1 .. 120) { printf "line %04d of the input, padded out to forty chars\n", $i }' > "$M/in"
E="LLMC_MODEL=test-7b"; run digest -t 100 "$M/in"
check "no part has a line for the question: one line says so" '[ $rc = 0 ] && [ `count chat` = 3 ] && [ "`cat $M/out`" = "[llmc: the model found no line of the input that answers the question.]" ]'

# 35
mock; models "$M/models.default" test-7b
status "$M/chat.default" "200 OK" '{"choices":[{"index":0,"finish_reason":"length","message":{"role":"assistant","content":"cc -c foo.c"}}],"usage":{"prompt_tokens":11,"completion_tokens":700}}'
printf 'cc -c foo.c\nld: undefined symbol: bar\n' > "$M/in"
E="LLMC_MODEL=test-7b"; run digest "$M/in"
{ echo '| cc -c foo.c'
  echo '[llmc: 1 of 1 lines are lines of the input, printed from the input; they start with "| ". Cut at max_tokens (700): 1 of the model'"'"'s 1 answers, so lines may be missing; -t raises it.]'
} > "$M/want"
check "an answer cut at max_tokens is named in the last line of the digest" '[ $rc = 0 ] && cmp -s "$M/out" "$M/want"'

kill $mockpid 2>/dev/null; wait $mockpid 2>/dev/null
if [ $fails = 0 ]; then
	# Only the files that this script and the mock made, by name.
	i=1
	while [ $i -le $n ]; do
		M=$T/m$i
		rm -f "$M/port" "$M/out" "$M/err" "$M/in" "$M/in2" "$M/want" "$M/conf" "$M/key.conf" "$M/fifo" "$M"/req.* "$M"/models.* "$M"/chat.* "$M"/pool.*
		rmdir "$M"
		i=`expr $i + 1`
	done
	rm -f "$T"/home/.llmc/models-*.json
	rmdir "$T/home/.llmc" "$T/home" "$T"
	echo "llmc: $n tests passed"
	exit 0
fi
echo "llmc: $fails of $n tests FAILED; the files are in $T"
exit 1
