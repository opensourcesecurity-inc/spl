# SPL Network Topology Documentation
**Open Source Security, Inc. - Security Performance Lab**  
**Location:** Auckland, New Zealand  
**Last Updated:** November 7, 2025

---

## Physical Lab Topology

```
                          ┌─────────────────────────┐
                          │   Home WiFi Network     │
                          │    192.168.0.0/24       │
                          └───────────┬─────────────┘
                                      │
                                      │ WiFi Dongle
                                      │ (Air-gap control)
                                      │
                          ┌───────────▼─────────────┐
                          │  Management Vault (MV)  │
                          │  Protectli VP2430       │
                          │  Intel N150, 32GB DDR5  │
                          │                         │
                          │  WiFi: 192.168.0.135/24 │
                          │  enp2s0: 10.10.30.1/30  │──┐
                          │  enp3s0: 10.10.40.1/30  │──┤
                          │  enp4s0: 10.10.50.1/30  │──┤
                          └─────────────────────────┘  │
                                                       │
                    ┌──────────────────────────────────┼──────────────────────┐
                    │                                  │                      │
                    │ 10.10.30.0/30                    │ 10.10.40.0/30        │ 10.10.50.0/30
                    │ (MV ↔ SV)                        │ (MV ↔ VUT)           │ (MV ↔ CV)
                    │                                  │                      │
        ┌───────────▼────────────┐         ┌───────────▼────────────┐    ┌───▼────────────────┐
        │   Server Vault (SV)    │         │  OPNsense Vault (VUT)  │    │  Client Vault (CV) │
        │   Protectli V1410      │         │  Protectli V1410       │    │  Protectli V1410   │
        │   Intel N5105, 8GB     │         │  Intel N5105, 8GB      │    │  Intel N5105, 8GB  │
        │                        │         │  ** Device Under Test **│    │                    │
        │   eno1: 10.10.30.2/30  │         │                        │    │  eno1: 10.10.20.2/30│
        │   eno2: 10.10.10.1/30  │──┐      │  igc0: 10.10.10.2/30   │    │  eno2: 10.10.50.2/30│
        │                        │  │      │  igc1: 10.10.20.1/30   │    │                    │
        │   Docker: nginx, FTP,  │  │      │  igc2: 10.10.40.2/30   │    │  Traffic Generator │
        │   Jellyfin, iperf3     │  │      │                        │    │  Test Client       │
        └────────────────────────┘  │      └──────────┬─────────────┘    └────────────────────┘
                                    │                 │                            ▲
                                    │ 10.10.10.0/30   │ 10.10.20.0/30              │
                                    │ (SV ↔ VUT)      │ (VUT ↔ CV)                 │
                                    └─────────────────┘                            │
                                                                                   │
                                            Routes CV traffic to SV via VUT  ──────┘
```

---

## IP Addressing Scheme

### Management Vault (MV) - VP2430
**Role:** Lab management, SSH access, internet gateway (air-gappable)

| Interface  | IP Address      | Network       | Connected To | Purpose                    |
|------------|-----------------|---------------|--------------|----------------------------|
| enp1s0     | DOWN            | -             | -            | Unused                     |
| enp2s0     | 10.10.30.1/30   | 10.10.30.0/30 | SV eno1      | Management ↔ Server        |
| enp3s0     | 10.10.40.1/30   | 10.10.40.0/30 | VUT igc2     | Management ↔ OPNsense      |
| enp4s0     | 10.10.50.1/30   | 10.10.50.0/30 | CV eno2      | Management ↔ Client        |
| wlxdc...9e | 192.168.0.135/24| 192.168.0.0/24| Home WiFi    | Internet access (removable)|

**Default Gateway:** 192.168.0.1 (via WiFi)

---

### Server Vault (SV) - V1410
**Role:** Web Server Farm (WSF), traffic destination, WireGuard server (planned)

| Interface  | IP Address      | Network       | Connected To | Purpose                    |
|------------|-----------------|---------------|--------------|----------------------------|
| eno0       | DOWN            | -             | -            | Unused                     |
| eno1       | 10.10.30.2/30   | 10.10.30.0/30 | MV enp2s0    | Management access          |
| eno2       | 10.10.10.1/30   | 10.10.10.0/30 | VUT igc0     | Production traffic (WAN)   |
| eno3       | DOWN            | -             | -            | Unused                     |
| docker0    | 172.17.0.1/16   | Internal      | -            | Docker default bridge      |
| br-f440... | 172.18.0.1/16   | Internal      | -            | Docker WSF network         |

**Services Running (Docker):**
- nginx: HTTP (8000), HTTPS (8443)
- FTP: Port 21
- Jellyfin: Port 8096
- iperf3: Port 5201

**Static Routes:**
```
10.10.20.0/30 via 10.10.10.2 dev eno2  # Reach CV through VUT
```

**Default Gateway:** 10.10.10.2 (VUT igc0) - routes through firewall

---

### OPNsense Vault (VUT) - V1410
**Role:** Device Under Test, firewall/router, traffic inspection

