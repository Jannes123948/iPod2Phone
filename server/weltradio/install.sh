#!/bin/sh
# Installiert den Weltradio-Dienst auf dem Pi (als root, im Ordner mit den Dateien ausführen).
# Fasst die SDR-Zentrale NICHT an.
set -e
id weltradio >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin -G plugdev weltradio
install -d -m 755 /opt/weltradio
install -m 755 weltradio.py /opt/weltradio/weltradio.py
install -m 644 index.html stations.json /opt/weltradio/
install -m 644 weltradio.service /etc/systemd/system/weltradio.service
systemctl daemon-reload
systemctl enable --now weltradio.service
sleep 1
systemctl --no-pager --lines=5 status weltradio.service || true
