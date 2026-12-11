#!/usr/bin/env bash
# Erledigt Phase 1 der Anleitung auf dem Ubuntu Control Node.
# Aufruf (im Ordner ~/ansible-lab):  bash scripts/setup-controlnode.sh
# Anderes Lab-Interface als ens4:     bash scripts/setup-controlnode.sh ens5
set -euo pipefail
LAB_IF="${1:-ens4}"

echo "== 1/5 Netplan fuer ${LAB_IF}: 10.0.99.1/24 + Route ins Web-VLAN"
sudo tee /etc/netplan/60-lab.yaml >/dev/null <<EOF
network:
  version: 2
  ethernets:
    ${LAB_IF}:
      addresses: [10.0.99.1/24]
      routes:
        - to: 10.0.10.0/24
          via: 10.0.99.2
EOF
sudo chmod 600 /etc/netplan/60-lab.yaml
sudo netplan apply

echo "== 2/5 Paramiko (SSH-Library fuer die Switches)"
sudo apt-get install -y python3-paramiko

echo "== 3/5 SSH-Key"
mkdir -p ~/.ssh && chmod 700 ~/.ssh
[ -f ~/.ssh/id_ed25519 ] || ssh-keygen -t ed25519 -N "" -f ~/.ssh/id_ed25519

echo "== 4/5 SSH-Config fuer die alten IOS-Algorithmen"
touch ~/.ssh/config && chmod 600 ~/.ssh/config
if ! grep -q "Host 10.0.99.\* 10.0.1.\*" ~/.ssh/config; then
  cat >> ~/.ssh/config <<'EOF'
Host 10.0.99.* 10.0.1.*
    User admin
    KexAlgorithms +diffie-hellman-group14-sha1
    HostKeyAlgorithms +ssh-rsa
    PubkeyAcceptedAlgorithms +ssh-rsa
EOF
fi

echo "== 5/5 Collections pruefen"
if ansible-galaxy collection list 2>/dev/null | grep -qE "cisco\.ios "; then
  ansible-galaxy collection list 2>/dev/null | grep -E "cisco\.ios |ansible\.netcommon |ansible\.posix "
else
  echo "Collections fehlen, installiere sie ..."
  ansible-galaxy collection install cisco.ios ansible.netcommon ansible.posix
fi

echo
echo "Fertig. Aktueller Stand der Interfaces:"
ip -br a
echo
echo "DNS-Server auf ens3 (falls 1.1.1.1 im Schulnetz geblockt ist, in group_vars/webservers.yml eintragen):"
resolvectl dns ens3 || true
