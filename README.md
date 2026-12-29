# pi-zero-airplay2

[![Tests](https://github.com/sangallimarco/pi-zero-airplay2/actions/workflows/test.yml/badge.svg)](https://github.com/sangallimarco/pi-zero-airplay2/actions/workflows/test.yml)

![A Raspberry Pi Zero 2 W with a USB DAC strapped on top, sitting on a guitar amplifier](docs/speaker.jpg)

_A Pi Zero 2 W under a Plugable USB DAC, turning a guitar amp into an AirPlay 2 speaker._

Turn a Raspberry Pi Zero 2 W and a USB DAC into an AirPlay 2 speaker, with one
script. It builds and configures [Shairport Sync](https://github.com/mikebrady/shairport-sync)
and [NQPTP](https://github.com/mikebrady/nqptp).

Use it to make a Raspberry Pi an AirPlay 2 receiver for old speakers or a hi-fi, as
a DIY alternative to an AirPort Express.

Already have a Pi running with SSH? Go to [Install](#2-install).

## What you need

- Raspberry Pi Zero 2 W, a good 5 V power supply and a microSD card
- A USB DAC (a small USB sound card), plus a micro-USB to USB-A adapter, sold as
  an "OTG" adapter
- An amplifier or powered speakers
- A 2.4 GHz Wi-Fi network (the Zero 2 W has no 5 GHz)

Built on 64-bit Raspberry Pi OS (Debian 13 "trixie"). See
[Tested DACs](#tested-dacs) for the sound cards people have tried.

## 1. Prepare the Pi

1. Open [Raspberry Pi Imager](https://www.raspberrypi.com/software/) and choose
   **Raspberry Pi OS Lite (64-bit)**. The desktop version works too: the
   installer turns the desktop off.
2. In the Imager settings, set:

   - **Hostname:** `audio`. This is the Pi's name on your network; you choose the
     AirPlay name later.
   - **Username:** `pi` (not `audio`, which Linux already uses), with a password of
     your own
   - **Wi-Fi:** your network name and password
   - **SSH:** on, with **Use password authentication**

   <details>
   <summary>Use an SSH key instead (safer, no password at login)</summary>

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
      ends in `.pub`. Never share the file without `.pub`: it is your private key.

   Keep the Pi's password: the install script may still ask for it.

   Already set up with a password? Add your key from a Mac or Linux computer with
   `ssh-copy-id pi@audio.local`. Windows does not include that command.

   </details>

3. Write the card, connect the DAC to the Pi's **USB** port (not **PWR**), and
   start the Pi.
4. Wait a few minutes for the first start, then log in from your computer:

   ```bash
   ssh pi@audio.local
   ```

   Answer `yes` if it asks whether you trust the Pi, then type your password.
   Nothing appears while you type it. No answer from the Pi? See
   [Troubleshooting](#troubleshooting).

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
USB ID:       0d8c:0014
...
Check only: nothing was changed.
```

Install, with the name you want to see in the AirPlay menu:

```bash
bash install.sh --name "Living Room"
```

To let only people with a password play, add `--password`. The script asks you to
choose one:

```bash
bash install.sh --name "Living Room" --password
```

The script asks for your Pi's password if `sudo` needs it. On a Zero 2 W it takes about
4 minutes, plus the downloads. If the connection drops before the end, run it
again.

**It worked** when you see a line starting with `DONE`. The Pi then reboots, which
closes your connection. About a minute later, the name appears in the AirPlay
menu.

| Option          | What it does                                                             |
| --------------- | ------------------------------------------------------------------------ |
| `--name NAME`   | Name shown in the AirPlay menu (default: `Pi Speaker`)                   |
| `--card ID`     | Sound card to use: for more than one USB card, or a card that is not USB |
| `--password`    | Ask for a password that devices must give to play                        |
| `--no-password` | Remove the password                                                      |
| `--check`       | Show what would be used, change nothing                                  |
| `--no-reboot`   | Do not reboot at the end                                                 |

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

Unless you set a password, anyone on your network can play to the speaker.

## Tested DACs

| DAC                                       | USB ID      | Works | Notes                       |
| ----------------------------------------- | ----------- | ----- | --------------------------- |
| Plugable USB Audio Adapter (C-Media chip) | `0d8c:0014` | Yes   | The one this was built with |

Other USB DACs should work too: the script uses any USB sound card that can play.
Tried one? [Send a DAC report](https://github.com/sangallimarco/pi-zero-airplay2/issues/new?template=dac-report.yml),
whether it works or not, and it goes in this table.

## What the script changes

- Turns off the desktop, if there is one
- Installs build packages, then builds NQPTP and Shairport Sync in `~/src`
- Writes `/etc/shairport-sync.conf`, keeping the original as
  `shairport-sync.conf.orig` and, on later runs, your last version as `.bak`. Later
  runs keep your password, but not your other edits
- Sets the DAC to full level
- Masks PipeWire and WirePlumber for all users, so nothing else holds the DAC
- Turns off Wi-Fi power saving, which causes dropouts
- Starts `nqptp`, `shairport-sync` and `avahi-daemon` at boot

## Change the settings

On the Pi, edit the config, then restart the service:

```bash
sudo nano /etc/shairport-sync.conf
sudo systemctl restart shairport-sync
```

To set or change the password, add this line inside `general = { ... };`, or
change the one there. Do not use quotes, backslashes or dollar signs in it:

```text
password = "your-password";
```

It is stored as plain text, so do not reuse one from somewhere else. If you add it
by hand, also run
`sudo chown root:shairport-sync /etc/shairport-sync.conf && sudo chmod 640 /etc/shairport-sync.conf`
so other users on the Pi cannot read it. The script does this for you.

Every option is explained in `/etc/shairport-sync.conf.sample`.

## Troubleshooting

If you can't log in, start with the first three rows. Run the other commands on the
Pi.

| Problem                                  | Try                                                                                   |
| ---------------------------------------- | ------------------------------------------------------------------------------------- |
| `ssh` does not answer                    | Wait 2 minutes. Try `ssh -6`, or the IP address from your router's device list        |
| `Permission denied`                      | Check the username (`pi`) and password, or that Imager got the right `.pub` file      |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | Normal after writing the SD card again. On your computer: `ssh-keygen -R audio.local` |
| The install failed                       | Read `~/airplay-setup.log`, then run the script again                                 |
| Speaker missing from the menu            | Same network as your phone? `systemctl status nqptp shairport-sync`                   |
| Quiet at full volume                     | `alsamixer` on the Pi: raise the DAC's level, then `sudo alsactl store`               |
| No sound                                 | `aplay -l` lists the DAC? `alsamixer` shows it unmuted?                               |
| Dropouts or crackling                    | Move the Pi closer to the router; `vcgencmd get_throttled` should be `0x0`            |
| `output_device_error_19`                 | The DAC disconnected: check the cable, adapter and power supply                       |

Follow the live log on the Pi with `journalctl -u shairport-sync -f`.

## Undo

This turns the speaker off and gives the DAC back to the system. Run these on the
Pi. If you had the desktop, turn it back on first:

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
