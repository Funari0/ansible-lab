# Ablauf nach Day 0: Befehle und Dateien

Alles in dieser Datei läuft auf dem **Control Node**. Am einfachsten verbindet ihr euch vom Notebook per SSH (`ssh ubuntu@<IP-des-Control-Nodes>`), dann könnt ihr jeden Block komplett einfügen.

Jeder Datei-Block legt die Datei an bzw. überschreibt sie. Fügt ihn **komplett** ein, von `cat` bis einschließlich der Zeile `EOF`.

**Reihenfolge der beiden Anleitungen:**

1. Schritt 1 bis 6 dieser Datei: Control Node vorbereiten und Projektdateien anlegen.
2. `Day0-Configs.md`: Switches grundkonfigurieren (Konsole, dann SSH).
3. Ab Schritt 7 dieser Datei: Ansible ausrollen.

## 1. Control Node vorbereiten

Falls ihr die lange Einrichtungszeile mit `git clone` schon ausgeführt habt, ist das alles erledigt. Springt dann zu Schritt 3 und überschreibt die Dateien nur, wenn ihr sie anpassen wollt.

**Pakete, Hostname, Mirror:**

```bash
sudo hostnamectl set-hostname control-node
echo "127.0.1.1 control-node" | sudo tee -a /etc/hosts >/dev/null
echo "preserve_hostname: true" | sudo tee /etc/cloud/cloud.cfg.d/99-hostname.cfg >/dev/null
sudo sed -i 's|http://archive.ubuntu.com|http://de.archive.ubuntu.com|g' /etc/apt/sources.list.d/ubuntu.sources
echo 'Acquire::Languages "none";' | sudo tee /etc/apt/apt.conf.d/99no-translations >/dev/null
sudo apt-get update
sudo apt-get install -y ansible python3-paramiko
```

**Lab-Interface ens4** (an Core-SW Gi0/0) mit Route ins Web-VLAN:

```bash
sudo tee /etc/netplan/60-lab.yaml >/dev/null <<'EOF'
network:
  version: 2
  ethernets:
    ens4:
      addresses: [10.0.99.1/24]
      routes:
        - to: 10.0.10.0/24
          via: 10.0.99.2
EOF
sudo chmod 600 /etc/netplan/60-lab.yaml
sudo netplan apply
ip -br a show ens4
```

Erwartet: `ens4  UP  10.0.99.1/24`.

**SSH-Key und SSH-Config** für die alten IOS-Algorithmen (nur für manuelle Tests, Ansible nutzt Paramiko):

```bash
[ -f ~/.ssh/id_ed25519 ] || ssh-keygen -t ed25519 -N "" -f ~/.ssh/id_ed25519
cat >> ~/.ssh/config <<'EOF'
Host 10.0.99.* 10.0.1.*
    User admin
    KexAlgorithms +diffie-hellman-group14-sha1
    HostKeyAlgorithms +ssh-rsa
    PubkeyAcceptedAlgorithms +ssh-rsa
EOF
chmod 600 ~/.ssh/config
```

**Collections prüfen:**

```bash
ansible-galaxy collection list | grep -E "cisco.ios|ansible.netcommon|ansible.posix"
```

Alle drei müssen auftauchen. Fehlt eine: `ansible-galaxy collection install cisco.ios ansible.netcommon ansible.posix`

## 2. Projektordner anlegen

```bash
mkdir -p ~/ansible-lab/{group_vars,host_vars,templates}
cd ~/ansible-lab
```

## 3. Grundkonfiguration von Ansible


### `ansible.cfg`

Ansible liest diese Datei nur, wenn ihr im Ordner `~/ansible-lab` arbeitet.

```bash
cat > ~/ansible-lab/ansible.cfg <<'EOF'
[defaults]
inventory = inventory.ini
host_key_checking = False
interpreter_python = auto_silent

[persistent_connection]
connect_timeout = 60
command_timeout = 60
EOF
```

### `inventory.ini`

Alle Geräte, die Ansible verwaltet. Der Control Node steht selbst als `localhost` drin.

