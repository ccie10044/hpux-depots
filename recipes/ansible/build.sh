#!/bin/sh
# Install ansible-core 2.13.13 into /opt/python3 (needs Python >=3.8).
# Latest ansible-core 2.22 needs Python >=3.13, which this gcc cannot build.
# Ships as an SD depot of the site-packages + scripts under /opt/python3.
# Run as root on ama-hpux00 after python3 is swinstalled.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/ansible-build.status' EXIT
VER=2.13.13
PY=/opt/python3
STAGE=/build/pkg/ansible-${VER}
DEPOT=/build/depots/ansible-${VER}
PSF=/build/src/ansible.psf
GTAR=/build/tools/gtar
SRC=/build/src/ansible-core-${VER}
SSLLIB=/opt/openssl/lib/pa1.1

test -x "$PY/bin/python3"
mkdir -p /build/src /build/pkg /build/depots /build/log
rm -rf "$SRC" "$STAGE"
"$GTAR" -C /build/src -xzf /sd/xfer/src/ansible-core-${VER}.tar.gz
cd "$SRC"

PATH="${PY}/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
SHLIB_PATH="${PY}/lib:${SSLLIB}:/opt/zlib/lib${SHLIB_PATH:+:$SHLIB_PATH}"
export SHLIB_PATH

# get-pip then install ansible-core from the local sdist (offline-friendly).
if [ ! -x "$PY/bin/pip3" ]; then
  if [ -f /sd/xfer/src/get-pip.py ]; then
    "$PY/bin/python3" /sd/xfer/src/get-pip.py --no-warn-script-location
  else
    echo "REFUSE: need /sd/xfer/src/get-pip.py or a preinstalled pip3" >&2
    exit 2
  fi
fi

# Stage into DESTDIR-like prefix by installing with --root + --prefix.
"$PY/bin/pip3" install --no-deps --no-build-isolation \
  --root "$STAGE" --prefix /opt/python3 \
  /sd/xfer/src/ansible-core-${VER}.tar.gz

# Also pull documented runtime deps from NFS wheels/sdists if present.
for dep in /sd/xfer/src/ansible-deps/*.whl /sd/xfer/src/ansible-deps/*.tar.gz; do
  [ -e "$dep" ] || continue
  "$PY/bin/pip3" install --no-deps --no-build-isolation \
    --root "$STAGE" --prefix /opt/python3 "$dep"
done

test -x "$STAGE/opt/python3/bin/ansible" -o -x "$STAGE/opt/python3/bin/ansible-playbook"
ANS="$STAGE/opt/python3/bin/ansible"
[ -x "$ANS" ] || ANS="$STAGE/opt/python3/bin/ansible-playbook"
SHLIB_PATH="${PY}/lib:${SSLLIB}" "$ANS" --version

cp /sd/xfer/recipes/ansible.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in ansible.configure ansible.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
rm -rf "$DEPOT"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/ansible-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/ansible-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/ansible-build.status
trap - EXIT
