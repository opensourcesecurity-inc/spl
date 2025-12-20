# Security Performance Lab (SPL)

**Test methodology, raw data, and scripts for validating SecureNet configurations.**

[![License](https://img.shields.io/badge/License-BSD%202--Clause-orange)](LICENSE)
[![Download Data](https://img.shields.io/github/v/release/opensourcesecurity-inc/spl?label=Download&color=ff6b35)](https://github.com/opensourcesecurity-inc/spl/releases/latest)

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

**Full security stack:** Suricata IDS/IPS (165K+ signatures), DNS filtering (834K+ domains), FQ_CoDel traffic shaping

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

- HTTP downloads
- HTTPS browsing
- FTP file transfers
- UDP streaming
- DNS queries

---

## Repository Structure

```
spl/
├── README.md
├── LICENSE
├── methodology/
│   ├── test-overview.md        # Complete methodology documentation
│   ├── lab-topology.md         # Network diagram and hardware
│   └── traffic-profiles.md     # Test traffic patterns
├── data/
│   ├── v1410/
│   │   ├── throughput.csv      # Raw throughput measurements
│   │   ├── cpu.csv             # CPU utilization data
│   │   └── temperature.csv     # Thermal data
│   └── vp2430/
│       ├── throughput.csv
│       ├── cpu.csv
│       └── temperature.csv
├── scripts/
│   ├── traffic-generator.sh    # Traffic generation scripts
│   ├── data-collector.sh       # Metrics collection
│   └── analysis.py             # Data analysis tools
└── charts/
    └── performance-comparison.png
```

> ⚠️ **Coming Soon:** Test data and scripts will be published prior to launch (January 27, 2026). README structure shown above reflects planned organization.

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

## Quality Control

### Pre-Deployment Validation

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

## Version History

| SPL Version | SecureNet Version | OPNsense | Date |
|-------------|-------------------|----------|------|
| v1.0 | v1.0 | 25.7.x | October 2025 |

See [Releases](https://github.com/opensourcesecurity-inc/spl/releases) for all test data packages.

---

## Related Repositories

| Repository | Description |
|------------|-------------|
| [securenet](https://github.com/opensourcesecurity-inc/securenet) | OPNsense configuration (what we're testing) |
| [safenet](https://github.com/opensourcesecurity-inc/safenet) | VPN server configuration |
| [aiw](https://github.com/opensourcesecurity-inc/aiw) | AI Whitepaper - complete technical documentation |
| [oss-blocklist](https://github.com/opensourcesecurity-inc/oss-blocklist) | IP blocklist aggregation |

---

## License

This project is licensed under the [BSD 2-Clause License](LICENSE).

---

## About Open Source Security

Open Source Security, Inc. provides enterprise-grade home network security through professionally configured OPNsense firewalls on Protectli hardware.

🌐 [opensourcesecurity.net](https://opensourcesecurity.net)

**Transparency is our foundation.** Every configuration, every test result, every claim is publicly verifiable.