```bash
cat > ~/ansible-lab/inventory.ini <<'EOF'
[gateway]
localhost ansible_connection=local wan_if=ens3

[switches]
Core-SW ansible_host=10.0.99.2
SW1 ansible_host=10.0.99.3
SW2 ansible_host=10.0.99.4

[switches:vars]
ansible_connection=ansible.netcommon.network_cli
ansible_network_os=cisco.ios.ios
ansible_user=admin
ansible_password=Cisco123!

[webservers]
web-01 ansible_host=10.0.10.11 web_color=#2e86de
web-02 ansible_host=10.0.10.12 web_color=#10ac84

[webservers:vars]
ansible_user=ubuntu
EOF
```

## 4. Variablen


### `group_vars/switches.yml`

VLANs, die auf allen Switches existieren sollen.

```bash
cat > ~/ansible-lab/group_vars/switches.yml <<'EOF'
vlans:
  - { vlan_id: 10, name: WEB }
  - { vlan_id: 99, name: MGMT }
EOF
```

### `group_vars/webservers.yml`

Version der Startseite und Netzwerkdaten der Webserver. Als DNS sind schon die Server des Schulnetzes eingetragen.

```bash
cat > ~/ansible-lab/group_vars/webservers.yml <<'EOF'
site_version: "1.0"

# Netzwerk der Webserver (wird per Netplan-Template dauerhaft gesetzt)
lab_if: ens3
lab_gateway: 10.0.10.1
# Blockt das Schulnetz externe DNS-Server, hier den DNS aus
# "resolvectl dns ens3" auf dem Control Node eintragen.
dns_servers:
  - 172.22.33.1
  - 172.22.33.11
EOF
```

### `host_vars/Core-SW.yml`

Port-Channels von Core-SW: Po1 zu SW1, Po2 zu SW2.

```bash
cat > ~/ansible-lab/host_vars/Core-SW.yml <<'EOF'
port_channels:
  - name: Port-channel1
    desc: Po1-SW1
    members:
      - { member: GigabitEthernet0/1, mode: active }
      - { member: GigabitEthernet0/2, mode: active }
  - name: Port-channel2
    desc: Po2-SW2
    members:
      - { member: GigabitEthernet1/0, mode: active }
      - { member: GigabitEthernet1/1, mode: active }
access_ports: []
EOF
```

### `host_vars/SW1.yml`

Uplink zu Core-SW und Access-Port für Web-01.

```bash
cat > ~/ansible-lab/host_vars/SW1.yml <<'EOF'
port_channels:
  - name: Port-channel1
    desc: Po1-Core-SW
    members:
      - { member: GigabitEthernet0/1, mode: active }
      - { member: GigabitEthernet0/2, mode: active }
access_ports:
  - { name: GigabitEthernet0/0, vlan: 10, desc: web-01 }
EOF
```

### `host_vars/SW2.yml`

Uplink zu Core-SW und Access-Port für Web-02.

```bash
cat > ~/ansible-lab/host_vars/SW2.yml <<'EOF'
port_channels:
  - name: Port-channel1
    desc: Po1-Core-SW
    members:
      - { member: GigabitEthernet1/0, mode: active }
      - { member: GigabitEthernet1/1, mode: active }
access_ports:
  - { name: GigabitEthernet0/0, vlan: 10, desc: web-02 }
EOF
```

## 5. Templates


### `templates/index.html.j2`

Startseite der Webserver. Absichtlich ohne Datum, sonst wäre die Datei bei jedem Lauf anders und die Idempotenz-Demo funktioniert nicht.

```bash
cat > ~/ansible-lab/templates/index.html.j2 <<'EOF'
<!DOCTYPE html>
<html>
<head><meta charset="utf-8"><title>{{ inventory_hostname }}</title></head>
<body style="background: {{ web_color }}; color: white; font-family: sans-serif; text-align: center; padding-top: 10%;">
  <h1>{{ inventory_hostname }}</h1>
  <p>IP: {{ ansible_default_ipv4.address }}</p>
  <p>{{ ansible_distribution }} {{ ansible_distribution_version }}</p>
  <p>Version {{ site_version }} &ndash; deployt mit Ansible</p>
</body>
</html>
EOF
```

