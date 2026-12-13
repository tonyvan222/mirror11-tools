# Camera fix for the Mirror 1.1

On a Lululemon Mirror 1.1 running the Lemon Glass VPY image, the camera never starts, so Lemon Glass Panes
presence and swipe gestures report no camera. This installs a fix that survives reboots and image updates.
Details and evidence: [git-nimrod/glass-panes#46](https://github.com/git-nimrod/glass-panes/issues/46).

## What's wrong

1. **Wrong chip in the device tree.** The camera node says OV5640, but the sensor reports chip ID 0x5645: it is
   an **OV5645**, which has its own driver (`ov5645`) in the image's kernel.
2. **Power pin backwards.** The node's `powerdown-gpios` (GPIO1_IO07) works the other way on this board:
   high = on. The driver switched the chip off just as it tried to use it ("failed to power on").
3. **Pipeline links off.** The kernel starts with the sensor → MIPI receiver → CSI links disabled, so
   streaming fails with "Link has been severed" (-67).
4. **Camera hub looks for an ov5640.** The image's `camhub.sh` waits for an `ov5640` entity and gives up after
   60 seconds ("camera graph missing"); `camset.sh` names `ov5640 2-003c`.

## What the installer does

- `mirror-camera-dtfix` patches `imx8mm-mirror.dtb` on the boot partition (`mmcblk2p4`) with `fdtput`:
  `compatible = "ovti,ov5645"`, an active-high `enable-gpios` on GPIO1_IO07 in place of `powerdown-gpios`,
  `vdddo`/`vdda`/`vddd` supplies from the existing regulators, and `clock-frequency = <24000000>`. A dated
  backup goes to `/var/lib/mirror-camera/` first. If the tree is already fixed it changes nothing.
- `mirror-camera-setup` runs at every boot (`mirror-camera.service`): patches `camhub.sh`/`camset.sh` if needed
  (backups kept), enables the pipeline links and sets the format (1920 x 1080 UYVY by default, see
  `/etc/default/mirror-camera`). If the camera isn't found, it re-applies the device-tree fix, for example after
  an image update put the stock file back. Then one more reboot is needed.
- `camhub.service` is ordered after it, so `/dev/video10` comes up from a cold boot.

## Install

On the mirror, as root:

    sh install.sh
    reboot

The first run usually patches the device tree and asks for a reboot. Afterwards:

    systemctl status mirror-camera     # "camera ready on /dev/video0 (1920x1080 UYVY)"
    dmesg | grep -i ov5645             # the sensor is detected
    ls /dev/video10                    # the shared camera for Glass Panes

Needs `v4l-utils` and `device-tree-compiler` (the installer runs `apt-get install` for them if missing).

## Using it with Glass Panes

Presence and swipes then work. If the mirror hangs on its side, set **Camera turned** to **0°** in Glass Panes'
gesture settings (the default 270° is for a mirror standing up).

## Undo

    systemctl disable --now mirror-camera
    mkdir -p /mnt/mboot && mount /dev/mmcblk2p4 /mnt/mboot
    cp /var/lib/mirror-camera/imx8mm-mirror.dtb.<date> /mnt/mboot/imx8mm-mirror.dtb && umount /mnt/mboot
    cp /var/lib/mirror-camera/camhub.sh.orig /usr/local/sbin/camhub.sh
    cp /var/lib/mirror-camera/camset.sh.orig /usr/local/sbin/camset.sh

## Tested

On one Mirror 1.1 (board Mirror V1.1 EVT A08, lemonglass-vpy-v1.0.1226, kernel 6.18.60): the camera streams
1920 x 1080 at 30 fps from a cold boot, and presence and swipes run in Lemon Glass Panes 1.2.2. Other Mirror 1.1
boards probably match. Check first with `i2cdetect -y 2`: the sensor at 0x3c should answer only with GPIO1_IO07 high.
