# Checks of the staged tclsh 8.6 for the expect depot
# (recipes/expect/build.sh).
#
#   tclsh8.6 smoke.tcl <scratch dir>
#
# Every check prints one line, "PASS <name>" or "FAIL <name>: got [..],
# want [..]". The recipe counts the PASS lines and wants no FAIL line.
# "INFO" lines are for the reader of the build log and are not counted.
# Nothing here leaves the box: the only socket is a listener on 127.0.0.1
# with a port the system picks, and its one client in this same process.
set dir [lindex $argv 0]
set fails 0
proc check {name got want} {
    global fails
    if {$got eq $want} {
        puts "PASS $name"
    } else {
        puts "FAIL $name: got \[$got\], want \[$want\]"
        incr fails
    }
}

# 1. The version, and where the script library came from.
check patchlevel [info patchlevel] 8.6.19
puts "INFO library [info library]"
check "compiled-in script library" [::tcl::pkgconfig get scriptdir,runtime] /opt/expect/lib/tcl8.6

# 2. Integers: 64 bits, and past them.
check "2**40*3" [expr {2**40*3}] 3298534883328
check "2**100" [expr {2**100}] 1267650600228229401496703205376
check "wide division" [expr {9223372036854775807 / 1000000007}] 9223371972
check "wide remainder" [expr {9223372036854775807 % 1000000007}] 291172003

# 3. clock: clock.tcl and msgcat from the script library, and one zone
#    file of the tzdata that was installed with it.
check "clock format" [clock format 1000000000 -gmt 1 -format {%Y-%m-%d %H:%M:%S}] {2001-09-09 01:46:40}
check "clock format, default form" [clock format 0 -gmt 1] {Thu Jan 01 00:00:00 GMT 1970}
check "clock format, a tzdata zone" \
    [clock format 1000000000 -timezone :Europe/Berlin -format {%Y-%m-%d %H:%M:%S %Z}] \
    {2001-09-09 03:46:40 CEST}
check "clock scan" [clock scan {2001-09-09 01:46:40} -gmt 1 -format {%Y-%m-%d %H:%M:%S}] 1000000000

# 4. format: 64-bit and larger values, and one conversion the libc does.
check "format %ld" [format %ld 9223372036854775807] 9223372036854775807
check "format %lld" [format %lld [expr {2**64 + 1}]] 18446744073709551617
check "format %llx" [format %llx [expr {2**100}]] 10000000000000000000000000
check "format %lx" [format %lx 1311768467463790320] 123456789abcdef0
check "format width" [format {%5d|%-5d|%05d} 42 42 42] {   42|42   |00042}
check "format %.3f" [format %.3f 2.5] 2.500

# 5. Regular expressions with captures.
set a {}; set b {}; set c {}
check "regexp" [regexp {^(\d+)-(\w+)\.(\w+)$} 123-abc.def -> a b c] 1
check "regexp captures" "$a $b $c" "123 abc def"
check "regsub" [regsub -all {(\w)(\d)} a1b2 {\2\1}] 1a2b

# 6. Encodings. utf-8 is built in; cp1252 is read from a file of the
#    script library (byte 0x80 is the euro sign there).
set s [encoding convertfrom utf-8 "caf\xc3\xa9 \xe2\x82\xac"]
check "utf-8 length" [string length $s] 6
check "utf-8 characters" $s "caf\u00e9 \u20ac"
check "utf-8 toupper" [string toupper $s] "CAF\u00c9 \u20ac"
binary scan [encoding convertto utf-8 \u20ac] H* hex
check "utf-8 bytes of U+20AC" $hex e282ac
check "cp1252 is listed" [expr {[lsearch -exact [encoding names] cp1252] >= 0}] 1
check "cp1252 0x80" [encoding convertfrom cp1252 "\x80"] \u20ac

# 7. A file in the scratch directory.
set name [file join $dir tcl-file.txt]
set f [open $name w]
fconfigure $f -encoding utf-8 -translation lf
puts $f "line1"
puts $f "line \u20ac"
close $f
check "file size" [file size $name] 15
set f [open $name r]
fconfigure $f -encoding utf-8 -translation lf
set text [read $f]
close $f
check "file read" $text "line1\nline \u20ac\n"
# An offset past 2 GB. Information only: whether the write works depends
# on the file system of the scratch directory (largefiles), not on Tcl.
set big [file join $dir tcl-big.bin]
if {[catch {
    set f [open $big w]
    seek $f 3000000000
    set at [tell $f]
    puts -nonewline $f x
    close $f
    set size [file size $big]
} msg]} {
    catch {close $f}
    puts "INFO offset past 2 GB: $msg"
} else {
    puts "INFO offset past 2 GB: tell $at, size $size"
}
file delete $big
file delete $name
check "file delete" [file exists $name] 0

# 8. Another program.
check "exec" [exec /usr/bin/echo hello world] "hello world"
set rc [catch {exec /usr/bin/sh -c {exit 3}} msg]
check "exec, exit status" "$rc [lindex $::errorCode 0] [lindex $::errorCode 2]" "1 CHILDSTATUS 3"

# 9. One TCP echo on 127.0.0.1, server and client in this process. The
#    variable below makes "fconfigure -sockname" print the address and
#    look no name up.
set ::tcl::unsupported::noReverseDNS 1
set peer {}
set got {}
set done {}
proc accept {ch addr port} {
    set ::peer $addr
    fconfigure $ch -translation binary -buffering none -blocking 0
    fileevent $ch readable [list echo $ch]
}
proc echo {ch} {
    set d [read $ch]
    if {[eof $ch]} {
        close $ch
        return
    }
    puts -nonewline $ch $d
}
proc reply {ch} {
    append ::got [read $ch]
    if {[string length $::got] >= 11 || [eof $ch]} {
        set ::done ok
    }
}
set srv [socket -server accept -myaddr 127.0.0.1 0]
set name [fconfigure $srv -sockname]
check "listener address" "[lindex $name 0] [lindex $name 1]" "127.0.0.1 127.0.0.1"
set port [lindex $name 2]
set c [socket 127.0.0.1 $port]
fconfigure $c -translation binary -buffering none -blocking 0
fileevent $c readable [list reply $c]
puts -nonewline $c "hello depot"
set timer [after 8000 {set ::done timeout}]
vwait ::done
after cancel $timer
check "tcp echo" "$done $got" "ok hello depot"
check "tcp peer" $peer 127.0.0.1
close $c
close $srv

# 10. No loadable modules in this build: "load" of a file that is there
#     gets as far as the loader, and this build has none (tclLoadNone.c).
set name [file join $dir tcl-nomod.sl]
set f [open $name w]
puts $f "not a module"
close $f
set rc [catch {load $name Nomod} msg]
check "load is refused" "$rc [string match {*dynamic loading is not currently available*} $msg]" "1 1"
file delete $name

puts "INFO encoding system [encoding system]"
puts "DONE fails=$fails"
exit [expr {$fails != 0}]