### `templates/haproxy.cfg.j2`

Loadbalancer auf dem Control Node. Die Backend-Liste entsteht aus der Gruppe `webservers` im Inventory.

```bash
cat > ~/ansible-lab/templates/haproxy.cfg.j2 <<'EOF'
global
    log /dev/log local0
    daemon

defaults
    mode http
    log global
    timeout connect 5s
    timeout client 30s
    timeout server 30s

frontend web
    bind *:80
    default_backend webfarm

backend webfarm
    balance roundrobin
    option httpchk GET /
{% for host in groups['webservers'] %}
    server {{ host }} {{ hostvars[host]['ansible_host'] }}:80 check inter 2s fall 2 rise 2
{% endfor %}

listen stats
    bind *:8404
    stats enable
    stats uri /
    stats refresh 5s
EOF
```

### `templates/netplan-lab.yaml.j2`

Dauerhafte IP der Webserver. Die IP kommt aus `ansible_host` im Inventory.

```bash
cat > ~/ansible-lab/templates/netplan-lab.yaml.j2 <<'EOF'
# Verwaltet von Ansible - Aenderungen werden ueberschrieben
network:
  version: 2
  ethernets:
    {{ lab_if }}:
      addresses: [{{ ansible_host }}/24]
      routes:
        - to: default
          via: {{ lab_gateway }}
      nameservers:
        addresses: {{ dns_servers | to_json }}
EOF
```

## 6. Playbooks


### `01_gateway.yml`

Macht den Control Node zum NAT-Router, damit die Webserver ins Internet kommen.

```bash
cat > ~/ansible-lab/01_gateway.yml <<'EOF'
- name: Control Node als NAT-Gateway
  hosts: gateway
  become: true
  tasks:
    - name: IP-Forwarding aktivieren
      ansible.posix.sysctl:
        name: net.ipv4.ip_forward
        value: "1"
        sysctl_set: true
        state: present

    - name: nftables installieren
      ansible.builtin.apt:
        name: nftables
        state: present

    - name: NAT-Regel fuer das Lab-Netz
      ansible.builtin.copy:
        dest: /etc/nftables.conf
        content: |
          #!/usr/sbin/nft -f
          flush ruleset
          table ip nat {
            chain postrouting {
              type nat hook postrouting priority 100; policy accept;
              ip saddr 10.0.0.0/16 oifname "{{ wan_if }}" masquerade
            }
          }
      notify: nftables neu laden

    - name: nftables aktiv und beim Boot starten
      ansible.builtin.service:
        name: nftables
        state: started
        enabled: true

  handlers:
    - name: nftables neu laden
      ansible.builtin.service:
        name: nftables
        state: restarted
EOF
```

### `02_switches.yml`

Drei Plays: Basis für alle Switches, Routing nur auf Core-SW, Speichern.

