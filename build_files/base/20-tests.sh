#!/usr/bin/bash

echo "::group:: ===$(basename "$0")==="

set -eoux pipefail

# We need to have the ublue-os signing keys on the image!
# Published images without these keys won't be able to pull ghcr.io/ublue-os/*
# and can therefore not update!
# https://github.com/ublue-os/main/blob/963609eaf01f7c2bb1a76821fe6d0ec269d2df25/build_files/install.sh#L56
# https://github.com/ublue-os/packages/tree/1f77c7e7faa9ebad120609a10d79e0412376c3b7/packages/ublue-os-signing/src

KEY1=$(jq -r '.transports.docker."ghcr.io/ublue-os"[0].keyPaths[0]' /etc/containers/policy.json)
BACKUP_KEY=$(jq -r '.transports.docker."ghcr.io/ublue-os"[0].keyPaths[1]' /etc/containers/policy.json)
KEY1_SHA256="af78ecfda6eb21c35195af3739341715e9cfc3f2f5911dd9c10b0670547bf6e8"
BACKUP_KEY_SHA256="b723467015ba562d40b4645c98c51c65d8254bb59444f6e9962debcfe2315da0"

echo "${KEY1_SHA256}  ${KEY1}" | sha256sum -c -
echo "${BACKUP_KEY_SHA256}  ${BACKUP_KEY}" | sha256sum -c -

for i in bin/ujust share/ublue-os/just/{00-entry.just,apps.just,default.just,system.just,update.just,} ; do
   stat /usr/$i
done

test -f /usr/share/ublue-os/homebrew/fonts.Brewfile

# ChairLift: the image half of the projectbluefin/tap chairlift cask on
# non-DX images, and none of it on DX images
CHAIRLIFT_FILES=(
    /usr/bin/chairlift-helper
    /usr/bin/brew-preinstall
    /usr/libexec/brew-preinstall
    /usr/libexec/bootc-update-stage
    /usr/lib/systemd/user/brew-preinstall.service
    /usr/lib/systemd/user-preset/01-brew-preinstall.preset
    /usr/share/glib-2.0/schemas/io.projectbluefin.chairlift.livery.gschema.xml
    /usr/share/glib-2.0/schemas/io.projectbluefin.chairlift.updates.gschema.xml
    /usr/share/glib-2.0/schemas/io.projectbluefin.chairlift.firstrun.gschema.xml
    /usr/share/glib-2.0/schemas/io.projectbluefin.chairlift.printers.gschema.xml
    /usr/share/polkit-1/actions/io.projectbluefin.chairlift.ublue.policy
    /usr/share/polkit-1/actions/io.projectbluefin.chairlift.bootc.policy
    /usr/share/applications/io.projectbluefin.chairlift.desktop
    /usr/share/ublue-os/homebrew/preinstall.d/chairlift.Brewfile
    /usr/share/chairlift/config.yml
    /usr/share/chairlift/channels.yml
)
if [[ "${IMAGE_FLAVOR}" != "dx" ]]; then
    for i in "${CHAIRLIFT_FILES[@]}"; do
        test -f "$i"
    done
    test -x /usr/bin/chairlift-helper
    test -x /usr/libexec/brew-preinstall
    grep -qx 'cask "projectbluefin/tap/chairlift"' /usr/share/ublue-os/homebrew/preinstall.d/chairlift.Brewfile
    test "$(systemctl --global is-enabled brew-preinstall.service)" = enabled
    grep -aq io.projectbluefin.chairlift /usr/share/icons/hicolor/icon-theme.cache
else
    for i in "${CHAIRLIFT_FILES[@]}"; do
        test ! -e "$i"
    done
    # Only ChairLift's own Brewfile is checked: other preinstall.d Brewfiles
    # may ship on every image, but nothing runs them on DX.
    if systemctl --global is-enabled brew-preinstall.service; then
        echo "brew-preinstall.service is enabled on a DX image"
        exit 1
    fi
    if gsettings list-schemas | grep -q io.projectbluefin.chairlift; then
        echo "ChairLift schemas are compiled into a DX image"
        exit 1
    fi
fi

# Compass is no longer shipped on any image. brew-preinstall removes the
# formula from existing installs once its Brewfile is gone.
COMPASS_FILES=(
    /usr/lib/systemd/user/compass.service
    /usr/lib/systemd/user-preset/01-compass.preset
    /usr/share/ublue-os/homebrew/preinstall.d/compass.Brewfile
    /usr/share/glib-2.0/schemas/zz1-bluefin-compass.gschema.override
    /etc/dconf/db/distro.d/07-bluefin-compass
)
for i in "${COMPASS_FILES[@]}"; do
    test ! -e "$i"
done
if systemctl --global is-enabled compass.service; then
    echo "compass.service is enabled"
    exit 1
fi
compass_wants=$(find /etc/systemd/user /usr/lib/systemd/user -path '*.wants/*' -name compass.service)
if [[ -n "${compass_wants}" ]]; then
    echo "compass.service is wanted by a user target: ${compass_wants}"
    exit 1
fi
if [[ -d /usr/share/ublue-os/homebrew/preinstall.d ]] &&
    grep -rliE 'compass|experimental-tap' /usr/share/ublue-os/homebrew/preinstall.d; then
    echo "A preinstall.d Brewfile installs Compass or uses the experimental tap"
    exit 1
