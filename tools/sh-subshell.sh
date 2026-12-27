#!/bin/sh
# List the ( ... ) commands of shell scripts whose failure HP-UX sh does not
# act on.  Under "set -e", /usr/bin/sh, /sbin/sh and ksh on 11.11 go on after
# a parenthesized command that ended with a failure; dash and bash stop.  A
# recipe check written "(cd dir && program ...)" therefore checked nothing on
# the build host: on 2026-12-24 perl's link-flag gate printed its complaint
# and the build ran on for 35 minutes.
#
#   sh-subshell.sh file...      exit 1 when a line is listed
#
# Two forms stop on HP-UX sh, dash and bash alike:
#   ( a && b ) || exit 1        for one && chain
#   ( ...lines... )             for a block that relies on "set -e" inside;
#   [ $? = 0 ]                  "|| exit" would turn "set -e" off in there
# A ")" followed by "|" is a pipeline, whose status is its last command's.
# Text in quotes and in here-documents is skipped.
#
# It also lists an EXIT trap that can end before it has written the build's
# status.  Under "set -e" HP-UX sh ends a trap at its first failing command
# and exits 1: on 2026-12-24 nano's trap stopped a tmux server that was not
# running, and the failed build left no status file.  The form that is safe:
#   trap 'rc=$?; echo BUILD_FAIL:$rc > status; rm -f file; command || true' EXIT
# In a trap $? is the status of the last command, not the number given to
# exit: after "echo text; exit 1" a trap that ends in "exit $rc" makes it 0.  On
# 2026-12-27 the check of dash at a terminal failed that way and the build
# passed.  The form that is safe, with ST=0 as the last line of the script:
#   ST=1; trap 'command; exit $ST' EXIT

