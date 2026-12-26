# pi-zero-airplay2

[![Tests](https://github.com/sangallimarco/pi-zero-airplay2/actions/workflows/test.yml/badge.svg)](https://github.com/sangallimarco/pi-zero-airplay2/actions/workflows/test.yml)

Turn a Raspberry Pi Zero 2 W and a USB DAC into an AirPlay 2 speaker, with one
script. It builds and configures [Shairport Sync](https://github.com/mikebrady/shairport-sync)
and [NQPTP](https://github.com/mikebrady/nqptp).

Already have a Pi running with SSH? Go to [Install](#2-install).

## What you need

- Raspberry Pi Zero 2 W, a good 5 V power supply and a microSD card
- A USB DAC (a small USB sound card), plus a micro-USB to USB-A adapter, sold as
  an "OTG" adapter
- An amplifier or powered speakers
- A 2.4 GHz Wi-Fi network (the Zero 2 W has no 5 GHz)

Built on 64-bit Raspberry Pi OS (Debian 13 "trixie") with a C-Media USB DAC.

## 1. Prepare the Pi

1. Open [Raspberry Pi Imager](https://www.raspberrypi.com/software/) and choose
   **Raspberry Pi OS Lite (64-bit)**. The desktop version works too: the
   installer turns the desktop off.
2. In the Imager settings, set:
   - **Hostname:** `audio`
   - **Username:** `pi`, with a password of your own (do not use `audio` here:
     Linux already has a group with that name)
   - **Wi-Fi:** your network name and password
   - **SSH:** on, with a [password or an SSH key](#password-or-ssh-key)
3. Write the card, connect the DAC to the Pi's **USB** port (not **PWR**), and
   start the Pi.
4. Wait a few minutes for the first start, then log in from your computer:

   ```bash
   ssh pi@audio.local
   ```

   Answer `yes` if it asks whether you trust the Pi. No answer from the Pi? See
   [Troubleshooting](#troubleshooting).

### Password or SSH key

Choose one when you turn on SSH in Imager.

**Password: the simplest.** Select **Use password authentication**. You log in
with the password you set for `pi`. Nothing appears while you type it.

**SSH key: safer, and no password to type at login.** Your computer proves who it
is with a key file.

1. On your computer, see if you already have a key:

   ```bash
   ls ~/.ssh/*.pub
   ```

2. If it finds none, make one. Press Enter to accept the suggested file, then
   choose a passphrase, or leave it empty:

   ```bash
   ssh-keygen -t ed25519
   ```

3. In Imager, select **Use public key authentication** and choose the file that
   ends in `.pub`. Never share the other file, without `.pub`: it is your private
   key.

**Started with a password?** You can add a key later, from your computer:

```bash
ssh-copy-id pi@audio.local
```

It asks for the Pi's password one last time. After that, `ssh pi@audio.local` uses
the key. Keep the password: the install script may still ask for it.

## 2. Install

Run the script yourself with the steps below, or
[let Claude do it](#let-claude-do-it).

On the Pi, download the script:

```bash
curl -fLO https://github.com/sangallimarco/pi-zero-airplay2/releases/latest/download/install.sh
```

Check that it finds your DAC. This changes nothing:

```bash
bash install.sh --check
```

You should see your DAC next to `Sound card`:

```text
AirPlay name: Pi Speaker
Sound card:   Device
System:       Debian GNU/Linux 13 (trixie), aarch64
Check only: nothing was changed.
```

Install, with the name you want to see in the AirPlay menu:

```bash
bash install.sh --name "Living Room"
```

The script asks for your password if `sudo` needs it. On a Zero 2 W it takes about
4 minutes, plus the downloads. If the connection drops before the end, run it
again.

**It worked** if the last line starts with `DONE`. The Pi then reboots, which
closes your connection. About a minute later, the name appears in the AirPlay
menu.

| Option        | What it does                                                             |
| ------------- | ------------------------------------------------------------------------ |
| `--name NAME` | Name shown in the AirPlay menu (default: `Pi Speaker`)                   |
| `--card ID`   | Sound card to use: for more than one USB card, or a card that is not USB |
| `--check`     | Show what would be used, change nothing                                  |
| `--no-reboot` | Do not reboot at the end                                                 |

### Let Claude do it

On your computer, get this repo and open it in
[Claude Code](https://claude.com/claude-code):

```bash
git clone https://github.com/sangallimarco/pi-zero-airplay2.git
cd pi-zero-airplay2
claude
```

Then ask it to install the speaker on your Pi. [CLAUDE.md](CLAUDE.md) tells it how:
it checks the Pi and the DAC first, and asks before it changes anything.

## 3. Play

**Turn your amplifier down first**: the DAC is set to full level, and AirPlay
controls the volume. Pick the speaker in the AirPlay menu on an iPhone, iPad or
Mac, then raise the volume slowly.

There is no password: anyone on your network can play to the speaker.

## What the script changes

- Turns off the desktop, if there is one
- Installs build packages, then builds NQPTP and Shairport Sync in `~/src`
- Writes `/etc/shairport-sync.conf`, keeping the original as
  `shairport-sync.conf.orig` and, on later runs, your last version as `.bak`
- Sets the DAC to full level
- Masks PipeWire and WirePlumber for all users, so nothing else holds the DAC
- Turns off Wi-Fi power saving, which causes dropouts
- Starts `nqptp`, `shairport-sync` and `avahi-daemon` at boot

## Change the settings

Edit the config, then restart the service:

```bash
sudo nano /etc/shairport-sync.conf
sudo systemctl restart shairport-sync
```

Every option is explained in `/etc/shairport-sync.conf.sample`.

## Troubleshooting

| Problem                       | Try                                                                              |
| ----------------------------- | -------------------------------------------------------------------------------- |
| `ssh` does not answer         | Wait 2 minutes. Try `ssh -6`, or the IP address from your router's device list   |
| `Permission denied`           | Check the username (`pi`) and password, or that Imager got the right `.pub` file |
| The install failed            | Read `~/airplay-setup.log`, then run the script again                            |
| Speaker missing from the menu | Same network as your phone? `systemctl status nqptp shairport-sync`              |
| No sound                      | `aplay -l` lists the DAC? `alsamixer` shows it unmuted?                          |
| Dropouts or crackling         | Move the Pi closer to the router; `vcgencmd get_throttled` should be `0x0`       |
| `output_device_error_19`      | The DAC disconnected: check the cable, adapter and power supply                  |

Follow the live log with `journalctl -u shairport-sync -f`.

## Undo

This turns the speaker off and gives the DAC back to the system. If you had the
desktop, turn it back on first:

```bash
sudo systemctl set-default graphical.target
```

Then:

```bash
sudo systemctl disable --now shairport-sync nqptp
sudo systemctl --global unmask pipewire.socket pipewire.service \
  pipewire-pulse.socket pipewire-pulse.service wireplumber.service
sudo rm -f /etc/NetworkManager/conf.d/wifi-powersave.conf
sudo reboot
```

These stay on the Pi, switched off or harmless: the two programs in
`/usr/local/bin`, their source in `~/src`, `/etc/shairport-sync.conf` and its
backups, the installed packages, and the DAC level. For a completely clean Pi,
write the SD card again.

## Tests

```bash
bash tests/run.sh
```

This runs the installer against a fake system in a few seconds, and changes
nothing on your computer. A second test does the real build on a clean Debian 13,
in Docker:

```bash
docker run --rm -v "$PWD:/repo:ro" debian:trixie bash /repo/tests/build.sh
```

GitHub runs both on every push to `main` and every pull request.

## Licence

[MIT](LICENSE). Shairport Sync and NQPTP are separate projects with their own
licences.
