#!/usr/bin/env bash
# Raspberry Pi 4: zwei RTMP-Streams fest auf HDMI 1 und HDMI 2 (Sway + mpv).
# Aufruf:  sudo bash install-pi4-hdmi.sh PFAD1 PFAD2
#   PFAD = MediaMTX-Pfad, z. B. cam5 oder live/drohne1
# Optional: sudo SERVER=host:port MODE=1920x1080@50Hz HWDEC=no bash install-pi4-hdmi.sh PFAD1 PFAD2
set -Eeuo pipefail

SERVER="${SERVER:-srt-server.taila45eb0.ts.net:1935}"
MODE="${MODE:-1920x1080}"
HWDEC="${HWDEC:-v4l2m2m-copy}"

fail() { printf 'FEHLER: %s\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || fail "Bitte mit sudo ausführen."
[[ $# -eq 2 ]] || fail "Aufruf: sudo bash $0 PFAD1 PFAD2"
for p in "$@"; do
    [[ "$p" =~ ^[A-Za-z0-9_./-]+$ ]] || fail "Ungültiger Pfad: $p"
done
grep -qa "Raspberry Pi 4" /proc/device-tree/model || fail "Das Skript ist für den Raspberry Pi 4."
if systemctl is-active --quiet display-manager.service; then
    fail "Ein Desktop läuft. Erst 'sudo systemctl set-default multi-user.target' und neu starten."
fi

apt-get update
apt-get install -y --no-install-recommends sway seatd mpv

cat >/etc/sway-hdmi.conf <<CONF
xwayland disable
default_border none
seat * hide_cursor 1000
output * bg #000000 solid_color
output * mode $MODE
workspace 1 output HDMI-A-1
workspace 2 output HDMI-A-2
for_window [title="^hdmi1\$"] move container to workspace number 1, fullscreen enable
for_window [title="^hdmi2\$"] move container to workspace number 2, fullscreen enable
CONF

cat >/etc/systemd/system/sway-hdmi.service <<'UNIT'
[Unit]
Description=Sway fuer HDMI-Ausgabe
After=seatd.service
Requires=seatd.service

[Service]
RuntimeDirectory=sway-hdmi
RuntimeDirectoryMode=0700
Environment=XDG_RUNTIME_DIR=/run/sway-hdmi
Environment=LIBSEAT_BACKEND=seatd
Environment=WLR_LIBINPUT_NO_DEVICES=1
ExecStart=/usr/bin/sway -c /etc/sway-hdmi.conf
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
UNIT

i=1
for p in "$@"; do
    cat >"/etc/systemd/system/rtmp-hdmi$i.service" <<UNIT
[Unit]
Description=RTMP $p auf HDMI-A-$i
After=network-online.target sway-hdmi.service
Wants=network-online.target sway-hdmi.service
StartLimitIntervalSec=0

[Service]
Environment=XDG_RUNTIME_DIR=/run/sway-hdmi
Environment=WAYLAND_DISPLAY=wayland-1
ExecStart=/usr/bin/mpv --title=hdmi$i --vo=gpu --gpu-context=wayland --hwdec=$HWDEC --fs --no-osc --no-audio --no-input-default-bindings --profile=low-latency --no-cache --untimed --network-timeout=5 rtmp://$SERVER/$p
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
UNIT
    i=$((i + 1))
done

systemctl daemon-reload
systemctl enable --now seatd.service
systemctl enable sway-hdmi.service rtmp-hdmi1.service rtmp-hdmi2.service
systemctl restart sway-hdmi.service rtmp-hdmi1.service rtmp-hdmi2.service
printf '\nFertig. Prüfen mit: systemctl status sway-hdmi rtmp-hdmi1 rtmp-hdmi2 --no-pager\n'
