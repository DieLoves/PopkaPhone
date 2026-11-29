#!/bin/bash
# Build boot.img and the device tarball for spes in WSL, then (with "image") ubuntu.img.
#   port/xiaomi-spes/build.sh              kernel + boot.img + device_spes.tar.xz  -> $WORK/out
#   port/xiaomi-spes/build.sh image        the same, then ubuntu.img (downloads UT 24.04-2.x rootfs and the
#                                          Halium 11 system; the generic scripts use sudo for losetup/mount)
#   port/xiaomi-spes/build.sh image-only   only ubuntu.img from the existing device_spes.tar.xz. Run it as
#                                          WSL root with SPES_HOME=/home/<user>/popkaphone-spes, so the
#                                          kernel objects never become root-owned.
# Work dir: $SPES_WORK (default ~/popkaphone-spes/ut-build). Nothing is cloned for the kernel or Clang:
# the tested kernel tree and toolchain from ~/popkaphone-spes are copied in, the generic tools are pinned.
# ubuntu.img and the big downloads go to $SPES_IMG_DIR (default: downloads/spes/ut-image of the project on D:).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SPES="${SPES_HOME:-$HOME/popkaphone-spes}"
WORK="${SPES_WORK:-$SPES/ut-build}"
TOOLS_REPO=https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools.git
TOOLS_REV=d1df556          # main on 21.11.2026
KERNEL_SRC="$SPES/kernel-5483eeae"            # 5483eeae + real-kernel-metadata.patch (uncommitted in the tree)
HALIUM_CONFIG="$SPES/kernel/arch/arm64/configs/halium.config"
CLANG="$SPES/clang-r416183b"
MODE="${1:-}"

mkdir -p "$WORK/downloads" "$WORK/out"
DL="$WORK/downloads"
PORT="$WORK/port"

