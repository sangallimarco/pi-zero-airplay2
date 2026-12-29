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

NAME="" # empty: ask, or keep the one in the config
DEFAULT_NAME="Pi Speaker"
CARD=""
PASSWORD_MODE=keep # keep the one in the config, if any; or ask, given or none
PASSWORD=""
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

Asks for the speaker's name and password, unless you give any of the first three
options.

  --name NAME    Name shown in the AirPlay menu (default: "Pi Speaker", or the
                 current name)
  --card ID      Sound card to use (default: the only USB sound card)
  --password     Ask for a password that devices must give to play
  --no-password  Remove the password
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
    --password) PASSWORD_MODE=ask; shift ;;
    --no-password) PASSWORD_MODE=none; shift ;;
    --check) CHECK=1; shift ;;
    --no-reboot) REBOOT=0; shift ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
done

# The name goes inside a quoted string in the config file.
name_ok() {
  case "$1" in
    *[\"\\]* | *$'\n'*) return 1 ;;
  esac
}
name_ok "$NAME" || die "the name cannot contain quotes, backslashes or line breaks"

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

# Prints the DAC's volume control, or nothing if it has none we know.
find_mixer() {
  local control
  for control in Speaker PCM Headphone Digital Master; do
    case "$(amixer -c "$CARD" sget "$control" 2>/dev/null || true)" in
      *pvolume*) echo "$control"; return ;;
    esac
  done
}

# Details for a DAC report. Only reads, and copes with anything missing.
describe_card() {
  local dir="$ASOUND/$CARD" control others
  if [ -e "$dir/usbid" ]; then echo "USB ID:       $(cat "$dir/usbid")"; fi
  if [ -e "$dir/stream0" ]; then
    echo "USB name:     $(sed -n '1s/ at usb-.*//p' "$dir/stream0")"
    echo "Formats:      $(playback_values Format "$dir/stream0")"
    echo "Sample rates: $(playback_values Rates "$dir/stream0")"
  fi
  if ! command -v amixer >/dev/null; then
    echo "Volume:       unknown (amixer is not installed yet)"
    return
  fi
  control=$(find_mixer)
  if [ -n "$control" ]; then
    echo "Volume:       $control"
  else
    others=$(amixer -c "$CARD" scontrols 2>/dev/null | sed "s/^Simple mixer control //" | paste -sd ' ' - || true)
    echo "Volume:       no known control (found: ${others:-none})"
  fi
}

# The different values of one field in the Playback part of a stream file.
playback_values() { # field, file
  sed -n '/^Playback:/,/^Capture:/p' "$2" | sed -n "s/^ *$1: *//p" | sort -u | paste -sd ';' - | sed 's/;/; /g'
}

ask_name() { # name to offer
  local answer
  while true; do
    read -rp "Name to show in the AirPlay menu [$1]: " answer || die "no name given"
    NAME=${answer:-$1}
    if name_ok "$NAME"; then return; fi
    echo "The name cannot contain quotes or backslashes. Try again."
  done
}

# Sets PASSWORD. Asks again until the answer can be used.
ask_password() { # question, is an empty answer allowed?
  local again
  while true; do
    read -rsp "$1: " PASSWORD || die "no password given"
    echo
    if [ -z "$PASSWORD" ]; then
      if [ "${2:-}" = optional ]; then return; fi
      echo "The password cannot be empty. Try again."
      continue
    fi
    # It goes inside a quoted string in the config file, where \ and $ are special.
    case "$PASSWORD" in
      *[\"\\\$]*)
        echo "The password cannot contain quotes, backslashes or dollar signs. Try again."
        continue
        ;;
    esac
    read -rsp "Same password again: " again || die "no second password given"
    echo
    if [ "$PASSWORD" = "$again" ]; then return; fi
    echo "The passwords do not match. Try again."
  done
}

# Prints a text setting from the general section of the current config.
current_setting() { # name or password
  [ -f "$CONF" ] || return 0
  sudo sed -nE '/^[[:space:]]*general[[:space:]]*[=:]/,/^[[:space:]]*\}/ s/^[[:space:]]*'"$1"'[[:space:]]*[=:][[:space:]]*"(([^"\\]|\\.)*)".*/\1/p' "$CONF"
}

find_card

echo "Sound card:   $CARD"
# shellcheck disable=SC1091 # os-release is on the Pi
echo "System:       $(. "$ROOT/etc/os-release" && echo "$PRETTY_NAME"), $(uname -m)"
if [ "$CHECK" -eq 1 ]; then
  describe_card
  echo "Check only: nothing was changed."
  exit 0
fi

# Stopping the desktop would also close a terminal window running in it.
[ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] || [ -n "${SSH_CONNECTION:-}" ] ||
  die "run this over SSH: it stops the desktop"

# Questions come before the log starts, so the password never gets near it.
ASK=0
if [ -t 0 ] || [ -n "${AIRPLAY_TEST_ASK:-}" ]; then
  if [ -z "$NAME" ] && [ "$PASSWORD_MODE" = keep ]; then ASK=1; fi
fi
if [ -z "$NAME" ]; then
  NAME=$(current_setting name)
  NAME=${NAME:-$DEFAULT_NAME}
fi
if [ "$ASK" -eq 1 ]; then
  echo
  ask_name "$NAME"
  if [ -n "$(current_setting password)" ]; then
    ask_password "Password to play (press Enter to keep the current one)" optional
  else
    ask_password "Password to play (press Enter for none)" optional
  fi
  if [ -n "$PASSWORD" ]; then PASSWORD_MODE=given; fi
  echo
elif [ "$PASSWORD_MODE" = ask ]; then
  ask_password "Password to play"
fi
echo "AirPlay name: $NAME"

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
if [ "$PASSWORD_MODE" = keep ]; then PASSWORD=$(current_setting password); fi
if [ -f "$CONF" ]; then
  # First run keeps the packaged file; later runs keep your last edits.
  if [ -f "$CONF.orig" ]; then sudo cp "$CONF" "$CONF.bak"; else sudo cp "$CONF" "$CONF.orig"; fi
  # A backup can hold a password.
  for backup in "$CONF.bak" "$CONF.orig"; do
    if [ -f "$backup" ]; then sudo chmod 600 "$backup"; fi
  done
fi
PASSWORD_LINE=""
if [ -n "$PASSWORD" ]; then
  PASSWORD_LINE="
  password = \"$PASSWORD\"; // needed to play to the speaker"
fi
# Private from the start; opened up below as far as it can be.
sudo install -m 600 /dev/null "$CONF"
sudo tee "$CONF" >/dev/null <<CONFIG
// All options: /etc/shairport-sync.conf.sample
general = {
  name = "$NAME"; // shown in the AirPlay menu$PASSWORD_LINE
};
alsa = {
  output_device = "hw:CARD=$CARD";
  disable_standby_mode = "auto"; // avoids pops between tracks
};
CONFIG
if [ -n "$PASSWORD" ]; then
  sudo chown root:shairport-sync "$CONF"
  sudo chmod 640 "$CONF"
  echo "Password: on"
else
  sudo chmod 644 "$CONF"
  echo "Password: off, anyone on your network can play"
fi

# DAC at full level: AirPlay sets the volume in software.
MIXER=$(find_mixer)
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
