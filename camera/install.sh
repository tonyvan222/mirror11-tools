#!/bin/sh
# Installs the Mirror 1.1 camera fix so it survives reboots and updates. Run as root.
#   /usr/local/sbin/mirror-camera-dtfix   re-applies the OV5645 device-tree fix if an update put the stock tree back
#   /usr/local/sbin/mirror-camera-setup   switches on the capture pipeline (links + formats) at every boot
#   mirror-camera.service                 runs both at boot
#   /etc/default/mirror-camera            picture size (default 1920x1080)
#   camhub.sh / camset.sh                 the image's camera hub, patched to look for the ov5645 (backups kept)
set -e
[ "$(id -u)" = 0 ] || { echo "run as root"; exit 1; }
for p in v4l-utils:media-ctl device-tree-compiler:fdtput; do
  command -v "${p#*:}" >/dev/null 2>&1 || apt-get install -y "${p%%:*}" >/dev/null
done

cat > /usr/local/sbin/mirror-camera-dtfix <<'EOF'
#!/bin/sh
# Makes sure the boot device tree describes the Mirror 1.1 camera correctly:
# an OV5645 (not OV5640) whose power pin (GPIO1_IO07) is high = on.
# Prints "ok" if it already does, or patches it (keeping a backup) and says a reboot is needed.
N=/soc@0/bus@30800000/i2c@30a40000/camera@3c
DEV=/dev/mmcblk2p4
BK=/var/lib/mirror-camera
M=$(findmnt -n -o TARGET "$DEV" 2>/dev/null)
OWN=
if [ -z "$M" ]; then M=$(mktemp -d); mount "$DEV" "$M" || exit 1; OWN=1; fi
F=$M/imx8mm-mirror.dtb
finish() { sync; [ -n "$OWN" ] && { umount "$M"; rmdir "$M"; }; exit "$1"; }
[ -f "$F" ] || { echo "no $F"; finish 1; }
fdtget "$F" $N reg >/dev/null 2>&1 || { echo "no camera node at $N: not touching this device tree"; finish 1; }
if [ "$(fdtget "$F" $N compatible)" = "ovti,ov5645" ] && [ "$(fdtget -t u "$F" $N enable-gpios 2>/dev/null | cut -d' ' -f2-)" = "7 0" ]; then
  echo "ok: device tree already has the camera fix"; finish 0
fi
mkdir -p "$BK"; cp "$F" "$BK/imx8mm-mirror.dtb.$(date +%Y%m%d-%H%M%S)"
G=$(fdtget -t u "$F" $N reset-gpios | cut -d' ' -f1)
sup() { fdtget -t u "$F" $N "$1" 2>/dev/null || fdtget -t u "$F" $N "$2" 2>/dev/null; }
DO=$(sup vdddo-supply DOVDD-supply); AV=$(sup vdda-supply AVDD-supply); DV=$(sup vddd-supply DVDD-supply)
fdtput -t s "$F" $N compatible ovti,ov5645 \
 && fdtput -t u "$F" $N enable-gpios "$G" 7 0 \
 && { fdtget "$F" $N powerdown-gpios >/dev/null 2>&1 && fdtput -d "$F" $N powerdown-gpios || true; } \
 && { [ -z "$DO" ] || fdtput -t u "$F" $N vdddo-supply $DO; } \
 && { [ -z "$AV" ] || fdtput -t u "$F" $N vdda-supply $AV; } \
 && { [ -z "$DV" ] || fdtput -t u "$F" $N vddd-supply $DV; } \
 && fdtput -t u "$F" $N clock-frequency 24000000 \
 && { echo "PATCHED the device tree (backup in $BK). Reboot to use the camera."; finish 0; }
echo "patch failed; backup in $BK"; finish 1
EOF