fi
# Assigned first so a gsettings failure fails the build under set -e.
enabled_extensions=$(gsettings get org.gnome.shell enabled-extensions)
if [[ "${enabled_extensions}" == *compass* ]]; then
    echo "Compass is in the default enabled-extensions"
    exit 1
fi
custom_keybindings=$(gsettings get org.gnome.settings-daemon.plugins.media-keys custom-keybindings)
if [[ "${custom_keybindings}" == *compass* ]]; then
    echo "Compass is in the default custom-keybindings"
    exit 1
fi

# If this file is not on the image bazaar will automatically be removed from users systems :(
# See: https://docs.flatpak.org/en/latest/flatpak-command-reference.html#flatpak-preinstall
test -f /usr/share/flatpak/preinstall.d/bazaar.preinstall

# Make sure this garbage never makes it to an image
test -f /usr/lib/systemd/system/flatpak-add-fedora-repos.service && false

IMPORTANT_PACKAGES=(
    distrobox
    fish
    flatpak
    mutter
    papers-thumbnailer
    pipewire
    gnome-shell
    ptyxis
    gdm
    systemd
    tailscale
    toolbox
    uupd
    wireplumber
    zsh
)

for package in "${IMPORTANT_PACKAGES[@]}"; do
    rpm -q "${package}" >/dev/null || { echo "Missing package: ${package}... Exiting"; exit 1 ; }
done

# these packages are supposed to be removed
# and are considered footguns
UNWANTED_PACKAGES=(
    fedora-logos
    firefox
    gnome-software
    gnome-software-rpm-ostree
    gnome-system-monitor
    podman-docker
)

for package in "${UNWANTED_PACKAGES[@]}"; do
    if rpm -q "${package}" >/dev/null 2>&1; then
        echo "Unwanted package found: ${package}... Exiting"; exit 1
    fi
done

if [[ "${IMAGE_NAME}" =~ nvidia ]]; then
  NV_PACKAGES=(
      libnvidia-container-tools
      kmod-nvidia
      nvidia-driver-cuda
)
  for package in "${NV_PACKAGES[@]}"; do
      rpm -q "${package}" >/dev/null || { echo "Missing NVIDIA package: ${package}... Exiting"; exit 1 ; }
  done
fi

IMPORTANT_UNITS=(
    flatpark-filter-copy.path
    flatpark-metadata-sync.timer
    rpm-ostree-countme.timer
    tailscaled.service
    ublue-clear-vt.service
    ublue-system-setup.service
    uupd.timer
  )

for unit in "${IMPORTANT_UNITS[@]}"; do
    if ! systemctl is-enabled "$unit" 2>/dev/null | grep -q "^enabled$"; then
        echo "${unit} is not enabled"
        exit 1
    fi
done

# ublue-clear-vt.service runs this when it stops
test -x /usr/libexec/ublue-clear-vt

# flatpark-filter-copy.path starts this to copy the FlatPark filter where
# sandboxed app stores (Bazaar) can read it
test -f /usr/lib/systemd/system/flatpark-filter-copy.service
grep -qx 'Filter=/usr/share/flatpak/flatpark.filter' /usr/share/flatpak/remotes.d/flatpark.flatpakrepo
test -f /usr/share/flatpak/flatpark.filter

# flatpark-metadata-sync.timer starts this to sync the FlatPark remote metadata
# as root, so Bazaar does not have to (its sandboxed UpdateRemote call fails)
test -f /usr/lib/systemd/system/flatpark-metadata-sync.service
flatpak remote-modify --help | grep -- '--update-metadata' >/dev/null

# luks-tpm2-autounlock (ujust toggle-tpm2) must bind the TPM2 enrollment to
# PCR 7. An empty PCR set lets any OS booted on the machine unseal the key.
grep -qF -- '--tpm2-pcrs=7 ' /usr/bin/luks-tpm2-autounlock
if grep -qF -- "--tpm2-pcrs=''" /usr/bin/luks-tpm2-autounlock; then
    echo "luks-tpm2-autounlock enrolls the TPM2 key with no PCRs"
    exit 1
fi

# mcelog.service must be skipped, not failed, on CPUs mcelog does not support
# (AMD family 0x10 and newer, Hygon). The drop-in asks "mcelog
# --is-cpu-supported"; an unknown option also exits 1 and would skip it on
# every CPU, so make sure the shipped mcelog still has that flag.
test -f /usr/lib/systemd/system/mcelog.service.d/skip-unsupported-cpu.conf
if rpm -q mcelog >/dev/null; then
    mcelog --help 2>&1 | grep -- '--is-cpu-supported' >/dev/null
fi

# Dirty Wrap (CVE-2026-145930) stopgap: modprobe must refuse the tls module
# until the image ships a kernel with the fix. modprobe -c shows the rules in
# effect, so a same-name dirtywrap.conf that masks this one fails here too.
test -f /usr/lib/modprobe.d/dirtywrap.conf
modprobe -c | grep -x 'install tls /bin/false' >/dev/null
# The rule must also be in every initramfs in the image (19-initramfs.sh
# builds them): a NIC driver the initramfs loads would otherwise bring tls in
# before it applies. Every one found must have it, and there must be one.
initramfs_found=0
for img in /usr/lib/modules/*/initramfs.img; do
    [[ -e "$img" ]] || continue
    initramfs_found=1
    lsinitrd -f usr/lib/modprobe.d/dirtywrap.conf "$img" | grep -x 'install tls /bin/false' >/dev/null
done
test "$initramfs_found" -eq 1

echo "::endgroup::"
