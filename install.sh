#!/bin/bash
# Turns a Raspberry Pi with a USB DAC into an AirPlay 2 speaker.
# Safe to run again. See README.md, or run with --help.
set -eEuo pipefail
export PATH="$PATH:/usr/sbin:/sbin"

# Upstream versions this installer was built around.
NQPTP_REPO=https://github.com/mikebrady/nqptp.git
NQPTP_REF=ab8fb67483411640fd7f1e193889482f2421c37c # 1.2.9
SHAIRPORT_REPO=https://github.com/mikebrady/shairport-sync.git
SHAIRPORT_REF=a3d52b80aa6aad8f51626781fc584bf2823d8d2d # 5.9 + 1 commit

NAME="Pi Speaker"
CARD=""
CHECK=0
REBOOT=1
SRC="$HOME/src"
LOG="$HOME/airplay-setup.log"
ROOT="${AIRPLAY_TEST_ROOT:-}" # only the tests set this
CONF="$ROOT/etc/shairport-sync.conf"
ASOUND="$ROOT/proc/asound"

usage() {
  cat <<'HELP'
Usage: bash install.sh [options]

  --name NAME    Name shown in the AirPlay menu (default: "Pi Speaker")
  --card ID      Sound card to use (default: the only USB sound card)
  --check        Show what would be used, change nothing
  --no-reboot    Do not reboot at the end
  -h, --help     Show this help
HELP
}

die() {
  echo "ERROR: $*" >&2
  exit 1
}

while [ $# -gt 0 ]; do
  case "$1" in
    --name) [ -n "${2:-}" ] || die "--name needs a value"; NAME=$2; shift 2 ;;
    --card) [ -n "${2:-}" ] || die "--card needs a value"; CARD=$2; shift 2 ;;
    --check) CHECK=1; shift ;;
    --no-reboot) REBOOT=0; shift ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
done

# The name goes inside a quoted string in the config file.
case "$NAME" in
  *[\"\\]* | *$'\n'*) die "the name cannot contain quotes, backslashes or line breaks" ;;
esac

[ "$(uname -s)" = Linux ] || die "run this on the Raspberry Pi"
[ "$(id -u)" -ne 0 ] || die "run without sudo: the script asks for it when needed"
command -v apt-get >/dev/null || die "this needs Raspberry Pi OS or Debian"

list_cards() {
  local dir
  for dir in "$ASOUND"/card[0-9]*; do
    [ -e "$dir/id" ] || continue
    if [ -e "$dir/usbid" ]; then
      echo "  $(cat "$dir/id") (USB)"
    else
      echo "  $(cat "$dir/id")"
    fi
  done
}

find_card() {
  local dir found=()
  if [ -n "$CARD" ]; then
    [ -e "$ASOUND/$CARD" ] || die "no sound card called '$CARD'. Cards found:
$(list_cards)"
    return
  fi
  for dir in "$ASOUND"/card[0-9]*; do
    # usbid marks a USB card; pcm*p means it can play sound.
    if [ -e "$dir/usbid" ] && compgen -G "$dir/pcm*p" >/dev/null; then
      found+=("$(cat "$dir/id")")
    fi
  done
  case ${#found[@]} in
    1) CARD=${found[0]} ;;
    0) die "no USB sound card found. Plug the DAC in, or choose one with --card:
$(list_cards)" ;;
    *) die "more than one USB sound card. Choose one with --card:
$(list_cards)" ;;
  esac
}

find_card

echo "AirPlay name: $NAME"
echo "Sound card:   $CARD"
# shellcheck disable=SC1091 # os-release is on the Pi
echo "System:       $(. "$ROOT/etc/os-release" && echo "$PRETTY_NAME"), $(uname -m)"
if [ "$CHECK" -eq 1 ]; then
  echo "Check only: nothing was changed."
  exit 0
fi

# Stopping the desktop would also close a terminal window running in it.
[ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] || [ -n "${SSH_CONNECTION:-}" ] ||
  die "run this over SSH: it stops the desktop"

exec > >(tee -a "$LOG") 2>&1
trap 'echo "FAILED at line $LINENO. Log: $LOG"' ERR