```bash
cat > ~/ansible-lab/02_switches.yml <<'EOF'
- name: Basis-Konfiguration aller Switches
  hosts: switches
  gather_facts: false
  tasks:
    - name: Banner
      cisco.ios.ios_banner:
        banner: motd
        text: "Konfiguriert durch Ansible - manuelle Aenderungen werden ueberschrieben"
        state: present

    - name: VLANs anlegen
      cisco.ios.ios_vlans:
        config: "{{ vlans }}"
        state: merged

    - name: EtherChannel (LACP) als Soll-Zustand
      cisco.ios.ios_lag_interfaces:
        config:
          - name: "{{ item.name }}"
            members: "{{ item.members }}"
        state: merged
      loop: "{{ port_channels }}"

    - name: Trunk auf den Port-Channels (VLAN 99 immer erlauben, sonst sperrt ihr euch aus)
      cisco.ios.ios_l2_interfaces:
        config:
          - name: "{{ item.name }}"
            mode: trunk
            trunk:
              encapsulation: dot1q
              allowed_vlans: ["10", "99"]
        state: merged
      loop: "{{ port_channels }}"

    - name: Beschreibung der Port-Channels
      cisco.ios.ios_interfaces:
        config:
          - name: "{{ item.name }}"
            description: "{{ item.desc }}"
            enabled: true
        state: merged
      loop: "{{ port_channels }}"

    - name: Member-Ports aktiv (Selbstheilung nach Kabelausfall)
      cisco.ios.ios_interfaces:
        config:
          - name: "{{ item.member }}"
            enabled: true
        state: merged
      loop: "{{ port_channels | map(attribute='members') | flatten }}"

    - name: Access-Ports fuer die Webserver
      cisco.ios.ios_l2_interfaces:
        config:
          - name: "{{ item.name }}"
            mode: access
            access:
              vlan: "{{ item.vlan }}"
        state: merged
      loop: "{{ access_ports }}"

    - name: Beschreibung und Port aktiv
      cisco.ios.ios_interfaces:
        config:
          - name: "{{ item.name }}"
            description: "{{ item.desc }}"
            enabled: true
        state: merged
      loop: "{{ access_ports }}"

- name: Core-SW als Router fuer das Web-VLAN
  hosts: Core-SW
  gather_facts: false
  tasks:
    - name: IP-Routing einschalten
      cisco.ios.ios_config:
        lines:
          - ip routing

    - name: Gateway-Adresse fuer VLAN 10
      cisco.ios.ios_l3_interfaces:
        config:
          - name: Vlan10
            ipv4:
              - address: 10.0.10.1/24
        state: merged

    - name: SVI Vlan10 aktivieren
      cisco.ios.ios_interfaces:
        config:
          - name: Vlan10
            description: Gateway WEB
            enabled: true
        state: merged

    - name: Default-Route zum Control Node
      cisco.ios.ios_static_routes:
        config:
          - address_families:
              - afi: ipv4
                routes:
                  - dest: 0.0.0.0/0
                    next_hops:
                      - forward_router_address: 10.0.99.1
        state: merged

- name: Konfiguration speichern
  hosts: switches
  gather_facts: false
  tasks:
    - name: write memory, wenn sich etwas geaendert hat
      cisco.ios.ios_config:
        save_when: modified
EOF
```

### `03_webservers.yml`

Dauerhafte IP, Hostname, nginx und Startseite. `serial: 1` ändert immer nur einen Server gleichzeitig.

```bash
cat > ~/ansible-lab/03_webservers.yml <<'EOF'
- name: Webserver einrichten
  hosts: webservers
  become: true
  serial: 1
  tasks:
    - name: Hostname setzen
      ansible.builtin.hostname:
        name: "{{ inventory_hostname }}"

    - name: cloud-init soll Hostname und Netzwerk nicht zuruecksetzen
      ansible.builtin.copy:
        dest: /etc/cloud/cloud.cfg.d/99-lab.cfg
        content: |
          preserve_hostname: true
          network: {config: disabled}

    - name: Hostname in /etc/hosts
      ansible.builtin.lineinfile:
        path: /etc/hosts
        regexp: '^127.0.1.1'
        line: "127.0.1.1 {{ inventory_hostname }}"

    - name: Netplan-Datei von cloud-init entfernen
      ansible.builtin.file:
        path: /etc/netplan/50-cloud-init.yaml
        state: absent
      notify: netplan anwenden

    - name: Statische IP dauerhaft per Netplan
      ansible.builtin.template:
        src: templates/netplan-lab.yaml.j2
        dest: /etc/netplan/60-lab.yaml
        mode: "0600"
      notify: netplan anwenden

    - name: Netzwerk sofort anwenden (vor apt, sonst fehlt DNS)
      ansible.builtin.meta: flush_handlers

    - name: Deutschen Ubuntu-Mirror nutzen
      ansible.builtin.replace:
        path: /etc/apt/sources.list.d/ubuntu.sources
        regexp: 'http://archive.ubuntu.com'
        replace: 'http://de.archive.ubuntu.com'

    - name: Keine Uebersetzungen laden (spart Download)
      ansible.builtin.copy:
        dest: /etc/apt/apt.conf.d/99no-translations
        content: "Acquire::Languages \"none\";\n"

    - name: nginx installieren
      ansible.builtin.apt:
        name: nginx
        state: present
        update_cache: true
        cache_valid_time: 3600

    - name: Startseite aus Template
      ansible.builtin.template:
        src: templates/index.html.j2
        dest: /var/www/html/index.html
        mode: "0644"

    - name: nginx laeuft und startet beim Boot
      ansible.builtin.service:
        name: nginx
        state: started
        enabled: true

  handlers:
    - name: netplan anwenden
      ansible.builtin.command: netplan apply
EOF
```

