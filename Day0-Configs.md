# Day 0: Switches und Webserver

Day 0 macht die Geräte für Ansible erreichbar. Weil in der GNS3-Webkonsole kein Einfügen funktioniert, läuft es bei den Switches in zwei Stufen:

| Stufe | Wo | Was |
| --- | --- | --- |
| A | Konsole jedes Switches (abtippen) | Minimum für SSH: Hostname, Benutzer, SSH, **vorläufige IP in VLAN 1** |
| B | Control Node | vorläufige IP `10.0.1.1`, SSH-Config, Test |
| C | per SSH vom Control Node (einfügen) | Rest: VLAN 99 mit endgültiger IP, Port-Channels |
| D | Control Node | prüfen, dann weiter mit Ansible |

**Warum VLAN 1?** Ab Werk hängt bei den Switches alles in VLAN 1: Gi0/0 zum Control Node und alle Kabel zwischen den Switches. Mit vorläufigen IPs in VLAN 1 erreicht der Control Node alle drei Switches sofort, ganz ohne Port-Channels. Die doppelten Kabel blockt so lange Spanning Tree.

**Voraussetzung:** Der Control Node ist eingerichtet (Schritt 1 in `Ablauf-nach-Day0.md`): Ansible installiert, `ens4` mit `10.0.99.1/24`, SSH-Key vorhanden.

---

## Stufe A: Konsole (abtippen)

GNS3: Rechtsklick auf den Switch → Console. Einmal Enter drücken, bis `Switch>` dasteht.

### Core-SW (CiscoIOSvL2-1)

```
en
conf t
hostname Core-SW
ip domain-name lab.local
username admin privilege 15 secret Cisco123!
interface vlan 1
 ip address 10.0.1.2 255.255.255.0
 no shutdown
crypto key generate rsa modulus 2048
ip ssh version 2
line vty 0 4
 login local
 transport input ssh
end
```

### SW1 (CiscoIOSvL2-2, links, Web-01)

```
en
conf t
hostname SW1
ip domain-name lab.local
username admin privilege 15 secret Cisco123!
interface vlan 1
 ip address 10.0.1.3 255.255.255.0
 no shutdown
crypto key generate rsa modulus 2048
ip ssh version 2
line vty 0 4
 login local
 transport input ssh
end
```

### SW2 (CiscoIOSvL2-3, rechts, Web-02)

```
en
conf t
hostname SW2
ip domain-name lab.local
username admin privilege 15 secret Cisco123!
interface vlan 1
 ip address 10.0.1.4 255.255.255.0
 no shutdown
crypto key generate rsa modulus 2048
ip ssh version 2
line vty 0 4
 login local
 transport input ssh
end
```

**Wozu jede Zeile da ist:**

- `hostname` und `ip domain-name`: Ohne beides verweigert IOS das Erzeugen des SSH-Schlüssels.
- `username … secret`: `login local` prüft gegen lokale Benutzer. Ohne Benutzer kommt per SSH niemand rein. `privilege 15` heißt, ihr landet direkt im privilegierten Modus.
- `interface vlan 1` mit IP und `no shutdown`: die vorläufige Adresse, über die ihr per SSH draufkommt.
- `crypto key` und `ip ssh version 2`: schalten SSH ein.
- `line vty 0 4`: erlaubt Fernzugriff nur per SSH und nur mit lokalem Benutzer.

---

## Stufe B: Control Node vorbereiten

Per SSH vom Notebook auf den Control Node.

**1. Vorläufige IP im VLAN-1-Netz** (ist nach einem Neustart wieder weg, das ist gewollt):

```bash
sudo ip addr add 10.0.1.1/24 dev ens4
```

**2. SSH-Config auf das neue Netz erweitern.** Die Switches können nur alte SSH-Algorithmen, die müssen für `10.0.1.x` freigeschaltet werden. Falls euer Setup-Skript den Eintrag schon für `10.0.99.*` angelegt hat, ersetzt der erste Befehl ihn. Sonst legt der zweite ihn neu an:

```bash
sed -i 's/^Host 10.0.99.2 10.0.99.3 10.0.99.4$/Host 10.0.99.* 10.0.1.*/' ~/.ssh/config
grep -q "^Host 10.0.99.\* 10.0.1.\*" ~/.ssh/config || cat >> ~/.ssh/config <<'EOF'
Host 10.0.99.* 10.0.1.*
    User admin
    KexAlgorithms +diffie-hellman-group14-sha1
    HostKeyAlgorithms +ssh-rsa
    PubkeyAcceptedAlgorithms +ssh-rsa
EOF
chmod 600 ~/.ssh/config
```

**3. Testen:**

```bash
ping -c 2 10.0.1.2 && ping -c 2 10.0.1.3 && ping -c 2 10.0.1.4
ssh admin@10.0.1.2
```

Beim ersten Verbinden fragt SSH, ob ihr dem Schlüssel vertraut: `yes`. Passwort: `Cisco123!`. Ihr landet bei `Core-SW#`. Mit `exit` wieder raus.

---

## Stufe C: Rest per SSH einfügen

