#!/bin/bash
# Fast tests: runs install.sh against a fake system, so nothing real is
# installed or changed. Works on Linux and macOS: bash tests/run.sh
# shellcheck disable=SC2016 # the fake commands expand their own variables
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
INSTALL="$PWD/install.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
FAILED=0
COUNT=0

stub() { # name, body
  printf '#!/bin/bash\necho "%s $*" >>"$CALLS"\n%s\n' "$1" "$2" >"$ROOT/bin/$1"
  chmod +x "$ROOT/bin/$1"
}

add_card() { # number, id, usb?
  local dir="$ROOT/proc/asound/card$1"
  mkdir -p "$dir/pcm0p"
  echo "$2" >"$dir/id"
  [ "${3:-}" != usb ] || echo "0d8c:0014" >"$dir/usbid"
  ln -s "card$1" "$ROOT/proc/asound/$2"
}

# A fresh fake Pi with HDMI and one USB DAC.
setup() {
  COUNT=$((COUNT + 1))
  ROOT="$TMP/$COUNT"
  CALLS="$ROOT/calls"
  export CALLS
  mkdir -p "$ROOT/bin" "$ROOT/home" "$ROOT/proc/asound" "$ROOT/etc/NetworkManager/conf.d"
  : >"$CALLS"
  echo 'PRETTY_NAME="Fake Pi OS"' >"$ROOT/etc/os-release"
  add_card 0 vc4hdmi
  add_card 1 Device usb

  stub uname '[ "${1:-}" = -s ] && echo Linux || echo aarch64'
  stub id 'echo 1000'
  # sudo: ignore -v and -n, run the rest as is.
  stub sudo 'case "$1" in -*) exit 0 ;; esac; exec env "$@"'
  stub sleep 'exec /bin/sleep 0.1'
  stub git 'if [ "$1" = clone ]; then mkdir -p "$3/.git"; fi'
  stub autoreconf 'printf "#!/bin/bash\necho configure \$* >>\"\$CALLS\"\n" >configure; chmod +x configure'
  stub amixer 'case "$*" in *"sget Speaker") echo "Capabilities: pvolume pswitch" ;; *sget*) exit 1 ;; esac'
  local name
  for name in apt-get make systemctl alsactl shairport-sync; do stub "$name" ''; done
}

run() { # install.sh arguments; sets OUT and CODE
  # shellcheck disable=SC2086 # EXTRA_ENV is a list of words
  OUT=$(env -u DISPLAY -u WAYLAND_DISPLAY ${EXTRA_ENV:-} HOME="$ROOT/home" \
    PATH="$ROOT/bin:$PATH" AIRPLAY_TEST_ROOT="$ROOT" bash "$INSTALL" "$@" 2>&1)
  CODE=$?
}

check() { # description, command...
  local what=$1
  shift
  if "$@"; then
    echo "ok   $what"
  else
    echo "FAIL $what"
    printf '%s\n' "$OUT" | sed 's/^/     | /'
    FAILED=$((FAILED + 1))
  fi
}

exits() { [ "$CODE" -eq "$1" ]; }
fails() { [ "$CODE" -ne 0 ]; }
says() { [[ "$OUT" == *"$1"* ]]; }
called() { grep -qF -- "$1" "$CALLS"; }
not_called() { ! called "$1"; }
conf_has() { grep -qF -- "$1" "$ROOT/etc/shairport-sync.conf"; }
no_conf() { [ ! -e "$ROOT/etc/shairport-sync.conf" ]; }
file_is() { [ "$(cat "$1")" = "$2" ]; }

echo "# Options"
setup; run --help
check "--help exits 0" exits 0
check "--help shows usage" says "Usage: bash install.sh"
setup; run --bogus
check "unknown option fails" exits 1
setup; run --name
check "--name without a value fails" says "--name needs a value"
for bad in 'a"b' 'a\b' $'a\nb'; do
  setup; run --check --name "$bad"
  check "unsafe name is refused" says "the name cannot contain"
done

echo "# Where it may run"
setup; stub uname 'echo Darwin'; run --check
check "refuses other systems" says "run this on the Raspberry Pi"
setup; stub id 'echo 0'; run --check
check "refuses root" says "run without sudo"
setup; EXTRA_ENV="-u SSH_CONNECTION DISPLAY=:0" run --no-reboot
check "refuses a desktop terminal" says "run this over SSH"
check "changes nothing there" not_called "sudo"

echo "# Sound card"
setup; run --check
check "finds the only USB card" says "Sound card:   Device"
check "--check exits 0" exits 0
check "--check never uses sudo" not_called "sudo"
check "--check writes no config" no_conf
setup; add_card 2 Other usb; run --check
check "two USB cards need a choice" says "more than one USB sound card"
run --check --card Other
check "--card chooses" says "Sound card:   Other"
setup; rm "$ROOT/proc/asound/card1/usbid"; run --check
check "no USB card fails" says "no USB sound card found"
setup; rmdir "$ROOT/proc/asound/card1/pcm0p"; run --check
check "a USB microphone is not a speaker" says "no USB sound card found"
setup; run --check --card Nope
check "unknown --card fails" says "no sound card called 'Nope'"

echo "# Install"
setup; echo packaged >"$ROOT/etc/shairport-sync.conf"
run --name "Living Room" --no-reboot
check "install succeeds" exits 0
check "says how to finish" says "DONE. Reboot to start the speaker"
check "writes the name" conf_has 'name = "Living Room";'
check "writes the card" conf_has 'output_device = "hw:CARD=Device";'
check "keeps the packaged config" file_is "$ROOT/etc/shairport-sync.conf.orig" packaged
check "checks out pinned NQPTP" called "ab8fb67483411640fd7f1e193889482f2421c37c"
check "checks out pinned Shairport Sync" called "a3d52b80aa6aad8f51626781fc584bf2823d8d2d"
check "builds with AirPlay 2" called "--with-airplay-2"
check "sets the DAC level" called "amixer -q -c Device sset Speaker 100%"
check "turns off Wi-Fi power saving" grep -q "powersave = 2" "$ROOT/etc/NetworkManager/conf.d/wifi-powersave.conf"
check "enables the services" called "systemctl enable avahi-daemon nqptp shairport-sync"
check "--no-reboot does not reboot" not_called "systemctl reboot"

echo "mine" >"$ROOT/etc/shairport-sync.conf"
run --no-reboot
check "second run succeeds" exits 0
check "second run keeps the packaged config" file_is "$ROOT/etc/shairport-sync.conf.orig" packaged
check "second run backs up my edits" file_is "$ROOT/etc/shairport-sync.conf.bak" mine
check "second run does not clone again" test "$(grep -c '^git clone' "$CALLS")" -eq 2

setup; run
check "reboots by default" called "systemctl reboot"
setup; stub amixer 'exit 1'; run --no-reboot
check "a DAC without a volume control is fine" exits 0
setup; stub make 'exit 1'; run
check "a failed build fails the install" fails
check "a failed build says so" says "FAILED at line"
check "a failed build writes no config" no_conf
check "a failed build does not reboot" not_called "systemctl reboot"

echo
[ "$FAILED" -eq 0 ] || { echo "$FAILED failed"; exit 1; }
echo "All tests passed"
