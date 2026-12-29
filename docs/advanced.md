# Advanced

For people who want to change something or know how it works. To set up a speaker,
the [README](../README.md) is all you need. Unless it says otherwise, run these
commands on the Pi, after logging in with `ssh pi@audio.local`.

## Options

Run the script on the Pi (`ssh pi@audio.local`) to use these. With `--name`,
`--password` or `--no-password`, it does not ask its questions:

```bash
bash install.sh --name "Living Room" --password
```

| Option          | What it does                                                                |
| --------------- | --------------------------------------------------------------------------- |
| `--name NAME`   | Name shown in the AirPlay menu (default: the current name, or `Pi Speaker`) |
| `--card ID`     | Sound card to use: for more than one USB card, or a card that is not USB    |
| `--password`    | Ask for a password that devices must give to play                           |
| `--no-password` | Remove the password                                                         |
| `--check`       | Show the sound card's details, change nothing                               |
| `--no-reboot`   | Do not reboot at the end                                                    |

## Log in with an SSH key

Safer than a password, and nothing to type at login.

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

## Let Claude do it

On your computer, get this repo and open it in
[Claude Code](https://claude.com/claude-code):

```bash
git clone https://github.com/sangallimarco/pi-zero-airplay2.git
cd pi-zero-airplay2
claude
```

Then ask it to install the speaker on your Pi. [CLAUDE.md](../CLAUDE.md) tells it how:
it checks the Pi and the DAC first, and asks before it changes anything.

## What the script changes

- Turns off the desktop, if there is one
- Installs build packages, then builds NQPTP and Shairport Sync in `~/src`
- Writes `/etc/shairport-sync.conf`, keeping the original as
  `shairport-sync.conf.orig` and, on later runs, your last version as `.bak`. Later
  runs keep the name and password, but not your other edits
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
