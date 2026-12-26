# pi-zero-airplay2

Turn a Raspberry Pi Zero 2 W and a USB DAC into an AirPlay 2 speaker, with one
script. It builds and configures [Shairport Sync](https://github.com/mikebrady/shairport-sync)
and [NQPTP](https://github.com/mikebrady/nqptp).

## What you need

- Raspberry Pi Zero 2 W, a good 5 V power supply and a microSD card
- A USB DAC, plus a micro-USB to USB-A (OTG) adapter
- An amplifier or powered speakers
- A 2.4 GHz Wi-Fi network (the Zero 2 W has no 5 GHz)

Built on 64-bit Raspberry Pi OS (Debian 13 "trixie") with a C-Media USB DAC.

## 1. Prepare the Pi

1. Open [Raspberry Pi Imager](https://www.raspberrypi.com/software/) and choose
   **Raspberry Pi OS Lite (64-bit)**. The desktop version works too: the
   installer turns the desktop off.
2. In the Imager settings, set a hostname, a username, your Wi-Fi network, and
   turn on **SSH**. Avoid `audio` as the username: Linux already has a group with
   that name.
3. Write the card, connect the DAC to the Pi's **USB** port (not **PWR**), and
   start the Pi.
4. Log in from your computer:

   ```bash
   ssh <username>@<hostname>.local
   ```

## 2. Install

On the Pi, download the script:

```bash
curl -fLO https://github.com/sangallimarco/pi-zero-airplay2/releases/download/v0.1.0/install.sh
```

Check that it finds your DAC. This changes nothing:

```bash
bash install.sh --check
```

Install, with the name you want to see in the AirPlay menu:

```bash
bash install.sh --name "Living Room"
```

The script asks for your password if `sudo` needs it, and reboots the Pi when it
is done. The first install took about 4 minutes on a Zero 2 W. If the connection
drops, run it again.

| Option        | What it does                                                |
| ------------- | ----------------------------------------------------------- |
| `--name NAME` | Name shown in the AirPlay menu (default: `Pi Speaker`)      |
| `--card ID`   | Sound card to use, if there is more than one USB sound card |
| `--check`     | Show what would be used, change nothing                     |
| `--no-reboot` | Do not reboot at the end                                    |

### Or let Claude do it

Clone this repo on your computer, open it in [Claude Code](https://claude.com/claude-code)
and ask it to install the speaker on your Pi. [CLAUDE.md](CLAUDE.md) tells it how:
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

| Problem                       | Try                                                                        |
| ----------------------------- | -------------------------------------------------------------------------- |
| The install failed            | Read `~/airplay-setup.log`, then run the script again                      |
| Speaker missing from the menu | Same network as your phone? `systemctl status nqptp shairport-sync`        |
| No sound                      | `aplay -l` lists the DAC? `alsamixer` shows it unmuted?                    |
| Dropouts or crackling         | Move the Pi closer to the router; `vcgencmd get_throttled` should be `0x0` |
| `output_device_error_19`      | The DAC disconnected: check the cable, adapter and power supply            |

Follow the live log with `journalctl -u shairport-sync -f`.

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

## Undo

```bash
sudo systemctl disable --now shairport-sync nqptp
sudo systemctl --global unmask pipewire.socket pipewire.service \
  pipewire-pulse.socket pipewire-pulse.service wireplumber.service
sudo rm -f /etc/NetworkManager/conf.d/wifi-powersave.conf
sudo systemctl set-default graphical.target # only if you had the desktop
sudo reboot
```