**Reihenfolge: SW1, dann SW2, Core-SW zuletzt.** Die letzten Zeilen jedes Blocks ändern den Weg, über den ihr gerade verbunden seid. **Rechnet damit, dass die SSH-Sitzung am Ende abreißt oder hängt.** Das ist kein Fehler. Schließt sie dann mit Enter, `~` und `.` (nacheinander tippen).

Vor den Zeilen, die die Verbindung kappen können, steht `do write memory`. Damit ist alles Wichtige gespeichert, und den Rest speichert später `02_switches.yml`.

### SW1: `ssh admin@10.0.1.3`

```
conf t
no ip domain-lookup
vtp mode transparent
vlan 99
 name MGMT
exit
interface Vlan99
 ip address 10.0.99.3 255.255.255.0
 no shutdown
exit
ip default-gateway 10.0.99.2
do write memory
interface range GigabitEthernet0/1 - 2
 description Po1-Core-SW
 switchport trunk encapsulation dot1q
 switchport mode trunk
 channel-group 1 mode active
end
```

### SW2: `ssh admin@10.0.1.4`

```
conf t
no ip domain-lookup
vtp mode transparent
vlan 99
 name MGMT
exit
interface Vlan99
 ip address 10.0.99.4 255.255.255.0
 no shutdown
exit
ip default-gateway 10.0.99.2
do write memory
interface range GigabitEthernet1/0 - 1
 description Po1-Core-SW
 switchport trunk encapsulation dot1q
 switchport mode trunk
 channel-group 1 mode active
end
```

### Core-SW: `ssh admin@10.0.1.2`

```
conf t
no ip domain-lookup
vtp mode transparent
vlan 99
 name MGMT
exit
interface Vlan99
 ip address 10.0.99.2 255.255.255.0
 no shutdown
exit
interface range GigabitEthernet0/1 - 2
 description Po1-SW1
 switchport trunk encapsulation dot1q
 switchport mode trunk
 channel-group 1 mode active
exit
interface range GigabitEthernet1/0 - 1
 description Po2-SW2
 switchport trunk encapsulation dot1q
 switchport mode trunk
 channel-group 2 mode active
exit
do write memory
interface GigabitEthernet0/0
 description Ansible-Control-Node
 switchport mode access
 switchport access vlan 99
end
```

Die letzte Änderung legt Gi0/0 in VLAN 99. Ab da ist Core-SW nur noch unter `10.0.99.2` erreichbar, die Sitzung über `10.0.1.2` reißt ab.

---

## Stufe D: Prüfen

Gebt den Port-Channels etwa 30 Sekunden.

```bash
for ip in 10.0.99.2 10.0.99.3 10.0.99.4; do ping -c 2 $ip; done
ssh admin@10.0.99.2 "show etherchannel summary"
```

**Erwartet:** Alle Pings kommen zurück. In der Etherchannel-Übersicht stehen Po1 und Po2 mit `(SU)` und alle vier Ports mit `(P)`. Steht ein Port auf `(s)` oder `(I)`, ist die Gegenseite nicht oder anders konfiguriert.

Dann der Test mit Ansible:

```bash
cd ~/ansible-lab
ansible switches -m cisco.ios.ios_facts -a "gather_subset=min"
```

Dreimal `SUCCESS`: weiter mit Schritt 8 in `Ablauf-nach-Day0.md` (`01_gateway.yml`, `02_switches.yml`).

Die vorläufigen IPs in VLAN 1 bleiben auf den Switches stehen. Sie stören nicht, weil VLAN 1 ab jetzt mit nichts mehr verbunden ist, das der Control Node erreicht.

---

## Webserver

**Erst nach `01_gateway.yml` und `02_switches.yml`.** Vorher gibt es das Gateway `10.0.10.1` noch nicht.

Konsole von Web-01 (GNS3: Rechtsklick → Console), einloggen und tippen:

```bash
sudo ip addr add 10.0.10.11/24 dev ens3
sudo ip route add default via 10.0.10.1
```

Konsole von Web-02:

```bash
sudo ip addr add 10.0.10.12/24 dev ens3
sudo ip route add default via 10.0.10.1
```

Die IP ist bewusst nur vorläufig. Die dauerhafte setzt Ansible per Netplan. Startet ein Webserver vorher neu, gebt die zwei Zeilen noch einmal ein.

Danach auf dem Control Node:

```bash
ssh-copy-id ubuntu@10.0.10.11
ssh-copy-id ubuntu@10.0.10.12
ansible webservers -m ping
```

---

## Was danach Ansible übernimmt

| Gerät | Day 0 (diese Datei) | Danach per Ansible |
| --- | --- | --- |
| Switches | Hostname, Benutzer, SSH, VLAN 99 mit Management-IP, Port-Channels, Default-Gateway | Banner, VLAN 10, Trunk-Freigaben (10, 99), Access-Ports für die Webserver, Routing und Gateway auf Core-SW, Speichern |
| Webserver | vorläufige IP und Gateway | dauerhafte IP per Netplan, Hostname, Mirror, nginx, Startseite |
| Control Node | Setup aus `Ablauf-nach-Day0.md` | NAT-Gateway, HAProxy |

Das Passwort `Cisco123!` ist nur für das Lab gedacht.