build_device_tarball() {
    # generic adaptation tools, pinned
    if [ ! -d "$WORK/tools" ]; then
        git clone -q "$TOOLS_REPO" "$WORK/tools"
    fi
    git -C "$WORK/tools" checkout -q "$TOOLS_REV"

    # kernel tree: a copy, so the build never touches the tested tree; halium.config next to the defconfigs
    if [ ! -d "$DL/kernel-spes" ]; then
        echo "copying kernel tree $KERNEL_SRC"
        rsync -a --exclude .git "$KERNEL_SRC/" "$DL/kernel-spes/"
        cp "$HALIUM_CONFIG" "$DL/kernel-spes/arch/arm64/configs/halium.config"
    fi

    # the port's kernel patches (kernel-patches/*.patch, -p1), applied to the copy once:
    # one that already reverses cleanly is in place
    local p
    for p in "$HERE"/kernel-patches/*.patch; do
        [ -e "$p" ] || continue
        if patch -d "$DL/kernel-spes" -p1 -R -s -f --dry-run < "$p" >/dev/null 2>&1; then
            echo "kernel patch in place: $(basename "$p")"
        else
            echo "applying kernel patch: $(basename "$p")"
            patch -d "$DL/kernel-spes" -p1 -s -N < "$p"
        fi
    done

    # Clang r416183b where setup_repositories.sh looks for it (linux-x86/clang-<rev>): hard links, no clone
    if [ ! -d "$DL/linux-x86/clang-r416183b" ]; then
        mkdir -p "$DL/linux-x86"
        cp -al "$CLANG" "$DL/linux-x86/clang-r416183b"
    fi

    # GCC is not used (Clang + LLVM binutils, as for the tested kernel): empty dirs stop the clones
    mkdir -p "$DL/aarch64-linux-android-4.9/bin" "$DL/arm-linux-androideabi-4.9/arm-linux-androideabi/bin"

    # The tree's dtbo.img rule calls "python" (scripts/dtc/libfdt/mkdtboimg.py); Ubuntu 26.04 has python3 only
    mkdir -p "$WORK/bin"
    ln -sf /usr/bin/python3 "$WORK/bin/python"
    export PATH="$WORK/bin:$PATH"

    # Same toolchain setup as the tested build: LLVM=1 LLVM_IAS=1, GNU triples for the binutils names.
    export LLVM=1 LLVM_IAS=1
    export CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_ARM32=arm-linux-gnueabi- CROSS_COMPILE_COMPAT=arm-linux-gnueabi-

    # The port is copied to the Linux file system: modes and symlinks that NTFS (/mnt/d) cannot keep
    rm -rf "$PORT"
    rsync -a --exclude build.sh --exclude tools --exclude kernel-patches "$HERE/" "$PORT/"
    local S="$PORT/overlay/system"
    find "$S" -type d -exec chmod 755 {} +
    find "$S" -type f ! -path "*/sbin/*" -exec chmod 644 {} +
    chmod 755 "$S/usr/local/sbin/spes-usbnet" "$S/usr/local/sbin/spes-wlan" "$S/usr/local/sbin/spes-timefix" \
        "$S/usr/local/sbin/spes-autosuspend"
    chmod 750 "$S/etc/sudoers.d"
    chmod 440 "$S/etc/sudoers.d/90-spes-phablet"
    # Units and drop-ins live in /usr/lib/systemd/system, which belongs to the image. On Ubuntu Touch
    # /etc/systemd/system is a "synced" writable path on userdata (/etc/system-image/writable-paths):
    # the image's files are copied there only when missing, so a changed unit there never reaches
    # the phone with a reflash (spes-usbnet.service stayed at its 28.11 version, 29.11.2026).
    local W="$S/usr/lib/systemd/system/multi-user.target.wants"
    mkdir -p "$W"
    ln -sf ../spes-usbnet.service "$W/spes-usbnet.service"
    ln -sf ../spes-wlan.service "$W/spes-wlan.service"
    ln -sf ../spes-timefix.service "$W/spes-timefix.service"
    ln -sf ../spes-autosuspend.service "$W/spes-autosuspend.service"
    ln -sf ../ssh.service "$W/ssh.service"
    # masks stay in /etc (their contents never change); git keeps no empty directory
    mkdir -p "$S/etc/systemd/system"
    ln -sf /dev/null "$S/etc/systemd/system/usb-moded.service"   # spes-usbnet owns the gadget
    # would disable ssh.service if the Android property persist.service.ssh is "false"
    ln -sf /dev/null "$S/etc/systemd/system/ssh-property-migration.service"

    cd "$PORT"
    "$WORK/tools/build.sh" -b "$WORK" -o "$WORK/out"
}

build_ubuntu_img() {
    # The WSL disk lives on C:, which filled up on 28.11.2026: downloads, the 5 GiB rootfs.img and
    # system.img go to D:. A loop-mounted ext4 image on /mnt/d keeps Linux modes and owners (checked on
    # 29.11.2026); only the rootfs unpack/repack in $WORK/ota needs the Linux file system.
    local IMG="${SPES_IMG_DIR:-/mnt/d/Workspace/projects/PopkaPhone/downloads/spes/ut-image}"
    local OTA="$WORK/ota"
    mkdir -p "$IMG/cache"
    # Same URLs as prepare-fake-ota.sh at $TOOLS_REV (24.04-2.x rootfs, Halium 11 generic system);
    # A cached file that passes its integrity test is kept (delete it to fetch the newest build);
    # otherwise wget -c resumes. prepare-fake-ota.sh skips files that already exist.
    local ROOTFS_URL='https://ci.ubports.com/job/ubuntu-touch-rootfs/job/ubports%252F24.04-2.x/lastSuccessfulBuild/artifact/ubuntu-touch-android9plus-rootfs-arm64.tar.gz'
    local HALIUM_URL='https://ci.ubports.com/job/UBportsCommunityPortsJenkinsCI/job/ubports%252Fporting%252Fcommunity-ports%252Fjenkins-ci%252Fgeneric_arm64/job/halium-11.0/lastSuccessfulBuild/artifact/halium_halium_arm64.tar.xz'
    local ROOTFS_TGZ="$IMG/cache/ubuntu-touch-android9plus-rootfs-arm64.tar.gz"
    local HALIUM_TXZ="$IMG/cache/halium_halium_arm64.tar.xz"
    if ! gzip -t "$ROOTFS_TGZ" 2>/dev/null; then
        wget -q --show-progress --progress=dot:giga -c "$ROOTFS_URL" -P "$IMG/cache"
        gzip -t "$ROOTFS_TGZ"
    fi
    if ! xz -t "$HALIUM_TXZ" 2>/dev/null; then
        wget -q --show-progress --progress=dot:giga -c "$HALIUM_URL" -P "$IMG/cache"
        xz -t "$HALIUM_TXZ"
    fi

    rm -rf "$OTA"
    mkdir -p "$OTA"
    ln -s "$IMG/cache/ubuntu-touch-android9plus-rootfs-arm64.tar.gz" "$OTA/"
    ln -s "$IMG/cache/halium_halium_arm64.tar.xz" "$OTA/"
    cd "$PORT"
    "$WORK/tools/prepare-fake-ota.sh" "$WORK/out/device_spes.tar.xz" "$OTA"
    # prepare-fake-ota.sh removes "./$OUTPUT/rootfs", which misses an absolute path: 3+ GB left behind
    rm -rf "$OTA/rootfs"
    cd "$PORT"
    "$WORK/tools/system-image-from-ota.sh" "$OTA/ubuntu_command" "$IMG"
    mv "$IMG/rootfs.img" "$IMG/ubuntu.img"
    ls -l "$IMG"
}

case "$MODE" in
    "")         build_device_tarball ;;
    image)      build_device_tarball; build_ubuntu_img ;;
    image-only) build_ubuntu_img ;;
    *)          echo "usage: $0 [image|image-only]" >&2; exit 2 ;;
esac

ls -l "$WORK/out"
