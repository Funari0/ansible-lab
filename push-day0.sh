#!/usr/bin/env bash
# Tippt eine Day-0-Config Zeile fuer Zeile in eine GNS3-Telnet-Konsole.
# Spart das Abtippen, funktioniert aber nur, wenn der Control Node den
# GNS3-Server auf dem Konsolen-Port erreicht (vorher testen: nc -zv <IP> <Port>).
#
# Aufruf:  bash scripts/push-day0.sh <GNS3-Server-IP> <Konsolen-Port> day0/SW1.txt
#
# Vorher: Webkonsole des Switches schliessen, Switch muss am Prompt "Switch>" stehen
# (die Frage nach dem "initial configuration dialog" also schon mit "no" beantwortet).
set -euo pipefail
if [ $# -ne 3 ]; then
  echo "Aufruf: $0 <GNS3-Server-IP> <Konsolen-Port> <Day0-Datei>"; exit 1
fi
host="$1"; port="$2"; file="$3"

{
  sleep 1; printf '\r'; sleep 1
  while IFS= read -r line || [ -n "$line" ]; do
    printf '%s\r' "$line"
    case "$line" in
      crypto*|write*) sleep 15 ;;   # Schluessel erzeugen / speichern dauert
      *)              sleep 0.5 ;;
    esac
  done < "$file"
  sleep 3
} | nc -q 5 "$host" "$port" > /dev/null

echo "Gesendet. Auf der Konsole mit 'show run' pruefen, ob alles angekommen ist."