cat > /usr/local/sbin/mirror-camera-setup <<'EOF'
#!/bin/sh
# Switches on the Mirror camera pipeline: OV5645 -> MIPI receiver -> CSI bridge -> capture.
# The kernel starts with these links off and the formats unset, so this runs at every boot.
W=1920; H=1080
[ -r /etc/default/mirror-camera ] && . /etc/default/mirror-camera
# The image's camera hub (camhub.sh, camset.sh) looks for an "ov5640"; this chip is an ov5645.
# Patched here at every boot (backup kept once), in case an update puts the stock scripts back.
fixhub() {
  f=/usr/local/sbin/$1; [ -f "$f" ] && grep -q "$2" "$f" || return 0
  [ -f "/var/lib/mirror-camera/$1.orig" ] || { mkdir -p /var/lib/mirror-camera; cp "$f" "/var/lib/mirror-camera/$1.orig"; }
  sed -i "s/$2/$3/g" "$f" && echo "patched $f for the ov5645"
}
fixhub camhub.sh 'entity\.\*ov5640' 'entity.*ov56[0-9][0-9]'
fixhub camset.sh 'ov5640 2-003c' 'ov5645 2-003c'
grep -qs ov5640 /usr/local/sbin/camhub.sh /usr/local/sbin/camset.sh && echo "warning: camhub.sh or camset.sh still mention ov5640"
MD=""
for i in $(seq 1 30); do                          # the camera driver can come up late
  for m in /dev/media*; do
    media-ctl -d "$m" -p 2>/dev/null | grep -q ov5645 && { MD=$m; break 2; }
  done
  sleep 1
done
if [ -z "$MD" ]; then
  echo "camera not found; checking the device tree"
  /usr/local/sbin/mirror-camera-dtfix
  exit 0                                          # never hold up the boot
fi
P=$(media-ctl -d "$MD" -p)
SENS=$(echo "$P" | sed -n 's/.*entity [0-9]*: \(ov5645[^(]*\) (.*/\1/p' | head -1 | sed 's/ *$//')
CSIS=$(echo "$P" | sed -n 's/.*entity [0-9]*: \(csis[^(]*\) (.*/\1/p' | head -1 | sed 's/ *$//')
CSI=$(echo "$P" | sed -n 's/.*entity [0-9]*: \(csi\) (.*/\1/p' | head -1)
VID=$(media-ctl -d "$MD" -e "csi capture")
media-ctl -d "$MD" -l "'$SENS':0 -> '$CSIS':0 [1]"
media-ctl -d "$MD" -l "'$CSIS':1 -> '$CSI':0 [1]"
media-ctl -d "$MD" -l "'$CSI':1 -> 'csi capture':0 [1]"
FMT="UYVY8_1X16/${W}x${H} field:none"
media-ctl -d "$MD" -V "'$SENS':0 [fmt:$FMT]"
media-ctl -d "$MD" -V "'$CSIS':0 [fmt:$FMT]"
media-ctl -d "$MD" -V "'$CSI':0 [fmt:$FMT]"
v4l2-ctl -d "$VID" --set-fmt-video=width=$W,height=$H,pixelformat=UYVY
echo "camera ready on $VID (${W}x${H} UYVY)"
EOF

[ -f /etc/default/mirror-camera ] || printf '# picture size for the Mirror camera (1280x960, 1920x1080 or 2592x1944)\nW=1920\nH=1080\n' > /etc/default/mirror-camera

cat > /etc/systemd/system/mirror-camera.service <<'EOF'
[Unit]
Description=Mirror camera: keep the device-tree fix and switch on the capture pipeline
After=local-fs.target systemd-modules-load.service systemd-udev-settle.service
Before=camhub.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/mirror-camera-setup
TimeoutStartSec=60

[Install]
WantedBy=multi-user.target
EOF

# Start the camera hub only after the pipeline is switched on.
if [ -f /etc/systemd/system/camhub.service ] || [ -f /lib/systemd/system/camhub.service ]; then
  mkdir -p /etc/systemd/system/camhub.service.d
  printf '[Unit]\nWants=mirror-camera.service\nAfter=mirror-camera.service\n' > /etc/systemd/system/camhub.service.d/after-camera.conf
fi

chmod 755 /usr/local/sbin/mirror-camera-dtfix /usr/local/sbin/mirror-camera-setup
systemctl daemon-reload
systemctl enable mirror-camera.service >/dev/null 2>&1
echo "--- device tree ---"; /usr/local/sbin/mirror-camera-dtfix
echo "--- pipeline ---";    systemctl restart mirror-camera.service; systemctl restart camhub.service 2>/dev/null || true; journalctl -u mirror-camera.service -b --no-pager -n 6 -o cat
echo "INSTALLED. Status any time: systemctl status mirror-camera"
