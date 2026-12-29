# pi-zero-airplay2

[![Tests](https://github.com/sangallimarco/pi-zero-airplay2/actions/workflows/test.yml/badge.svg)](https://github.com/sangallimarco/pi-zero-airplay2/actions/workflows/test.yml)

![A Raspberry Pi Zero 2 W with a USB DAC strapped on top, sitting on a guitar amplifier](docs/speaker.jpg)

_A Pi Zero 2 W under a Plugable USB DAC, turning a guitar amp into an AirPlay 2 speaker._

Turn a Raspberry Pi Zero 2 W and a USB DAC into an AirPlay 2 speaker, with one
script. It builds and configures [Shairport Sync](https://github.com/mikebrady/shairport-sync)
and [NQPTP](https://github.com/mikebrady/nqptp).

Use it to make a Raspberry Pi an AirPlay 2 receiver for old speakers or a hi-fi, as
a DIY alternative to an AirPort Express.

Already have a Pi running with SSH? Go to [Install](#2-install), and use your
own username and hostname in the command.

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

3. Write the card, connect the DAC to the Pi's **USB** port (not **PWR**), and
   start the Pi.
4. Wait a few minutes for the first start.

## 2. Install

On your computer, open Terminal (Mac, Linux) or PowerShell (Windows), paste this
and press Enter:

```bash
ssh -t pi@audio.local "curl -fLO https://github.com/sangallimarco/pi-zero-airplay2/releases/latest/download/install.sh && bash install.sh"
```

1. Type `yes` if it asks whether you trust the Pi, then your Pi password. Nothing
   appears while you type a password. It may ask for the same one again later.
2. Choose the speaker's name, and a password to play if you want one. Press Enter to
   skip either.

Then wait: it takes about 4 minutes on a Zero 2 W, plus the downloads. **It worked**
when you see a line starting with `DONE`. The Pi restarts, and about a minute later
the name appears in the AirPlay menu.

Something went wrong? Run the same command again, or see
[Troubleshooting](#troubleshooting).

## 3. Play

**Turn your amplifier down first**: the DAC is set to full level, and AirPlay
controls the volume. Pick the speaker in the AirPlay menu on an iPhone, iPad or
Mac, then raise the volume slowly.

Unless you set a password, anyone on your network can play to the speaker.

## Troubleshooting

If you can't log in, start with the first three rows. Run the other commands on the
Pi.

| Problem                                  | Try                                                                                   |
| ---------------------------------------- | ------------------------------------------------------------------------------------- |
| `ssh` does not answer                    | Wait 2 minutes. Try `ssh -6`, or the IP address from your router's device list        |
| `Permission denied`                      | Check the username (`pi`) and password, or that Imager got the right `.pub` file      |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | Normal after writing the SD card again. On your computer: `ssh-keygen -R audio.local` |
| `no USB sound card found`                | Is the DAC in the Pi's **USB** port, not **PWR**? Try another adapter                 |
| The install failed                       | Read `~/airplay-setup.log`, then run the script again                                 |
| Speaker missing from the menu            | Same network as your phone? `systemctl status nqptp shairport-sync`                   |
| Quiet at full volume                     | `alsamixer` on the Pi: raise the DAC's level, then `sudo alsactl store`               |
| No sound                                 | `aplay -l` lists the DAC? `alsamixer` shows it unmuted?                               |
| Dropouts or crackling                    | Move the Pi closer to the router; `vcgencmd get_throttled` should be `0x0`            |
| `output_device_error_19`                 | The DAC disconnected: check the cable, adapter and power supply                       |

Follow the live log on the Pi with `journalctl -u shairport-sync -f`.

## Tested DACs

| DAC                                               | USB ID      | Works | Notes                       |
| ------------------------------------------------- | ----------- | ----- | --------------------------- |
| Plugable USB Audio Adapter (C-Media HS-100B chip) | `0d8c:0014` | Yes   | The one this was built with |

Buying one? A DAC with the same **C-Media HS-100B** chip is the safest choice. For
example, UGREEN lists it for its
[USB sound card](https://www.amazon.co.uk/dp/B01N905VOY), though nobody has tried that
one with this project yet.

Other USB DACs should work too: the script uses any USB sound card that can play.
Tried one? [Send a DAC report](https://github.com/sangallimarco/pi-zero-airplay2/issues/new?template=dac-report.yml),
whether it works or not, and it goes in this table.

## More

[Advanced](docs/advanced.md) covers the script's options, SSH keys, installing with
Claude, what the script changes, changing the settings, undoing it and the tests.

## Licence

[MIT](LICENSE). Shairport Sync and NQPTP are separate projects with their own
licences.