### `04_loadbalancer.yml`

HAProxy auf dem Control Node.

```bash
cat > ~/ansible-lab/04_loadbalancer.yml <<'EOF'
- name: HAProxy auf dem Control Node
  hosts: gateway
  become: true
  tasks:
    - name: HAProxy installieren
      ansible.builtin.apt:
        name: haproxy
        state: present

    - name: Konfiguration aus Template
      ansible.builtin.template:
        src: templates/haproxy.cfg.j2
        dest: /etc/haproxy/haproxy.cfg
        validate: haproxy -c -f %s
      notify: haproxy neu laden

    - name: HAProxy laeuft
      ansible.builtin.service:
        name: haproxy
        state: started
        enabled: true

  handlers:
    - name: haproxy neu laden
      ansible.builtin.service:
        name: haproxy
        state: reloaded
EOF
```

### `site.yml`

Ruft alle Playbooks in der richtigen Reihenfolge auf.

```bash
cat > ~/ansible-lab/site.yml <<'EOF'
- import_playbook: 01_gateway.yml
- import_playbook: 02_switches.yml
- import_playbook: 03_webservers.yml
- import_playbook: 04_loadbalancer.yml
EOF
```

**Syntax prüfen**, bevor ihr etwas ausrollt:

```bash
cd ~/ansible-lab
ansible-playbook site.yml --syntax-check
ansible-inventory --graph
```

Erwartet: `playbook: site.yml` ohne Fehler, und im Graph die Gruppen `gateway`, `switches` (Core-SW, SW1, SW2) und `webservers` (web-01, web-02).

## 7. Switches erreichbar?

```bash
for ip in 10.0.99.2 10.0.99.3 10.0.99.4; do ping -c 2 $ip; done
ansible switches -m cisco.ios.ios_facts -a "gather_subset=min"
```

Erwartet: Alle Pings kommen zurück, Ansible meldet dreimal `SUCCESS`. Gebt den Port-Channels nach der letzten Day-0-Config etwa 30 Sekunden.

## 8. Gateway und Switches konfigurieren

```bash
ansible-playbook 01_gateway.yml
ansible-playbook 02_switches.yml
ping -c 2 10.0.10.1
```

Erwartet: Im `PLAY RECAP` überall `failed=0`, und `10.0.10.1` (Gateway auf Core-SW) antwortet.

## 9. Webserver Day 0

Jetzt die zwei Zeilen aus `Day0-Configs.md` auf der Konsole von Web-01 und Web-02 eingeben. Danach auf dem Control Node:

```bash
ssh-copy-id ubuntu@10.0.10.11
ssh-copy-id ubuntu@10.0.10.12
ansible webservers -m ping
```

Erwartet: zweimal `"ping": "pong"`.

## 10. Alles ausrollen

```bash
ansible-playbook site.yml
```

Der erste Lauf dauert ein paar Minuten (`apt update` und nginx auf beiden Webservern). Nicht abbrechen.

Erwartet: `failed=0` und `unreachable=0` bei allen Hosts.

## 11. Ergebnis prüfen

```bash
for i in $(seq 6); do curl -s http://localhost | grep '<h1>'; done
```

Erwartet: abwechselnd `web-01` und `web-02`.

## 12. Vorführung

In einem **zweiten Terminal** (zweite SSH-Sitzung auf den Control Node) läuft dauerhaft diese Schleife:

```bash
while true; do curl -s --max-time 1 http://localhost | grep -o '<h1>.*</h1>\|Version [0-9.]*' | tr '\n' ' '; echo; sleep 1; done
```