[ $# -gt 0 ] || { echo "usage: $0 file..." >&2; exit 2; }
awk '
# Walk one line of shell text.  SQ and DQ carry an open quote over to the next
# line.  With want = 1, return the column of the ")" that closes a "(" in
# column 1, or 0 when it is not on this line.
function walk(line, want,    i, c, n, depth) {
	n = length(line)
	depth = 0
	for (i = 1; i <= n; i++) {
		c = substr(line, i, 1)
		if (SQ) { if (c == "\047") SQ = 0; continue }
		if (c == "\\") { i++; continue }
		if (DQ) { if (c == "\"") DQ = 0; continue }
		if (c == "\047") SQ = 1
		else if (c == "\"") DQ = 1
		else if (c == "#" && (i == 1 || substr(line, i - 1, 1) ~ /[ \t;(]/)) break
		else if (c == "(") depth++
		else if (c == ")") { depth--; if (want && depth == 0) return i }
	}
	return 0
}
# What follows the closing ")": 1 when the status is acted on there.
function guarded(rest) {
	gsub(/[0-9]*>+[ \t]*[^ \t|&;]+|2>&1/, "", rest)
	gsub(/^[ \t]+/, "", rest)
	if (rest ~ /^\|\|/) return 1
	if (rest ~ /^\|/) return 1
	if (rest ~ /^&[^&]|^&$/) return 1
	return 0
}
function report(n, text) {
	printf "%s:%d: %s\n", FILENAME, n, text
	bad = 1
}
# The body of a one-line EXIT trap: nothing but "rc=$?" may come before the
# command that writes the status, and what comes after has to be "rm -f",
# "exit", or end in "|| true".
function trapcheck(body,    n, i, part, c, wrote) {
	n = split(body, part, ";")
	wrote = 0
	for (i = 1; i <= n; i++) {
		c = part[i]
		gsub(/^[ \t]+|[ \t]+$/, "", c)
		if (c == "") continue
		if (!wrote) {
			if (c ~ /status/) { wrote = 1; continue }
			if (c ~ /^[A-Za-z_][A-Za-z0-9_]*=\$\?$/) continue
			report(FNR, "EXIT trap runs \"" c "\" before it writes the status")
			return
		}
		if (c ~ /^rm -f / || c ~ /^exit( |$)/ || c ~ /\|\|[ \t]*(true|:)$/) continue
		report(FNR, "EXIT trap: \"" c "\" can fail and end the trap")
	}
}
FNR == 1 { SQ = DQ = 0; here = ""; pend = 0; open = 0 }
{
	line = $0
	if (here != "") {
		t = line
		if (strip) sub(/^\t+/, "", t)
		if (t == here) here = ""
		next
	}
	incode = !(SQ || DQ)
	t = line
	sub(/^[ \t]+/, "", t)
	ind = length(line) - length(t)
	iscomment = (incode && t ~ /^#/)
	if (incode && !iscomment && t ~ /^trap \047.*rc=\$\?.*exit[ \t]+"?\$\{?rc.*\047[ \t]+(EXIT|0)[ \t]*$/)
		report(FNR, "EXIT trap ends with the status of the last command, not that of exit")
	if (incode && !iscomment && t ~ /^trap \047.*status.*\047[ \t]+(EXIT|0)[ \t]*$/) {
		u = t
		sub(/^trap \047/, "", u)
		sub(/\047[ \t]+(EXIT|0)[ \t]*$/, "", u)
		trapcheck(u)
	}
	if (incode && !iscomment && t != "") {
		# The line after a closed block: a test or a copy of $? guards it.
		if (pend) {
			if (t !~ /^(\[|test)[ \t]+"?\$\?"?[ \t]|^[A-Za-z_][A-Za-z0-9_]*=\$\?/) report(pendline, pendtext)
			pend = 0
		}
		if (open == 1) {
			if (t ~ /^\)/ && ind == openind) {
				open = 0
				if (!guarded(substr(t, 2))) { pend = 1; pendline = openline; pendtext = "( ... ) block ending in line " FNR }
			}
		} else if (open == 2) {
			carry = carry " " t
			save_sq = SQ; save_dq = DQ; SQ = DQ = 0
			p = walk(carry, 1)
			SQ = save_sq; DQ = save_dq
			if (p) {
				open = 0
				if (!guarded(substr(carry, p + 1))) { pend = 1; pendline = openline; pendtext = opentext }
			}
		} else if (t ~ /^\(/ && t !~ /^\(\(/) {
			if (t ~ /^\([ \t]*$/) {
				open = 1; openind = ind; openline = FNR
			} else {
				save_sq = SQ; save_dq = DQ
				p = walk(t, 1)
				SQ = save_sq; DQ = save_dq
				if (p) {
					if (!guarded(substr(t, p + 1))) { pend = 1; pendline = FNR; pendtext = t }
				} else {
					open = 2; carry = t; openline = FNR; opentext = t
				}
			}
		} else {
			# A subshell that is not the first thing on its line.
			u = t
			gsub(/\047[^\047]*\047/, "", u)
			gsub(/"[^"]*"/, "", u)
			if (match(u, /(^|[ \t;])(do|then|else)[ \t]+\([^(]|[;{][ \t]*\([^(]|(&&|\|\|)[ \t]*\([^(]/)) {
				u = substr(u, RSTART, length(u))
				u = substr(u, index(u, "("))
				save_sq = SQ; save_dq = DQ
				p = walk(u, 1)
				SQ = save_sq; DQ = save_dq
				if (!p || !guarded(substr(u, p + 1))) report(FNR, t)
			}
		}
	}
	if (!iscomment) {
		walk(line, 0)
		# A here-document starts after this line.
		if (!(SQ || DQ) && match(line, /<<-?[ \t]*[\047"\\]?[A-Za-z_][A-Za-z0-9_]*/)) {
			h = substr(line, RSTART, RLENGTH)
			strip = (h ~ /^<<-/)
			sub(/^<<-?[ \t]*[\047"\\]?/, "", h)
			here = h
		}
	}
}
END {
	if (pend) report(pendline, pendtext)
	exit bad
}
' "$@"