| Interface  | IP Address      | Network       | Connected To | Purpose                    |
|------------|-----------------|---------------|--------------|----------------------------|
| igc0       | 10.10.10.2/30   | 10.10.10.0/30 | SV eno2      | WAN interface (to server)  |
| igc1       | 10.10.20.1/30   | 10.10.20.0/30 | CV eno1      | LAN interface (to client)  |
| igc2       | 10.10.40.2/30   | 10.10.40.0/30 | MV enp3s0    | Management interface       |
| igc3       | NO CARRIER      | -             | -            | Unused                     |

**Routing Table:**
```
Default:        10.10.10.1 via igc0  # Internet via SV (acts as upstream)
10.10.10.0/30   on igc0              # WAN network
10.10.20.0/30   on igc1              # LAN network
10.10.40.0/30   on igc2              # Management network
```

**Role in Lab:** Acts as the firewall between CV (client) and SV (server), all production traffic passes through for inspection/filtering.

---

### Client Vault (CV) - V1410
**Role:** Traffic generator, simulates client devices, bandwidth testing

| Interface  | IP Address      | Network       | Connected To | Purpose                    |
|------------|-----------------|---------------|--------------|----------------------------|
| eno0       | DOWN            | -             | -            | Unused                     |
| eno1       | 10.10.20.2/30   | 10.10.20.0/30 | VUT igc1     | Production traffic (LAN)   |
| eno2       | 10.10.50.2/30   | 10.10.50.0/30 | MV enp4s0    | Management access          |
| eno3       | DOWN            | -             | -            | Unused                     |

**Static Routes:**
```
10.10.10.0/30 via 10.10.20.1 dev eno1  # Reach SV through VUT
```

**Default Gateway:** Implicitly 10.10.20.1 (VUT igc1) for production traffic

---

## Network Segments

### Production Traffic Path (Lab Testing)
```
Client Vault (CV)  →  OPNsense VUT  →  Server Vault (SV)
10.10.20.2/30      →  10.10.20.1    →  10.10.10.1/30
                   →  10.10.10.2    →  
```

**All test traffic flows through the OPNsense firewall for security testing.**

### Management Network (Out-of-Band)
```
Management Vault (MV)  →  Each vault on dedicated /30 subnet
192.168.0.135 (WiFi)   →  10.10.30.x, 10.10.40.x, 10.10.50.x
```

**SSH access to all vaults without disrupting production traffic.**

### Internet Access (Air-Gappable)
```
MV WiFi Dongle (wlxdc6279f6089e) → Home WiFi (192.168.0.0/24)
```

**Remove WiFi dongle = Lab becomes completely air-gapped.**

---

## Routing Analysis

### How CV Reaches SV:
1. CV sends traffic to 10.10.10.1 (SV)
2. CV route: `10.10.10.0/30 via 10.10.20.1` → traffic goes to VUT
3. VUT receives on igc1 (10.10.20.1), inspects/filters
4. VUT forwards to igc0 (10.10.10.2)
5. SV receives on eno2 (10.10.10.1)
6. **Return path:** SV route `10.10.20.0/30 via 10.10.10.2` → back through VUT

**All traffic between CV and SV MUST pass through OPNsense VUT.**

### Management Access:
- MV can reach any vault directly via dedicated /30 subnets
- Does NOT pass through VUT
- Allows configuration/troubleshooting without affecting production tests

---

## Customer Deployment Topology (Planned)

```
                    ┌─────────────────┐
                    │   ISP Modem     │
                    │   (Internet)    │
                    └────────┬────────┘
                             │
                             │ WAN
                             │
                    ┌────────▼────────┐
                    │  OPNsense Vault │
                    │  Protectli      │
                    │  V1410/VP2430   │
                    │                 │
                    │  Custom OSS     │
                    │  Configuration  │
                    └────────┬────────┘
                             │ LAN
                             │
                    ┌────────▼────────┐
                    │  TP-Link EAP720 │
                    │  WiFi 7 BE5000  │
                    │  Omada Access   │
                    │  Point          │
                    └────────┬────────┘
                             │
                ┌────────────┼────────────┐
                │            │            │
          ┌─────▼─────┐ ┌───▼────┐ ┌─────▼──────┐
          │ Admin     │ │  IoT   │ │   Guest    │
          │ VLAN      │ │ VLAN   │ │   VLAN     │
          │ 2.4+5 GHz │ │ 2.4 GHz│ │  2.4 GHz   │
          └───────────┘ └────────┘ └────────────┘
                │            │            │
          ┌─────▼─────┐ ┌───▼────────────▼──────┐
          │  Smart    │ │  OSS SafeNet VPN      │
          │ Electronics│ │  WireGuard Tunnel     │
          │  VLAN     │ │  ($9/mo subscription) │
          └───────────┘ └───────────────────────┘
```

### Customer WiFi SSIDs (5 Total):
1. **Admin SSID** - Full network access, customer's primary devices
2. **IoT SSID** - Smart home devices (cameras, doorbells, lights)
3. **Smart Electronics SSID** - TVs, fridges, appliances
4. **Guest SSID** - Visitor access, internet-only
5. **OSS SafeNet VPN SSID** - All traffic through WireGuard tunnel

