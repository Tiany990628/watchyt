#!/bin/bash
# Install WatchYT remux backend + PO token sidecar on shielddns-1. Run as root.
# Expects in cwd: server.py, pot.cjs, watchyt-yt.service, watchyt-pot.service, token
# Requires /opt/node24/bin/node (official Node 24 tarball) for the sidecar.
set -e
command -v ffmpeg >/dev/null || { apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq ffmpeg; }
mkdir -p /opt/watchyt-yt /etc/watchyt-yt /var/cache/watchyt-yt
install -m 644 server.py /opt/watchyt-yt/server.py
install -m 644 pot.cjs /opt/watchyt-yt/pot.cjs
install -m 600 token /etc/watchyt-yt/token
install -m 644 watchyt-yt.service /etc/systemd/system/watchyt-yt.service
install -m 644 watchyt-pot.service /etc/systemd/system/watchyt-pot.service
iptables -C INPUT -p tcp --dport 9443 -j ACCEPT 2>/dev/null || iptables -I INPUT -p tcp --dport 9443 -j ACCEPT
systemctl daemon-reload
systemctl enable --now watchyt-pot watchyt-yt
sleep 3
systemctl --no-pager --lines=5 status watchyt-yt watchyt-pot
curl -sk https://127.0.0.1:9443/yt/health; echo
curl -s http://127.0.0.1:9444/health; echo
