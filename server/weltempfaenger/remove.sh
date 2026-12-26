#!/bin/bash
# Entfernt den Weltempfänger und das Weltradio-Tool restlos von diesem Gerät.
#   sudo ./remove.sh
# Zeigt erst alles an und löscht nur, wenn man „ALLES WEG“ eintippt.
# Dieser Ordner bleibt, damit man mit install.sh wieder einrichten kann.
set -euo pipefail
NAME=weltempfaenger
MERKER=/etc/$NAME.pakete      # von install.sh: Pakete, die vorher nicht da waren
[ "$(id -u)" = 0 ] || { echo "Bitte mit sudo starten: sudo ./remove.sh" >&2; exit 1; }

# ---------------------------------------------------------------- Bestandsaufnahme
installiert() { dpkg-query -W -f '${db:Status-Abbrev}' "$1" 2>/dev/null | grep -q '^[ih]'; }
DATEIEN=()
for f in /opt/$NAME /var/lib/$NAME /etc/$NAME.conf "$MERKER" /etc/systemd/system/$NAME.service /etc/modprobe.d/$NAME-rtlsdr.conf; do
    if [ -e "$f" ]; then DATEIEN+=("$f"); fi
done
while IFS=: read -r _ _ uid _ _ heim _; do                 # Einstellungen und Verknüpfung des Tools
    if [ "$uid" -lt 1000 ] || [ "$uid" -ge 60000 ] || [ ! -d "$heim" ]; then continue; fi
    for f in "$heim/.config/weltradio.json" "$heim/.config/weltradio.json.neu"; do
        if [ -f "$f" ]; then DATEIEN+=("$f"); fi
    done
    for f in "$heim/Schreibtisch/weltradio.desktop" "$heim/Desktop/weltradio.desktop"; do
        if [ -f "$f" ] && grep -q '^Exec=weltradio' "$f"; then DATEIEN+=("$f"); fi
    done
done < /etc/passwd
BENUTZER=0; if id $NAME >/dev/null 2>&1; then BENUTZER=1; fi
TOOL=0; if installiert weltradio; then TOOL=1; fi
PAKETE=()
if [ -f "$MERKER" ]; then
    while read -r p; do if [ -n "$p" ] && installiert "$p"; then PAKETE+=("$p"); fi; done < "$MERKER"
fi
if [ ${#DATEIEN[@]} = 0 ] && [ $BENUTZER = 0 ] && [ $TOOL = 0 ]; then
    echo "Hier ist nichts vom Weltempfänger installiert."; exit 0
fi

# ---------------------------------------------------------------- Warnung
printf '\n\033[1;31m%s\033[0m\n\n' "ACHTUNG: Das löscht ALLES vom Weltempfänger auf diesem Gerät!"
echo "Auch Senderliste, Einstellungen und Favoriten. Das lässt sich nicht rückgängig machen."
AUFNAHMEN=$(find /var/lib/$NAME/aufnahmen -name '*.mp3' 2>/dev/null | wc -l)
if [ "$AUFNAHMEN" -gt 0 ]; then
    printf '\033[1;31m%s\033[0m\n' "Auch $AUFNAHMEN Aufnahmen in /var/lib/$NAME/aufnahmen! Was du behalten willst, vorher kopieren."
fi
echo
for f in "${DATEIEN[@]}"; do echo "  - $f"; done
if [ $BENUTZER = 1 ]; then echo "  - Dienst und Systembenutzer $NAME"; fi
if [ $TOOL = 1 ]; then echo "  - Programm Weltradio (Paket weltradio)"; fi
if [ ${#PAKETE[@]} -gt 0 ]; then echo "  - ${#PAKETE[@]} Pakete, die install.sh mitgebracht hat (rtl-sdr, welle.io, lame, …)"
    echo "    Achtung, falls du sie inzwischen auch für eigene Programme benutzt!"; fi
echo
echo "Es bleibt nur dieser Ordner: $(cd "$(dirname "$0")" && pwd)"
echo
read -rp "Zum Löschen genau ALLES WEG eintippen: " ANTWORT || ANTWORT=""
if [ "$ANTWORT" != "ALLES WEG" ]; then echo "Abgebrochen, es wurde nichts gelöscht."; exit 1; fi

# ---------------------------------------------------------------- Löschen
echo
systemctl disable --now $NAME 2>/dev/null || true
if pkill -TERM -x weltradio 2>/dev/null; then              # Tool beenden, es räumt noch auf
    for _ in $(seq 30); do pgrep -x weltradio >/dev/null || break; sleep 0.5; done
fi
if [ $TOOL = 1 ]; then DEBIAN_FRONTEND=noninteractive apt-get purge -y -q weltradio >/dev/null; echo "Weltradio entfernt."; fi
if [ ${#DATEIEN[@]} -gt 0 ]; then rm -rf -- "${DATEIEN[@]}"; fi
systemctl daemon-reload 2>/dev/null || true
systemctl reset-failed $NAME 2>/dev/null || true
if [ $BENUTZER = 1 ]; then userdel $NAME 2>/dev/null || true; fi
echo "Dienst, Einstellungen und Senderliste gelöscht."

ENDE="Fertig, alles ist weg."
if [ ${#PAKETE[@]} -gt 0 ]; then
    # Erst nur simulieren: Würde apt noch etwas anderes mitreißen, bleiben die Pakete da.
    FREMD=$(LC_ALL=C apt-get -s purge "${PAKETE[@]}" | awk '/^(Purg|Remv) /{print $2}' | sort -u |
            grep -vxF -f <(printf '%s\n' "${PAKETE[@]}" | sed 's/:.*//') || true)
    if [ -n "$FREMD" ]; then
        echo "Die mitgebrachten Pakete bleiben, andere Programme brauchen sie: $(echo "$FREMD" | head -5 | xargs)"
        ENDE="Fertig, bis auf diese Pakete ist alles weg."
    elif DEBIAN_FRONTEND=noninteractive apt-get purge -y -q "${PAKETE[@]}" >/dev/null; then
        echo "${#PAKETE[@]} mitgebrachte Pakete entfernt."
    else
        echo "Die Pakete ließen sich nicht entfernen: ${PAKETE[*]}" >&2; exit 1
    fi
fi
printf '\n\033[1m%s\033[0m\n' "$ENDE"
echo "Wieder einrichten: sudo ./install.sh"
