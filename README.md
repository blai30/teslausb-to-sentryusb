# teslausb-to-sentryusb

Migrate a Raspberry Pi from [teslausb](https://github.com/marcone/teslausb) to [Sentry USB](https://github.com/Sentry-Six/Sentry-USB-Rusty) without losing your dashcam footage, music, or settings.

If your footage is on an external drive, the drive is reused as is and nothing gets copied. If everything is on the SD card, your footage gets backed up to your computer first and copied back after you flash Sentry USB.

This hasn't been tested on a real Pi in its current form yet. It's based on the scripts I used for my own migration (Pi 4B with a 1 TB Samsung T7). Please open an issue and let me know how it went.

## Requirements

- Linux, macOS, or Windows (Git Bash or WSL) with bash, ssh, and tar
- ssh key login to the Pi as a user with sudo
- Pi 4B, Pi 5, Pi Zero 2 W, or Pi 3A+
- A new SD card for Sentry USB (keep the teslausb card as a backup)
- SD-only: enough free space on your computer for all your footage

## Usage

Run `check` first. It shows your setup and prints the steps for your install:

    ./migrate check pi@teslausb

For SD-only installs, add the folder to back up to. `check` tells you how much space you need:

    ./migrate check pi@teslausb ~/teslacam-backup

The new Pi keeps your hostname if you set one in teslausb. Otherwise it's `sentryusb` (used in the examples below).

### External drive

1. Run `./migrate prepare pi@teslausb`. This saves `sentryusb.conf` and shuts down the Pi.
2. Flash Sentry USB onto a new SD card.
3. Boot the Pi with the same drive attached and upload `sentryusb.conf` in the setup wizard.
4. Wait for setup to finish, then [set up ssh](#new-host-key) for the new card.
5. Run `./migrate finish pi@sentryusb`.

### SD card only

1. Run `./migrate backup pi@teslausb ~/teslacam-backup`. If it stops partway, just run it again.
2. Run `./migrate prepare pi@teslausb`. This saves `sentryusb.conf` and shuts down the Pi.
3. Flash Sentry USB onto a new SD card (at least as big as the old one).
4. Boot the Pi and upload `sentryusb.conf` in the setup wizard.
5. Wait for setup to finish, then [set up ssh](#new-host-key) for the new card.
6. Run `./migrate restore pi@sentryusb ~/teslacam-backup`. If it stops partway, just run it again.
7. Run `./migrate finish pi@sentryusb`.

If you drove after the backup, run `backup` again before `prepare`. It only copies the new clips.

### New host key

The new card has a new ssh host key and none of your keys. Run this before `restore` or `finish`:

    ssh-keygen -R sentryusb
    ssh-copy-id pi@sentryusb

### Options

- `-i KEY` ssh key to use
- `-o OPTION` extra ssh option, can be repeated (eg. `-o Port=2222`)

## Notes

- `sentryusb.conf` has your Wi-Fi and archive passwords. Don't share it.
- Don't change the `*_SIZE` values in `sentryusb.conf`. Sentry USB recreates (and empties) any disk image that doesn't match its size.
- `restore` also copies your Saved and Sentry clips and the last hour of RecentClips to the drive the car sees.
- If sudo asks for a password, you only type it once. The tool adds a temporary rule in `/etc/sudoers.d/zz-teslausb-migrate` and removes it when it's done.
- `finish` might list snapshots that still need links. Sentry USB catches up on those over its next few snapshots, or you can reboot the Pi and run `finish` again.
- Encrypted clips aren't supported (Sentry USB can't read them).
- Installing Sentry USB on the teslausb SD card isn't supported. Use a new card.

## License

MIT
