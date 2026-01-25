# Security Performance Lab (SPL)

**Test methodology, raw data, and scripts for validating SecureNet configurations.**

[![License](https://img.shields.io/badge/License-BSD%202--Clause-orange)](LICENSE)
[![SPL Status](https://img.shields.io/badge/SPL%20Status-Coming%20Jan%2027-yellow)](https://opensourcesecurity.net/spl-1)

---

## What Is the Security Performance Lab?

The SPL validates every SecureNet configuration under realistic conditions before deployment. This repository contains our complete methodology, raw test data, and scripts—everything you need to reproduce our results or verify our claims.

**Don't trust our numbers. Run the tests yourself.**

---

## Key Results

### Validated Throughput

| Hardware | Throughput | Security Stack |
|----------|------------|----------------|
| Protectli V1410 | ~1.2 Gbps | Full stack enabled |
| Protectli VP2430 | ~1.7 Gbps | Full stack enabled |

**Full security stack:** Suricata IDS/IPS (150,000+ signatures), DNS filtering (834K+ domains), FQ_CoDel traffic shaping

### Real-World Context

| Activity | Bandwidth Required |
|----------|-------------------|
| 4K Streaming | 25 Mbps per stream |
| HD Video Call | 3-5 Mbps per participant |
| Online Gaming | 5-10 Mbps |
| Web Browsing | 2-10 Mbps burst |

**Typical peak household:** 150-200 Mbps (4x 4K streams + 2 video calls + gaming)

**SecureNet headroom:** 3-5x typical peak usage

---

## Test Methodology

### Lab Topology

```
┌─────────────────┐      ┌─────────────────┐     ┌─────────────────┐
│  Client Vault   │────▶│ Vault Under Test│────▶│  Server Vault   │
│  (Traffic Gen)  │      │   (OPNsense)    │     │  (Endpoints)    │
└─────────────────┘      └─────────────────┘     └─────────────────┘
                                │
                                ▼
                         ┌─────────────────┐
                         │ Management Vault│
                         │ (Data Collection)│
                         └─────────────────┘
```

### Testing Modes

| Mode | Purpose | Characteristics |
|------|---------|-----------------|
| Deterministic | Precise measurement | Controlled, repeatable, <5% variance |
| Dynamic | Real-world simulation | Varying patterns, multiple devices |

### Traffic Types

- **HTTP downloads** - Large file transfers, web page loads
- **HTTPS browsing** - Encrypted web traffic with TLS handshakes
- **FTP file transfers** - Active and passive mode testing
- **UDP streaming** - Video and audio streaming patterns

---

## Repository Structure

```
spl/
├── README.md
├── LICENSE
├── docs/
│   ├── SPL_Network_Topology.md
│   ├── SPL_Heavy_MultiFlow_Complete_Analysis.md
│   └── SPL_WireGuard_Setup_Guide.md
├── scripts/
│   ├── client-vault/
│   │   ├── SPLv3_CV_Installer.sh
│   │   ├── generate-traffic.sh
│   │   └── splv2-sv-menu.sh
│   ├── server-vault/
│   │   └── SPLv3_SV_Docker_Install.sh
│   ├── management-vault/
│   │   └── README.md
│   └── vault-under-test/
│       └── README.md
├── data/
│   └── (Coming soon - raw CSV test data)
└── charts/
    └── (Coming soon - performance visualizations)
```

> ⚠️ **Coming Soon:** Test data and additional scripts will be published prior to launch (January 27, 2025).

---

## Independent Verification

### Data Collection Principles

| Aspect | Method |
|--------|--------|
| Source | FreeBSD kernel (not OPNsense GUI) |
| Validation | Client-side and server-side cross-validated |
| Format | CSV with JSON metadata |
| Data points | Thousands of timestamped entries per test |

**Why this matters:** Metrics are collected independently from the system being tested. No "trust our dashboard" problem.

### Reproducibility

| Element | Status |
|---------|--------|
| Testing methodology | Fully documented |
| Test scripts | Available in this repo |
| Network topology | Diagrammed |
| Configuration files | Documented |
| Results variance | <5% between identical runs |

---

## Quick Start

### Prerequisites
- 4x Protectli Vaults (or equivalent Intel i226 hardware)
- Ubuntu Server 24.04 LTS (Client, Server, Management)
- OPNsense 25.7+ (Vault Under Test)

### Installation

**1. Server Vault Setup**
```bash
wget https://raw.githubusercontent.com/opensourcesecurity-inc/spl/main/scripts/server-vault/SPLv3_SV_Docker_Install.sh
chmod +x SPLv3_SV_Docker_Install.sh
sudo ./SPLv3_SV_Docker_Install.sh
```

**2. Client Vault Setup**
```bash
wget https://raw.githubusercontent.com/opensourcesecurity-inc/spl/main/scripts/client-vault/SPLv3_CV_Installer.sh
chmod +x SPLv3_CV_Installer.sh
sudo ./SPLv3_CV_Installer.sh
```

**3. Configure Vault Under Test**
- Install OPNsense 25.7+
- Follow [`docs/SPL_Network_Topology.md`](docs/SPL_Network_Topology.md)
- Enable Suricata, DNS filtering, IP blocklists

**4. Run Traffic Generation**
```bash
ssh oss-cv@10.10.50.2
~/splv2-sv/scripts/splv2-sv-menu.sh
```

---

## Quality Control

Every SecureNet configuration passes through SPL:

| Checkpoint | Verification |
|------------|--------------|
| New configuration | Full SPL validation required |
| OPNsense update | Performance regression testing |
| New Suricata ruleset | Impact measurement |
| Plugin evaluation | Performance impact assessment |

**No configuration ships without SPL validation.**

---

## Hardware Tested

| Device | CPU | RAM | NICs | Purpose |
|--------|-----|-----|------|---------|
| Protectli V1410 | Intel N5105 | 8GB DDR4 | 4x i226-V 2.5G | Entry-level |
| Protectli VP2430 | Intel N150 | 16GB DDR5 | 4x i226-V 2.5G | Performance |

---

## Related Repositories

| Repository | Description |
|------------|-------------|
| [securenet](https://github.com/opensourcesecurity-inc/securenet) | OPNsense configuration |
| [safenet](https://github.com/opensourcesecurity-inc/safenet) | VPN server configuration |
| [aiw](https://github.com/opensourcesecurity-inc/aiw) | AI Whitepaper documentation |
| [oss-blocklist](https://github.com/opensourcesecurity-inc/oss-blocklist) | IP/DNS blocklist aggregation |

---

## License

This project is licensed under the [BSD 2-Clause License](LICENSE).

---

## About Open Source Security

🌐 [opensourcesecurity.net](https://opensourcesecurity.net)  
📧 [info@opensourcesecurity.net](mailto:info@opensourcesecurity.net)  
💬 [Reddit Community](https://www.reddit.com/r/OpenSourceSec/)

**Transparency is our foundation.** Every configuration, every test result, every claim is publicly verifiable.

---

**Built with ❤️ in Auckland, New Zealand 🇳🇿**
