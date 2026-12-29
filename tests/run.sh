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
exec </dev/null # nobody is there to answer questions, unless a test says so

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
  for name in apt-get make systemctl alsactl shairport-sync chown; do stub "$name" ''; done
}

add_stream() { # a DAC's details, as the kernel shows them
  cat >"$ROOT/proc/asound/card1/stream0" <<'STREAM'
C-Media USB Audio Device at usb-3f980000.usb-1, full speed : USB Audio

Playback:
  Status: Stop
  Interface 1
    Altset 1
    Format: S16_LE
    Rates: 44100, 48000

Capture:
  Status: Stop
  Interface 2
    Altset 1
    Format: S16_LE
    Rates: 8000
STREAM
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
never_says() { ! says "$1"; }
conf_lacks() { ! conf_has "$1"; }
mode_is() { [ -n "$(find "$1" -perm "$2")" ]; } # file, exact mode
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

echo "# DAC details"
setup; add_stream; run --check
check "--check shows the USB ID" says "USB ID:       0d8c:0014"
check "--check shows the USB name" says "USB name:     C-Media USB Audio Device"
check "--check shows the playback rates only" says "Sample rates: 44100, 48000
"
check "--check shows the volume control" says "Volume:       Speaker"
setup; stub amixer 'case "$*" in *scontrols) echo "Simple mixer control '"'"'Line Out'"'"',0" ;; *) exit 1 ;; esac'; run --check
check "--check copes without stream details" exits 0
check "--check lists controls it does not know" says "no known control (found: 'Line Out',0)"
setup; stub amixer 'exit 1'; run --check
check "--check copes without a volume control" says "found: none"

echo "# Password"
CONFIG="etc/shairport-sync.conf"
setup; run --no-reboot
check "no password by default" conf_lacks "password"
check "says that anyone can play" says "anyone on your network can play"
check "config without a password stays readable" mode_is "$ROOT/$CONFIG" 644
setup; run --no-reboot --password <<<$'open sesame & /1\nopen sesame & /1'
check "--password succeeds" exits 0
check "--password writes it" conf_has 'password = "open sesame & /1";'
check "config with a password is private" mode_is "$ROOT/$CONFIG" 640
check "Shairport Sync can still read it" called "chown root:shairport-sync $ROOT/$CONFIG"
check "the password is never shown" never_says "sesame"
check "the password is not in the log" eval '! grep -q sesame "$ROOT/home/airplay-setup.log"'
check "the password is on no command line" not_called "sesame"
run --no-reboot
check "a later run keeps the name" conf_has 'name = "Pi Speaker"'
check "a later run keeps the password" conf_has 'password = "open sesame & /1";'
check "the first backup is private" mode_is "$ROOT/$CONFIG.orig" 600
run --no-reboot --password <<<$'second\nsecond'
check "--password changes it" conf_has 'password = "second";'
check "later backups are private" mode_is "$ROOT/$CONFIG.bak" 600
run --no-reboot --no-password
check "--no-password removes it" conf_lacks "password"
check "--no-password makes the config readable" mode_is "$ROOT/$CONFIG" 644
setup
printf '%s\n' 'general = {' '//  password = "sample";' '};' 'mqtt = {' '  password = "broker";' '};' >"$ROOT/$CONFIG"
run --no-reboot
check "ignores commented and MQTT passwords" conf_lacks "password"
setup; run --password <<<$'one\ntwo'
check "passwords that differ are refused" says "do not match"
check "and nothing is changed" not_called "sudo"
setup; run --password <<<$'\n'
check "an empty password is refused" says "cannot be empty"
for bad in 'a"b' 'a\b' 'a$b'; do
  setup; run --password <<<"$bad"
  check "unsafe password is refused" says "The password cannot contain"
done

echo "# Questions"
setup; run --no-reboot
check "asks nothing when nobody can answer" exits 0
setup; EXTRA_ENV="AIRPLAY_TEST_ASK=1" run --no-reboot <<<$'\n'
check "Enter twice installs with the defaults" conf_has 'name = "Pi Speaker"'
check "Enter twice sets no password" conf_lacks "password"
setup; EXTRA_ENV="AIRPLAY_TEST_ASK=1" run --no-reboot <<<$'Living Room\nhush\nhush'
check "uses the name typed in" conf_has 'name = "Living Room"'
check "uses the password typed in" conf_has 'password = "hush"'
check "does not show the password typed in" never_says "hush"
EXTRA_ENV="AIRPLAY_TEST_ASK=1" run --no-reboot <<<$'\n'
check "Enter keeps the current name" conf_has 'name = "Living Room"'
check "Enter keeps the current password" conf_has 'password = "hush"'
run --no-reboot
check "with no questions, keeps the current name" conf_has 'name = "Living Room"'
setup; EXTRA_ENV="AIRPLAY_TEST_ASK=1" run --no-reboot <<<$'a"b\nKitchen\none\ntwo\na$b\nsame\nsame'
check "asks again after answers it cannot use" conf_has 'name = "Kitchen"'
check "asks for the password again too" conf_has 'password = "same"'
setup; EXTRA_ENV="AIRPLAY_TEST_ASK=1" run --no-reboot --name Den
check "with --name, asks nothing" conf_has 'name = "Den"'
setup; EXTRA_ENV="AIRPLAY_TEST_ASK=1" run
check "stops if the answers end" says "no name given"
check "and has changed nothing" not_called "sudo"
setup; rm -r "$ROOT/proc/asound/card1"; EXTRA_ENV="AIRPLAY_TEST_ASK=1" run
check "looks for the DAC before asking" says "no USB sound card found"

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
