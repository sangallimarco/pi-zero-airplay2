#!/bin/bash
# Real build on a clean Debian 13: real packages, sources and compile. Only
# systemd and the sound card are faked. Changes the system it runs on, so run
# it in a container, as root:
#   docker run --rm -v "$PWD:/repo:ro" debian:trixie bash /repo/tests/build.sh
set -euo pipefail
if [ ! -f /.dockerenv ] && [ -z "${CI:-}" ]; then
  echo "Run this in a container: see the top of this file" >&2
  exit 1
fi
REPO=$(cd "$(dirname "$0")/.." && pwd)

apt-get update -q
apt-get install -y -q --no-install-recommends sudo ca-certificates >/dev/null
id tester >/dev/null 2>&1 || useradd -m tester
echo 'tester ALL=(ALL) NOPASSWD: ALL' >/etc/sudoers.d/tester

# No systemd in a container: record the calls instead.
printf '#!/bin/bash\necho "$*" >>/tmp/systemctl.log\n' >/usr/local/bin/systemctl
chmod +x /usr/local/bin/systemctl

ROOT=/tmp/fake
mkdir -p $ROOT/etc $ROOT/proc/asound/card1/pcm0p
cp /etc/os-release $ROOT/etc/
echo Device >$ROOT/proc/asound/card1/id
echo 0d8c:0014 >$ROOT/proc/asound/card1/usbid

sudo -u tester -H env AIRPLAY_TEST_ROOT=$ROOT bash "$REPO/install.sh" \
  --name "Build Test" --password --no-reboot <<<$'build-secret\nbuild-secret'

echo "== Checks"
shairport-sync -V | grep AirPlay2
command -v nqptp
test -e /usr/lib/systemd/system/shairport-sync.service || test -e /lib/systemd/system/shairport-sync.service
grep 'name = "Build Test"' $ROOT/etc/shairport-sync.conf
# The service's own user must be able to read the password; others must not.
sudo -u shairport-sync grep 'password = "build-secret"' $ROOT/etc/shairport-sync.conf
if sudo -u nobody cat $ROOT/etc/shairport-sync.conf 2>/dev/null; then
  echo "Anyone can read the password" >&2
  exit 1
fi
grep 'enable avahi-daemon nqptp shairport-sync' /tmp/systemctl.log
echo "Build test passed"