**Each SSID is VLAN-tagged on both 2.4 GHz and 5 GHz bands.**

---

## Air-Gap Configuration

### Normal Operation:
- MV WiFi dongle connected to home network
- Internet access available for updates/downloads
- Can browse documentation, download packages

### Air-Gapped Mode:
1. Physically remove WiFi dongle from MV
2. Lab becomes isolated from internet
3. All testing done on isolated network
4. Useful for malware testing, PCAP analysis

**MV still has SSH access to all vaults via wired connections.**

---

## Hardware Specifications

### Management Vault (MV) - VP2430
- **CPU:** Intel N150
- **RAM:** 32GB DDR5 (upgradeable slot)
- **Storage:** 256GB NVMe
- **NICs:** 4x Intel i226-V 2.5G
- **Purpose:** Lab control center, internet gateway

### Server Vault (SV) - V1410
- **CPU:** Intel Celeron N5105 (4C/4T, 2.0-2.9 GHz)
- **RAM:** 8GB DDR4 (soldered)
- **Storage:** 256GB NVMe
- **NICs:** 4x Intel i226-V 2.5G
- **Purpose:** Web Server Farm, WireGuard server

### Client Vault (CV) - V1410
- **CPU:** Intel Celeron N5105
- **RAM:** 8GB DDR4 (soldered)
- **Storage:** 256GB NVMe
- **NICs:** 4x Intel i226-V 2.5G
- **Purpose:** Traffic generation, client simulation

### OPNsense Vault (VUT) - V1410
- **CPU:** Intel Celeron N5105
- **RAM:** 8GB DDR4 (soldered)
- **Storage:** 256GB NVMe
- **NICs:** 4x Intel i226-V 2.5G
- **Purpose:** Device Under Test, firewall validation

---

## Validation Results (Previous SPL Testing)

### Baseline Performance (No IDS/IPS):
- **TCP throughput:** 2.36 Gbps
- **Full-duplex:** 4.6 Gbps
- **UDP throughput:** 2.19 Gbps

### With Full IDS/IPS (64 rulesets, 150K signatures):
- **Sustained throughput:** 1.19 Gbps
- **Packet loss:** 0%
- **CPU utilization:** ~75%
- **Temperature:** 69°C peak

**Validated hardware can handle gigabit+ speeds with enterprise-grade security.**

---

## Network Testing Capabilities

### Current Lab Can Test:
- Firewall rule performance
- IDS/IPS detection rates
- VPN throughput
- Traffic shaping effectiveness
- DNS filtering impact
- Multi-VLAN routing performance
- Real-world traffic patterns (HTTP, FTP, streaming, gaming)

### Traffic Generation (CV Scripts):
- `generate-traffic.sh` - Realistic traffic profiles (home, office, business)
- `capture-traffic.sh` - PCAP capture and analysis
- `measure-throughput.sh` - Real-time bandwidth measurement
- `saturate-bandwidth.sh` - Maximum load testing (iperf3)

### Server Simulation (SV Docker):
- nginx web server (HTTP/HTTPS)
- FTP server (large file transfers)
- Jellyfin media streaming
- iperf3 bandwidth testing

---

## Future Additions

### WireGuard VPN Server (Planned):
- **Location:** Server Vault (SV)
- **Subnet:** 10.10.60.0/24 (tentative)
- **Purpose:** SafeNet VPN tunnel endpoint
- **Clients:** OPNsense VUT + customer deployments

### TP-Link EAP 720 WiFi 7 AP:
- **Quantity:** 2 units available
- **Capability:** WiFi 7 BE5000, dual-band (2.4 + 5 GHz)
- **Testing:** Single AP coverage, mesh extender mode
- **VLAN support:** 5 SSIDs, VLAN-tagged per security zone

---

## Network Diagram Legend

```
─────  Ethernet cable (wired connection)
····>  Wireless connection
═════  Logical routing/forwarding
[  ]   Physical device
/30    Point-to-point subnet (2 usable IPs)
```

---

**Document Status:** Complete  
**Validated:** November 7, 2025  
**Next Update:** After WireGuard server deployment

---

## Quick Reference Card

### SSH into Vaults (from MV):
```bash
ssh oss-sv@10.10.30.2   # Server Vault
ssh root@10.10.40.2     # OPNsense VUT
ssh oss-cv@10.10.50.2   # Client Vault
```

### Test Connectivity:
```bash
# From CV to SV (through VUT firewall):
ping 10.10.10.1
curl http://10.10.10.1:8000/

# Direct management access:
ping 10.10.30.2  # SV
ping 10.10.40.2  # VUT
ping 10.10.50.2  # CV
```

### Start/Stop WSF on SV:
```bash
ssh oss-sv@10.10.30.2
wsf-start    # Start all Docker services
wsf-stop     # Stop all Docker services
wsf-status   # Check service status
```

---

**End of SPL Network Topology Documentation**