Beenden mit `Strg+C`. Die Befehle unten laufen im ersten Terminal im Ordner `~/ansible-lab`.

### Idempotenz

```bash
ansible-playbook site.yml
```

Beim zweiten Lauf überall `changed=0`. Ansible beschreibt einen Soll-Zustand, und der ist schon erreicht.

### Webserver fällt aus und wird repariert

```bash
ansible web-01 -b -m ansible.builtin.service -a "name=nginx state=stopped"
```

Nach etwa 4 Sekunden antwortet nur noch web-02.

```bash
ansible-playbook 03_webservers.yml
```

nginx läuft wieder, web-01 ist zurück.

### Kabelausfall im EtherChannel

```bash
ansible Core-SW -m cisco.ios.ios_config -a "parents='interface GigabitEthernet1/0' lines='shutdown'"
```

Eins der beiden Kabel zu SW2 ist aus, web-02 antwortet trotzdem weiter. Auf der Konsole von Core-SW zeigt `show etherchannel summary` Gi1/0 als down.

```bash
ansible-playbook 02_switches.yml
```

Ansible schaltet den Port wieder ein.

### Config-Drift erkennen und korrigieren

Auf der Konsole von SW2 von Hand eine Abweichung einbauen:

```
enable
configure terminal
interface GigabitEthernet0/0
 switchport access vlan 1
end
```

web-02 verschwindet aus der Schleife. Nur prüfen, ohne zu ändern:

```bash
ansible-playbook 02_switches.yml --check -v --limit SW2
```

Der Task „Access-Ports fuer die Webserver“ meldet `changed`, unter `commands` steht `switchport access vlan 10`. Die Switch-Module liefern keine `--diff`-Ausgabe, deshalb `-v`. Korrigieren:

```bash
ansible-playbook 02_switches.yml --limit SW2
```

Nach etwa 30 Sekunden (Spanning Tree) ist web-02 zurück.

### Rolling Update ohne Ausfall

```bash
sed -i 's/site_version: "1.0"/site_version: "2.0"/' group_vars/webservers.yml
ansible-playbook 03_webservers.yml
```

Erst zeigt web-01 „Version 2.0“, dann web-02. Die Schleife läuft ohne Unterbrechung weiter.

## Wenn etwas nicht klappt

| Symptom | Wahrscheinliche Ursache | Lösung |
| --- | --- | --- |
| `ansible.cfg` wird ignoriert, Inventory nicht gefunden | Befehl außerhalb von `~/ansible-lab` ausgeführt | `cd ~/ansible-lab` |
| YAML-Fehler beim `--syntax-check` | Block nicht vollständig eingefügt, Einrückung kaputt | Datei-Block erneut komplett einfügen |
| Ping auf 10.0.99.3/.4 geht nicht | Port-Channel nicht oben | auf Core-SW `show etherchannel summary`, Day-0-Config von SW1/SW2 prüfen |
| `unable to open shell` / Timeout bei den Switches | SSH auf dem Switch nicht aktiv | `ssh 10.0.99.2` testen, Day 0 prüfen (`crypto key`, `line vty`) |
| `ping 10.0.10.1` geht nicht | `02_switches.yml` nicht durchgelaufen | Ausgabe prüfen, auf Core-SW `show ip interface brief` |
| `ssh-copy-id`: `Permission denied (publickey)` | Passwort-Login auf dem Webserver aus | auf der Konsole des Webservers: `sudo sed -i 's/^PasswordAuthentication no/PasswordAuthentication yes/' /etc/ssh/sshd_config.d/*.conf && sudo systemctl restart ssh` |
| Webserver `UNREACHABLE` | vorläufige IP nach Neustart weg | die zwei Zeilen aus `Day0-Configs.md` erneut eingeben |
| `apt` auf den Webservern scheitert | kein Internet über den Control Node | `sudo nft list ruleset` und `sysctl net.ipv4.ip_forward` auf dem Control Node, auf Core-SW `show ip route` |
| HAProxy verteilt nur auf einen Server | nginx auf dem anderen aus | `curl http://10.0.10.11` und `curl http://10.0.10.12` direkt testen |
