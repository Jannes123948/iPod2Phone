#!/bin/bash
# Richtet den Weltempfänger ein: Programme, Stick-Treiber, Dienst, Sendersuchlauf.
#   sudo ./install.sh              einrichten oder aktualisieren (fragt beim ersten Mal nach)
#   sudo ./install.sh --ja         ohne Fragen, mit Vorgaben
# Wieder entfernen: sudo ./remove.sh
# Für Raspberry Pi OS, Debian und Ubuntu.
set -euo pipefail
NAME=weltempfaenger
ZIEL=/opt/$NAME
KONFIG=/etc/$NAME.conf
DATEN=/var/lib/$NAME
EINHEIT=/etc/systemd/system/$NAME.service
MERKER=/etc/$NAME.pakete      # was neu installiert wurde, für remove.sh
SPERRE=/etc/modprobe.d/$NAME-rtlsdr.conf
QUELLE=$(cd "$(dirname "$0")" && pwd)
FRAGEN=1

sag()    { printf '\n\033[1m%s\033[0m\n' "$*"; }
fehler() { printf '\nFehler: %s\n' "$*" >&2; exit 1; }
frage()  { # frage TEXT VORGABE → Antwort
    local a=""
    if [ $FRAGEN = 1 ]; then read -rp "$1 [$2]: " a </dev/tty || a=""; fi
    echo "${a:-$2}"
}
port_frei() { ! ss -Hltn "sport = :$1" | grep -q .; }
port_wer()  { ss -Hltnp "sport = :$1" | sed -n 's/.*users:(("\([^"]*\)".*/\1/p' | head -1; }
port_waehlen() { # port_waehlen WUNSCH → setzt PORT. Ist der Wunsch frei, ohne Frage, sonst Warnung und eigene Wahl
    local vorschlag=$1 wer
    PORT=$1
    if port_frei "$PORT"; then echo "Port $PORT ist frei."; return; fi
    wer=$(port_wer "$PORT")
    printf '\n\033[1;33m%s\033[0m\n' "Achtung: Port $PORT ist schon belegt${wer:+ (von $wer)}."
    [ $FRAGEN = 1 ] || fehler "Bitte ohne --ja in einem Terminal starten und einen anderen Port wählen."
    while [ "$vorschlag" -lt 65535 ] && ! port_frei "$vorschlag"; do vorschlag=$((vorschlag + 1)); done
    while :; do
        PORT=$(frage "Welcher Port soll es stattdessen sein (1024 bis 65535)?" "$vorschlag")
        if ! [[ $PORT =~ ^[1-9][0-9]{3,4}$ ]] || [ "$PORT" -lt 1024 ] || [ "$PORT" -gt 65535 ]; then
            echo "Bitte eine Zahl von 1024 bis 65535."
        elif ! port_frei "$PORT"; then
            wer=$(port_wer "$PORT"); echo "Port $PORT ist auch belegt${wer:+ (von $wer)}."
        else echo "Es wird Port $PORT benutzt."; return; fi
    done
}
stick_da()  { grep -lsE '^(2832|2838)$' /sys/bus/usb/devices/*/idProduct | while read -r f; do cat "$(dirname "$f")/idVendor"; done | grep -q 0bda; }
wert()      { sed -n "s/^$1=//p" "$KONFIG"; }

case "${1:-}" in
    --ja) FRAGEN=0 ;;
    "") [ -r /dev/tty ] && [ -t 1 ] || FRAGEN=0 ;;
    *) sed -n '2,6p' "$0"; exit 1 ;;
esac
[ "$(id -u)" = 0 ] || fehler "Bitte mit sudo starten: sudo ./install.sh"

command -v apt-get >/dev/null || fehler "Dieses Skript braucht ein System mit apt (Raspberry Pi OS, Debian, Ubuntu)."
for f in weltempfaenger.py suchlauf.py rds.py welt.py zugang.py mp3.py demod.py index.html; do [ -f "$QUELLE/$f" ] || fehler "$f fehlt neben install.sh"; done

sag "1/5  Programme installieren"
pakete() { dpkg-query -W -f '${db:Status-Abbrev} ${binary:Package}\n' | sed -n 's/^ii  *//p' | LC_ALL=C sort; }
VORHER=$(pakete)
apt-get update -qq || echo "Paketlisten nicht aktualisiert, versuche es trotzdem."
DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends \
    python3 python3-numpy rtl-sdr welle.io lame iproute2 curl
LC_ALL=C comm -13 <(echo "$VORHER") <(pakete) >> "$MERKER"
for p in rtl_fm rtl_power welle-cli lame; do command -v $p >/dev/null || fehler "$p wurde nicht installiert"; done

sag "2/5  Stick vorbereiten"
# Sonst schnappt sich der Fernseh-Treiber (DVB-T) den Stick
printf 'blacklist %s\n' dvb_usb_rtl28xxu rtl2832_sdr rtl2832 r820t > "$SPERRE"
for m in rtl2832_sdr dvb_usb_rtl28xxu rtl2832 r820t; do modprobe -r $m 2>/dev/null || true; done
if stick_da; then echo "RTL-SDR-Stick gefunden."; else echo "Noch kein RTL-SDR-Stick gefunden. Du kannst ihn auch später anstecken."; fi

sag "3/5  Einstellungen"
if [ -f "$KONFIG" ]; then
    echo "Vorhandene Einstellungen bleiben: $KONFIG"
    PORT=$(wert WELT_PORT); ALT=${PORT:-8120}
    if ! systemctl is-active -q $NAME; then         # läuft der Dienst schon, gehört der Port ihm
        port_waehlen "$ALT"
        if [ "$PORT" != "$ALT" ]; then sed -i "s/^WELT_PORT=.*/WELT_PORT=$PORT/" "$KONFIG"; fi
    fi
else
    port_waehlen 8120
    while :; do
        GAIN=$(frage "Verstärkung in dB, 0 bis 49.6 (0 = Automatik, hoch = besser bei schwachem Empfang; DAB+ regelt selbst)" 40.2)
        GAIN=${GAIN/,/.}
        [[ $GAIN =~ ^[0-9]{1,2}(\.[0-9])?$ ]] && break
        echo "Bitte eine Zahl, zum Beispiel 40.2"
    done
    cat > "$KONFIG" <<K
# Einstellungen des Weltempfängers. Danach: sudo systemctl restart $NAME
WELT_PORT=$PORT
WELT_GAIN=$GAIN
# Sekunden ohne Zuhörer, dann wird der Stick freigegeben
WELT_IDLE=45
WELT_MAX_HOERER=15
# Nur falls auf dem Gerät auch eine SDR-Zentrale läuft, z. B. http://127.0.0.1:8090
WELT_ZENTRALE=
K
fi
# Neue Einstellungen auch bei einem Update ergänzen
grep -q '^WELT_KW=' "$KONFIG" || cat >> "$KONFIG" <<'K'
# Empfang unter 24 MHz (Lang-, Mittel-, Kurzwelle): auto, q oder i = Direktabtastung (RTL-SDR Blog V3: q),
# tuner = Stick kann es selbst (RTL-SDR Blog V4), 125 = Aufwärtsmischer mit 125 MHz, aus
WELT_KW=auto
K
grep -q '^WELT_VORLAUF=' "$KONFIG" || cat >> "$KONFIG" <<'K'
# Aufnahmen beginnen so viele Sekunden vor dem Drücken und enden spätestens nach so vielen Minuten
WELT_VORLAUF=15
WELT_AUFNAHME_MAX=180
K
PORT=$(wert WELT_PORT)

sag "4/5  Dienst einrichten"
getent group plugdev >/dev/null || groupadd --system plugdev
id $NAME >/dev/null 2>&1 || useradd --system --no-create-home --home-dir "$DATEN" --shell /usr/sbin/nologin $NAME
install -d "$ZIEL"
install -m 644 "$QUELLE"/{weltempfaenger.py,suchlauf.py,rds.py,welt.py,zugang.py,mp3.py,demod.py,index.html} "$ZIEL/"
cat > "$EINHEIT" <<U
[Unit]
Description=Weltempfänger (Radio, Kurzwelle und Amateurfunk vom RTL-SDR-Stick)
After=network-online.target
Wants=network-online.target

[Service]
User=$NAME
Group=$NAME
SupplementaryGroups=plugdev
EnvironmentFile=$KONFIG
Environment=WELT_STATIONS=$DATEN/stations.json PYTHONDONTWRITEBYTECODE=1
StateDirectory=$NAME
WorkingDirectory=$ZIEL
ExecStart=/usr/bin/python3 $ZIEL/weltempfaenger.py
Restart=always
RestartSec=5
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
U
udevadm control --reload 2>/dev/null && udevadm trigger --subsystem-match=usb 2>/dev/null || true
systemctl daemon-reload
systemctl enable -q $NAME
systemctl restart $NAME
for _ in $(seq 20); do curl -fsm2 "http://127.0.0.1:$PORT/api/status" >/dev/null 2>&1 && break; sleep 0.5; done
curl -fsm2 "http://127.0.0.1:$PORT/api/status" >/dev/null || fehler "Der Dienst startet nicht: journalctl -u $NAME"
echo "Der Dienst läuft und startet künftig von selbst."

sag "5/5  Sender suchen"
if [ -s "$DATEN/stations.json" ]; then
    echo "Es gibt schon eine Senderliste. Neu suchen: Knopf „Sender suchen“ auf der Webseite."
elif ! stick_da; then
    echo "Übersprungen, weil kein Stick da ist. Später: Knopf „Sender suchen“ auf der Webseite."
elif ! curl -fsm5 -X POST "http://127.0.0.1:$PORT/api/scan" >/dev/null; then
    echo "Der Suchlauf ließ sich nicht starten. Später: Knopf „Sender suchen“ auf der Webseite."
else
    echo "Das dauert einige Minuten."
    ALT=""
    while :; do
        sleep 2
        Z=$(curl -fsm5 "http://127.0.0.1:$PORT/api/status" | python3 -c '
import sys, json
s = json.load(sys.stdin)["scan"]
print(int(s["running"]), "%3d %%  %s" % (s["pct"], s["msg"]))') || continue
        [ "$Z" = "$ALT" ] || echo "  ${Z#* }"
        ALT=$Z
        [ "${Z%% *}" = 1 ] || break
    done
fi

IP=$(hostname -I 2>/dev/null | awk '{print $1}')
sag "Fertig"
echo "Webseite:                      http://${IP:-$(hostname)}:$PORT"
echo "Adresse fürs Desktop-Programm: ${IP:-$(hostname)}:$PORT"
echo "Bitte nur im Heimnetz benutzen, eine PIN oder ein Passwort vergibst du unten auf der Webseite."
