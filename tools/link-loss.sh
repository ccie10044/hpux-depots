#!/bin/sh
# Tell a bad cable or switch port from a slow build host: ping it with small
# and with large packets. Loss that grows with the size is the link. NFS then
# stands still ("NFS server ... not responding"), and a queue job hangs in its
# last step, the copy to /sd/out, although the build has passed.
#
#   link-loss.sh <host>        on Linux, takes about 10 seconds
#
# Exit status 0: at most 1 of 40 large packets lost; 1: more, or no answer.
[ $# -eq 1 ] || { echo "usage: link-loss.sh <host>" >&2; exit 2; }
for s in 56 1472; do
  got=$(ping -c 40 -i 0.2 -W 1 -q -s $s "$1" | sed -n 's/.* \([0-9]*\) received.*/\1/p')
  echo "$s bytes: ${got:-0} of 40 answered"
done
[ "${got:-0}" -ge 39 ]
