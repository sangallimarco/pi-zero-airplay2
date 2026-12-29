# Instructions for Claude

This repo turns a Raspberry Pi with a USB DAC into an AirPlay 2 speaker.
`install.sh` does the work and runs **on the Pi**, not on the user's computer.
`README.md` has the hardware list and the SD card steps. `docs/advanced.md` has the
options, the settings and how to undo the install.

## Installing it for someone

1. **Ask for what you don't know:** the Pi's username and hostname (or IP
   address; the README suggests `pi` and `audio.local`), and the name to show in the AirPlay menu. If the card is not
   written yet, take them through "Prepare the Pi" in the README first.
2. **Check that you can log in.** If you are already on the Pi, skip the SSH and
   `scp` parts below.

   ```bash
   ssh -o BatchMode=yes -o ConnectTimeout=10 USER@HOST 'uname -m; . /etc/os-release; echo "$PRETTY_NAME"'
   ```

   If the key is refused, ask the user to set up SSH keys, or to run the commands
   themselves. If the host does not answer, try `HOST.local`, then `ssh -6`: IPv4
   can fail while IPv6 works.

3. **Copy the script and check the sound card.** This changes no settings:

   ```bash
   scp install.sh USER@HOST:
   ssh USER@HOST 'bash install.sh --check --name "NAME"'
   ```

   With no USB card, ask the user to plug the DAC in. With more than one, ask
   which to use and pass `--card ID`.

4. **Tell the user what will happen, and wait for a yes.** The script turns off
   the desktop, masks PipeWire, sets the DAC to full level, replaces
   `/etc/shairport-sync.conf` (keeping a backup) and reboots the Pi. If Shairport
   Sync already runs (`systemctl is-active shairport-sync`), say so: they may only
   want a setting changed.
   Also ask whether the speaker needs a password. Without one, anyone on the
   network can play to it.
5. **Install.** See if `sudo` needs a password:

   ```bash
   ssh USER@HOST 'sudo -n true && echo no password needed'
   ```

   - No password needed: run the command below yourself. It takes 4 minutes or
     more, so run it in the background.
   - Password needed: give the user the command to run in their own terminal.
     Never ask for the password in the chat, and never put it in a command.

   ```bash
   ssh -t USER@HOST 'bash install.sh --name "NAME"'
   ```

   If they want a speaker password, give them this command with `--password` added
   and let them run it: the script asks them for it. Never ask for it in the chat.
   Later runs keep it.

   It ends with `DONE`, then the connection drops because the Pi reboots. If it
   stopped early, read `~/airplay-setup.log` on the Pi, fix the cause and run it
   again: that is safe.

6. **Check it after the reboot** (allow about a minute):

   ```bash
   ssh USER@HOST 'tail -n 3 ~/airplay-setup.log; systemctl is-active nqptp shairport-sync avahi-daemon; shairport-sync -V; journalctl -u shairport-sync -b --no-pager | tail'
   ```

   All three services should be `active`, and the version should contain
   `AirPlay2`. The log is added to on every run, so check that its `DONE` is from
   this one.

7. **Ask the user to play something.** Tell them to turn the amplifier down
   first, because the DAC is at full level. Running services do not prove there
   is sound: only the user can confirm that.

To change only the name or the card later, edit `/etc/shairport-sync.conf` and
restart `shairport-sync`. There is no need to install again.

## Changing this repo

- Run `bash tests/run.sh` after every change to `install.sh`. It uses a fake
  system and is safe on any computer.
- `tests/build.sh` does a real install in a container. Never run it directly on a
  computer: the Docker command is at the top of the file.
- Also run `shellcheck install.sh tests/*.sh`.
- Upstream versions are pinned by commit at the top of `install.sh`. When you
  change one, update `tests/run.sh` too and run the build test.
- Never commit IP addresses, usernames, Wi-Fi details or logs from a real Pi.