sudo -v
(while kill -0 $$ 2>/dev/null; do
  sudo -n true 2>/dev/null || true
  sleep 50
done) >/dev/null 2>&1 &
KEEP=$!
trap 'kill $KEEP 2>/dev/null || true' EXIT

echo "== 1/6 Stop the desktop, if there is one (frees memory)"
sudo systemctl set-default multi-user.target
sudo systemctl stop display-manager 2>/dev/null || true

echo "== 2/6 Packages"
sudo apt-get update
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  build-essential git autoconf automake libtool libpopt-dev libconfig-dev \
  libasound2-dev alsa-utils avahi-daemon libavahi-client-dev libssl-dev \
  libsoxr-dev libplist-dev libsodium-dev uuid-dev libgcrypt-dev xxd \
  libplist-utils libavutil-dev libavcodec-dev libavformat-dev systemd-dev

# Leaves a clean checkout of one exact commit in $SRC/<name>.
fetch_source() {
  local repo=$1 ref=$2 dir="$SRC/$3"
  mkdir -p "$SRC"
  [ -d "$dir/.git" ] || git clone "$repo" "$dir"
  git -C "$dir" cat-file -e "$ref^{commit}" 2>/dev/null || git -C "$dir" fetch --tags origin
  git -C "$dir" checkout --quiet --force --detach "$ref"
  git -C "$dir" clean -fdxq
}

echo "== 3/6 NQPTP (AirPlay 2 timing)"
fetch_source "$NQPTP_REPO" "$NQPTP_REF" nqptp
cd "$SRC/nqptp"
autoreconf -fi
./configure --with-systemd-startup
make -j2
sudo make install

echo "== 4/6 Shairport Sync (the long step)"
fetch_source "$SHAIRPORT_REPO" "$SHAIRPORT_REF" shairport-sync
cd "$SRC/shairport-sync"
autoreconf -fi
./configure --sysconfdir=/etc --with-alsa --with-soxr --with-avahi \
  --with-ssl=openssl --with-systemd-startup --with-airplay-2
make -j2
sudo make install

echo "== 5/6 Configuration"
if [ -f "$CONF" ]; then
  # First run keeps the packaged file; later runs keep your last edits.
  if [ -f "$CONF.orig" ]; then sudo cp "$CONF" "$CONF.bak"; else sudo cp "$CONF" "$CONF.orig"; fi
fi
sudo tee "$CONF" >/dev/null <<CONFIG
// All options: /etc/shairport-sync.conf.sample
general = {
  name = "$NAME"; // shown in the AirPlay menu
};
alsa = {
  output_device = "hw:CARD=$CARD";
  disable_standby_mode = "auto"; // avoids pops between tracks
};
CONFIG

# DAC at full level: AirPlay sets the volume in software.
MIXER=""
for control in Speaker PCM Headphone Digital Master; do
  case "$(amixer -c "$CARD" sget "$control" 2>/dev/null || true)" in
    *pvolume*) MIXER=$control; break ;;
  esac
done
if [ -n "$MIXER" ]; then
  amixer -q -c "$CARD" sset "$MIXER" 100%
  amixer -q -c "$CARD" sset "$MIXER" unmute 2>/dev/null || true
  sudo alsactl store
else
  echo "No volume control found on $CARD: leaving its level alone."
fi

# PipeWire would hold the DAC, and Shairport Sync needs it to itself.
sudo systemctl --global mask pipewire.socket pipewire.service \
  pipewire-pulse.socket pipewire-pulse.service wireplumber.service

# Wi-Fi power saving causes dropouts.
if [ -d "$ROOT/etc/NetworkManager/conf.d" ]; then
  printf '[connection]\nwifi.powersave = 2\n' |
    sudo tee "$ROOT/etc/NetworkManager/conf.d/wifi-powersave.conf" >/dev/null
fi

echo "== 6/6 Services"
sudo systemctl daemon-reload
sudo systemctl enable avahi-daemon nqptp shairport-sync
shairport-sync -V

if [ "$REBOOT" -eq 1 ]; then
  echo "DONE. Rebooting in 5 seconds. Then pick \"$NAME\" in the AirPlay menu."
  sleep 5
  sudo systemctl reboot
else
  echo "DONE. Reboot to start the speaker: sudo reboot"
fi
