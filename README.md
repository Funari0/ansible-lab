# Ansible-Lab: Core-SW, SW1, SW2, Web-01, Web-02

Fertiges Projekt zur Anleitung im Doc. Alles wird auf dem **Ubuntu Control Node** ausgeführt.

## 1. Projekt auf den Control Node holen

```bash
git clone https://github.com/<DEIN-NAME>/ansible-lab.git ~/ansible-lab
cd ~/ansible-lab
```

## 2. Control Node vorbereiten (Phase 1)

```bash
bash scripts/setup-controlnode.sh
```

## 3. Switches Day 0 (Phase 2)

Die Configs liegen in `day0/`. Entweder auf der Konsole abtippen oder, falls der
Control Node den GNS3-Server erreicht, automatisch eintippen lassen:

```bash
nc -zv <GNS3-Server-IP> 5004                         # erreichbar?
bash scripts/push-day0.sh <GNS3-Server-IP> <Port> day0/Core-SW.txt
bash scripts/push-day0.sh <GNS3-Server-IP> 5004  day0/SW1.txt
bash scripts/push-day0.sh <GNS3-Server-IP> 5006  day0/SW2.txt
```

Test: `ansible switches -m cisco.ios.ios_facts -a "gather_subset=min"`

## 4. Gateway und Switches (Phase 4)

```bash
ansible-playbook 01_gateway.yml
ansible-playbook 02_switches.yml
```

## 5. Webserver Day 0 (Phase 5)

Auf der Konsole von Web-01 nur eine **vorläufige** IP setzen (Web-02: `10.0.10.12`).
Die dauerhafte Netplan-Konfiguration schreibt danach Ansible.

```bash
sudo ip addr add 10.0.10.11/24 dev ens3
sudo ip route add default via 10.0.10.1
```

Dann auf dem Control Node:

```bash
ssh-copy-id ubuntu@10.0.10.11
ssh-copy-id ubuntu@10.0.10.12
ansible webservers -m ping
```

## 6. Alles ausrollen (Phase 6)

```bash
ansible-playbook site.yml
for i in $(seq 6); do curl -s http://localhost | grep '<h1>'; done
```

Hinweis: Das Switch-Passwort `Cisco123!` steht hier im Klartext. Nur fürs Lab,
Repo danach löschen oder das Passwort mit Ansible Vault verschlüsseln.
