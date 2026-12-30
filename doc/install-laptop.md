# Install - Laptop

[Official Installation Guide](https://wiki.archlinux.org/title/Installation_guide)

# Prepare Installation

1. Lock UEFI with a secure password
2. Enable *Secure Boot*s *Setup Mode* for setting up secure boot. If not prepared correctly, it is impossible to add new certificates to secure boot.

```sh
localectl set-keymap neo
```

```sh
cat /sys/firmware/efi/fw_platform_size
```
If the command returns `64`, the system is booted in UEFI mode and has a 64-bit x64 UEFI.

# Prepare Storage

## Securely erase disk

**TODO read about** `nvme ...`

```sh
lsblk

cryptsetup open --type=plain --key-file=/dev/urandom /dev/… container

dd if=/dev/zero of=/dev/mapper/container status=progress bs=1M

cryptsetup close container
```

## Partitioning

![Vorschlag: Btrfs on LVM on LUKS](:/4b8c288482634494938554d58d867696)

```
                         Physical Disk
                        /             \
Partitions:          esp              env
                      |                |
Filesystem:         FAT32             LUKS
                                       |
Filesystem:                         btrfs:ARCH
                                 /    |     |    \
Mounted Subvolumes:          @root  @home  @swap  @snapshots
                             |
Nested Subvolumes:        tmp
                          var/cache
                          var/log
                          var/spool
                          var/tmp

```

```sh
lsblk

sgdisk -Z /dev/…
sgdisk \
    -n1:0:+4G -t1:ef00 -c1:esp
    -n2:0:-1G -t2:8304 -c2:env /dev/…

partprobe -s /dev/…
lsblk
```

Partition types:
1. `ef00` EFI System Partition
2. `ea00` XBOOTLDR Partition
3. `8300` Linux Filesystem
4. `8304` Linux Root (/)
6. `8302` Linux /home
7. `8200` Linux Swap
8. `8e00` Linux LVM
9. `8309` Linux LUKS

### Backup partition header

TODO

## Encryption - LUKS

```sh
cryptsetup luksFormat /dev/disk/by-partlabel/env
cryptsetup open       /dev/disk/by-partlabel/env root
```

Devices now available under **/dev/mapper/root**

### Backup LUKS header

TODO


## Formatting
```sh
mkfs.fat -n ESP -F 32 /dev/disk/by-partlabel/esp

mkfs.btrfs --label ARCH --metadata dup /dev/mapper/root
```



## btrfs Subvolumes
```sh
mount /dev/mapper/root /mnt

btrfs subvolume create -p \
/mnt/@{root,home,snapshots,swap} \
/mnt/@root/var/{cache,log,spool,tmp} \
/mnt/@root/tmp \

umount /mnt
```

## Mount

Be careful when mounting root with _nosuid_ (see [suid-free](https://wiki.archlinux.org/title/Security#SUID-free)

```sh
mount         -o nodev",nosuid",compress=zstd,noatime,subvol=@root      /dev/mapper/root /mnt
mount --mkdir -o nodev,nosuid,compress=zstd,noatime,subvol=@home      /dev/mapper/root /mnt/home
mount --mkdir -o nodev,nosuid,noexec,compress=zstd,noatime,subvol=@snapshots /dev/mapper/root /mnt/.snapshots
mount --mkdir -o nodev,nosuid,noexec,compress=no,noatime,subvol=@swap        /dev/mapper/root /mnt/.swap
mount --mkdir /dev/disk/by-partlabel/esp /mnt/efi
```

# Install Base System

## Network
### WLAN
```sh
iwctl station wlan0 scan
#iwctl station wlan0 get-networks
iwctl station wlan0 connect …
#iwctl station list
```

## Check System Clock

`timedatectl`



## Install Arch
```sh
# Needed?
reflector --country DE --age 12 --sort rate --protocol https --save /etc/pacman.d/mirrorlist

pacstrap -K -i /mnt \
    base base-devel \
    linux-hardened{,-headers} \
    linux-firmware \
    archlinux-keyring \
    (amd|intel)-ucode \
    btrfs-progs \
    "sudo" \ # not required when using `run0`
    sbctl \
    iwd \
    man less vi git
    …
```

## fstab

```sh
genfstab -U /mnt >> /mnt/etc/fstab
```

## efi

```sh
vim /mnt/etc/fstab

# … /efi  … fmask=0077,dmask=0077
# … /.swap … +nodatacow -compress=zstd:3 
# +/swap/swapfile none swap defaults 0 0
```

## Configure System

TODO: Test if --root-password is working

```sh
sed -i -e '/^#de_DE.UTF-8/s/^#//' /mnt/etc/locale.gen
sed -i -e '/^#en_US.UTF-8/s/^#//' /mnt/etc/locale.gen

arch-chroot /mnt locale-gen

systemd-firstboot --root=/mnt --reset

systemd-firstboot \
    --root=/mnt \
    --keymap=neo \
    --locale=en_US.UTF-8 \
    --locale-message=en_US.UTF-8 \
    --timezone=Europe/Berlin \
    --hostname=… \
    --setup-machine-id \
    --kernel-command-line="rd.luks.name=$(blkid -s UUID -o value /dev/disk/by-partlabel/env)=root root=/dev/mapper/root rootflags=subvol=root rd.luks.options=discard,password-echo=no rw" \
    --root-password=… \ # or root-password-file, or root-password-hash
    --welcome=false
```

kernel ccommand line may be placed in:
- `/etc/kernel/cmdline` (firstboot)
- `/etc/cmdline.d/*`

## Prepare Bootloader - systemd-boot

```
arch-chroot /mnt bootctl install
arch-chroot /mnt bootctl list
printf '%s\n' 'default @saved' 'timeout 3' > /mnt/efi/loader/loader.conf
```

systemd-boot detects uki automatically. No Entries needed.

## Kernel Image generation

Links:
- [mkinitcpio](https://wiki.archlinux.org/title/Mkinitcpio)

```sh
vim /mnt/etc/mkinitcpio.conf
```

```sh
MODULES=()
BINARIES=()
FILES=()

HOOKS=(
    base
    "systemd"    # or udev
	  autodetect
  	microcode
	  modconf
	  kms
	  "keyboard"
	  "sd-vconsole" # systemd: sd-vconsole/udev: keymap console
	  block
	  "sd-encrypt"  # systemd: sd-encrypt/udev: encrypt
	  filesystems
	  fsck
)
```

```
vim /mnt/etc/mkinitcpio.d/linux-hardened.preset
```

```sh
# mkinitcpio preset file for the 'linux' package

ALL_config="/etc/mkinitcpio.conf"
ALL_kver="/boot/vmlinuz-linux-hardened"
#ALL_kerneldest="/boot/vmlinuz-linux-hardened"

#PRESETS=('default')
PRESETS=('default' 'fallback')

#default_config="/etc/mkinitcpio.conf"
#default_image="/boot/initramfs-linuxthardened.img"
default_uki="/efi/EFI/Linux/arch-linux-hardened.efi"
default_options="--splash /usr/share/systemd/bootctl/splash-arch.bmp"

#fallback_config="/etc/mkinitcpio.conf"
#fallback_image="/boot/initramfs-linux-hardened-fallback.img"
fallback_uki="/efi/EFI/Linux/arch-linux-hardened-fallback.efi"
fallback_options="-S autodetect
```

Generate kernel image
```
mkinitcpio -P
```

## Swap

```sh
btrfs filesystem mkswapfile --size …g --uuid clear /mnt/.swap/swapfile

arch-chroot /mnt swapon /.swap/swapfile
```

# `reboot`
```
umount -R /mnt
reboot
```

# Setup

## Secure Boot
[arch wiki](https://wiki.archlinux.org/title/Unified_Extensible_Firmware_Interface/Secure_Boot#Assisted_process_with_sbctl)

```bash
pacman -S sbctl
sbctl status
sbctl enroll-keys -m -f
# systemctl reboot --firmware-setup
# enable setup mode
sbctl status
sbctl verify
sbctl sign-all -g
sbctl verify
systemctl reboot --firmware-setup
# disable setup mode
# enable secure boot
```

Einschalten des _systemd-boot-update.service_ alleine ist nicht ausreichend, weil dieser erst nach dem Neustart auslöst. Stattdessen sollte der folgende pacman-hook erstellt werden, der bei Aktualisierungen von _systemd_  auslöst, was zu Änderungen auf _/efi_ und _/boot_ führt und dann wiederum *sbctl-pacman-hook* auslöst, der die Signierung vornimmt.

```sh
mkdir /etc/pacman.d/hooks
vi    /etc/pacman.d/hooks/95-systemd-boot.hook
```

```toml
[Trigger]
Type = Package
Operation = Upgrade
Target = systemd

[Action]
Description = Gracefully upgrading systemd-boot...
When = PostTransaction
Exec = /usr/bin/systemctl restart systemd-boot-update.service
```

## TPM
TODO: Vorteil?


## WLAN

```bash
systemctl enable --now iwd systemd-networkd systemd-resolved

iwctl station wlan0 scan
#iwctl station wlan0 get-networks
iwctl station wlan0 connect …
#iwctl station list

ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
```

## `pacman`

```sh
vi /etc/pacman.conf
# VerbosPkgLists
# Color
```

### Mirrorlist autoupdate
```sh
pacman -S reflector

vi /etc/xdg/reflector/reflector.conf
# --save /etc/pacman.d/mirrorlist
# --country Germany
# --protocol https
# --latest 12
# --sort rate

systemctl enable --now reflector.timer
systemctl start reflector
```

### Auto Cleanup Cache
[arch wiki](https://wiki.archlinux.org/title/Pacman#Cleaning%20the%20package%20cache)

```
pacman -S pacman-contrib
systemctl enable paccache.timer
```

## Timesync
[arch wiki](https://wiki.archlinux.org/title/Systemd-timesyncd)

```
mkdir /etc/systemd/timesyncd.conf.d
vi    /etc/systemd/timesyncd.conf.d/local.conf
systemctl enable systemd-timesyncd
```

## Snapshots

### `snapper`

```sh
pacman -S snapper

umount /.snapshots
rmdir /.snapshots

# root is customizable
snapper --config 'root' create-config /

btrfs subvolume delete /.snapshots
mkdir /.snapshots

mount -o compress=zstd,noatime,subvol=@snapshots /.snapshots

vim /etc/snapper/configs/'root'
# TIMELINE_LIMIT_HOURLY=10
# TIMELINE_LIMIT_DAILY=7
# TIMELINE_LIMIT_WEEKLY=4
# TIMELINE_LIMIT_MONTHLY=0
# TIMELINE_LIMIT_QUARTERLY=0
# TIMELINE_LIMIT_YEARLY=0

systemctl enable --now snapper-timeline.timer snapper-cleanup.timer
```

### `snap-pac`
```sh
pacman -S snap-pac

vim /etc/snap-pac.ini
# [root]
```

## hibernate
**Not supported in _linux-hardened_**

**Not complete**

```sh
btrfs inspect-internal map-swapfile -r /.swap/swapfile >> /sys/power/resume_offset

vim /etc/mkinitcpio.conf
```

```sh
HOOKS=(
    …
	  filesystems
    "resume"
	  fsck
)
```



# Security
https://wiki.archlinux.org/title/Security
TODO: read further suid-free, umask, pam

## Firewall
```sh
pacman -S nftables
systemctl enable --now nftables
```

## ACPI
**TODO**

See ACPI Events (systemd)

```sh
pacman -S acpid acpi
```

## quiet boot
Adding `quiet` to *cmdline* to show less info, and slightly faster boot time

```bash
vim /etc/kernel/cmdline
# … rw quiet
```

## fingerprint reader


# Misc
## Graphics
*see [https://wiki.archlinux.org/]

```
pacman -S mesa
```

## bluetooth
```
pacman -S bluez bluez-utils
systemctl enable --now bluetooth
```

## Audio
```
pacman -S pipewire wireplumber
#? pacman -S pipewire-pulse
```

# Desktop Environment

## Login Manager
```sh
pacman -S greetd greetd-tuigreet

sudoedit /etc/greetd/config.toml
# command = "tuigreet --remember --remember-user-session"

systemctl enable --now greetd
```

## tools
```sh
pacman -S
    nwg-displays \
    nwg-look \
    grim \
    slurp \
    wl-clipboard \
    playerctl \
    mpd mpd-mpris \
    mpv mpv-mpris \
    brightnessctl
```

## Hyprland
```sh
pacman -S \
    uwsm \
    hyprland \
    xdg-desktop-portal-hyprland \
    hypridle \
    hyprlock \
    hyprpaper \
    kanshi
```

# Install AUR Helper: Paru

⚠️ **Not** as root!

```sh
cd "$(mktemp -d)"
git clone 'https://aur.archlinux.org/paru.git' paru
makepkg --dir paru --syncdeps --rmdeps --install
```

# …
pacman -S rsync
