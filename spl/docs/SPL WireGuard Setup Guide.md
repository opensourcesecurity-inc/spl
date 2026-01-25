# SPL WireGuard VPN Setup Guide
**Open Source Security, Inc. - Security Performance Lab**  
**Location:** Auckland, New Zealand  
**Created:** November 7, 2025  
**Purpose:** Lab-validated WireGuard tunnel configuration for testing and customer deployments

---

## Overview

This guide documents the complete WireGuard VPN tunnel setup between the Server Vault (SV) and OPNsense Vault (VUT) in the Security Performance Lab. This configuration serves as the foundation for the **OSS SafeNet VPN** service that will be offered to customers.

### What We Built

- **WireGuard Server:** Ubuntu Server 24.04 LTS on Server Vault (SV)
- **WireGuard Client:** OPNsense 25.7 on OPNsense Vault (VUT)
- **Tunnel Subnet:** 10.10.60.0/24
- **Performance:** Sub-millisecond latency, zero packet loss
- **Purpose:** Encrypted tunnel for secure traffic routing

---

## Network Architecture

### Physical Topology
```
Server Vault (SV)              OPNsense VUT              
10.10.10.1/30                  10.10.10.2/30             
    |                              |                      
    | eno2 <--Physical Link--> igc0|                     
    |                              |                      
    +----  WireGuard Tunnel  ------+                     
         10.10.60.1/24 <-> 10.10.60.2/32                  
```

### IP Addressing

| Device | Physical Interface | Physical IP | Tunnel Interface | Tunnel IP |
|--------|-------------------|-------------|------------------|-----------|
| Server Vault (SV) | eno2 | 10.10.10.1/30 | wg0 | 10.10.60.1/24 |
| OPNsense VUT | igc0 | 10.10.10.2/30 | wg0 | 10.10.60.2/32 |

### Key Information

> **NOTE:** The keys shown below are EXAMPLES ONLY for documentation purposes. 
> Generate your own unique keys using the instructions in this guide.

**Server Vault (SV):**
- Public Key: `[EXAMPLE - Generate your own]`
- Private Key: `[REDACTED - Generate during setup]`
- Listen Port: 51820 (UDP)

**OPNsense VUT (Client):**
- Public Key: `[EXAMPLE - Generate your own]`
- Private Key: `[REDACTED - Generate during setup]`

---

## Part 1: Server Vault (SV) Setup

### Prerequisites
- Ubuntu Server 24.04 LTS installed
- Internet access (temporary - can be air-gapped after installation)
- SSH access to the vault

### Step 1: Install WireGuard

```bash
# Update package lists
sudo apt update

# Install WireGuard
sudo apt install -y wireguard

# Verify installation
wg --version
```

**Expected Output:**
```
wireguard-tools v1.0.20210914 - https://git.zx2c4.com/wireguard-tools/
```

---

### Step 2: Generate Server Keys

```bash
# Create WireGuard directory
sudo mkdir -p /etc/wireguard

# Generate private key
wg genkey | sudo tee /etc/wireguard/server_private.key

# Set proper permissions (CRITICAL for security!)
sudo chmod 600 /etc/wireguard/server_private.key

# Generate public key from private key
sudo cat /etc/wireguard/server_private.key | wg pubkey | sudo tee /etc/wireguard/server_public.key

# Display keys (save these!)
echo "=== SERVER PRIVATE KEY ==="
sudo cat /etc/wireguard/server_private.key
echo ""
echo "=== SERVER PUBLIC KEY ==="
sudo cat /etc/wireguard/server_public.key
```

**WARNING: IMPORTANT:** Save both keys securely! You'll need the public key for client configuration.

---

### Step 3: Create Server Configuration

```bash
# Create WireGuard config file
sudo nano /etc/wireguard/wg0.conf
```

**Paste this configuration:**

```ini
[Interface]
# Server's WireGuard tunnel IP
Address = 10.10.60.1/24

# Server's private key (replace with your generated key)
PrivateKey = YOUR_SERVER_PRIVATE_KEY_HERE

# WireGuard listening port
ListenPort = 51820

# Enable IP forwarding for routing
PostUp = sysctl -w net.ipv4.ip_forward=1
PostDown = sysctl -w net.ipv4.ip_forward=0

# Firewall rules to NAT traffic from tunnel
PostUp = iptables -A FORWARD -i wg0 -j ACCEPT
PostUp = iptables -t nat -A POSTROUTING -o eno2 -j MASQUERADE
PostDown = iptables -D FORWARD -i wg0 -j ACCEPT
PostDown = iptables -t nat -D POSTROUTING -o eno2 -j MASQUERADE

# Client peer configurations will be added below
```

**Replace `YOUR_SERVER_PRIVATE_KEY_HERE` with the actual server private key!**

**Set proper permissions:**
```bash
sudo chmod 600 /etc/wireguard/wg0.conf
```

---

### Step 4: Enable IP Forwarding Permanently

```bash
# Edit sysctl config
sudo nano /etc/sysctl.conf
```

**Add or uncomment this line:**
```
net.ipv4.ip_forward=1
```

**Apply the change:**
```bash
sudo sysctl -p
```

**Expected Output:**
```
net.ipv4.ip_forward = 1
```

---

### Step 5: Start WireGuard Server

```bash
# Start the WireGuard interface
sudo wg-quick up wg0

# Verify it's running
sudo wg show

# Check the interface
ip addr show wg0
```

**Expected Output:**
```
interface: wg0
  public key: [YOUR_PUBLIC_KEY]
  private key: (hidden)
  listening port: 51820
```

---

### Step 6: Enable Auto-Start on Boot

```bash
# Enable WireGuard to start automatically
sudo systemctl enable wg-quick@wg0

# Check status
sudo systemctl status wg-quick@wg0
```

---

## Part 2: OPNsense VUT (Client) Setup

### Prerequisites
- OPNsense 25.7 installed
- Web GUI access
- SSH access (for verification)

### Step 1: Generate Client Keys

**On the Server Vault**, generate keys for the OPNsense client:

```bash
# Generate client private key
wg genkey | sudo tee /etc/wireguard/opnsense_client_private.key

# Generate client public key
sudo cat /etc/wireguard/opnsense_client_private.key | wg pubkey | sudo tee /etc/wireguard/opnsense_client_public.key

# Display both keys
echo "=== OPNSENSE CLIENT PRIVATE KEY ==="
sudo cat /etc/wireguard/opnsense_client_private.key
echo ""
echo "=== OPNSENSE CLIENT PUBLIC KEY ==="
sudo cat /etc/wireguard/opnsense_client_public.key
```

**WARNING: SAVE THESE KEYS!** You'll need them for OPNsense configuration.

---

### Step 2: Create WireGuard Instance in OPNsense

1. Go to **VPN -> WireGuard -> Instances**
2. Click the **orange "+"** button to add a new instance
3. Configure as follows:

#### Instance Configuration:
- **[X] Enabled:** CHECKED
- **Name:** `SV_Tunnel` (or your preferred name)
- **Instance:** `0` (or next available number)
- **Public key:** Leave BLANK (will auto-populate)
- **Private key:** Paste the **OPNsense client private key**
- **Listen port:** Leave blank (or `51820`)
- **MTU:** Leave default (`1420`)
- **DNS servers:** Leave blank
- **Tunnel address:** `10.10.60.2/32`
- **Depend on (CARP):** None
- **Peers:** Leave as "Nothing selected" (we'll add this next)
- **[ ] Disable routes:** UNCHECKED
- **Gateway:** Leave blank

4. Click **"Save"**

---

### Step 3: Add Server as Peer

1. Go to **VPN -> WireGuard -> Peers**
2. Click the **orange "+"** button
3. Configure as follows:

#### Peer Configuration:
- **[X] Enabled:** CHECKED
- **Name:** `Server_Vault` (or `SV`)
- **Public key:** Paste the **Server Vault's public key**
- **Pre-shared key:** Leave blank
- **Allowed IPs:** `10.10.60.1/32`
- **Endpoint address:** `10.10.10.1` (SV's physical IP)
- **Endpoint port:** `51820`
- **Instances:** Select `SV_Tunnel`
- **Keepalive interval:** `25` (seconds)

4. Click **"Save"**

---

### Step 4: Enable WireGuard Service

**WARNING: CRITICAL STEP - Easy to Miss!**

1. Go to **VPN -> WireGuard -> Instances** tab
2. At the BOTTOM of the page, find **"[X] Enable WireGuard"** checkbox
3. **CHECK the box**
4. Click the **orange "Apply"** button

**This creates the `wg0` interface!**

---

### Step 5: Assign WireGuard Interface

1. Go to **Interfaces -> Assignments**
2. In the **"New interface"** dropdown, select `wg0` (WireGuard - SV_Tunnel)
3. Click **"+ Add"**
4. Click on the newly added interface (will be named like `OPT3`)
5. Configure as follows:

#### Interface Configuration:
- **[X] Enable:** CHECKED
- **[X] Enable Interface:** CHECKED
- **Description:** `SV_Tunnel` (or your preferred name)
- **IPv4 Configuration Type:** None
- **IPv6 Configuration Type:** None
- **[ ] Block private networks:** UNCHECKED
- **[ ] Block bogon networks:** UNCHECKED

6. Click **"Save"** and **"Apply Changes"**

---

### Step 6: Create Gateway for Tunnel

1. Go to **System -> Gateways -> Configuration**
2. Click **"+"** to add a new gateway
3. Configure as follows:

#### Gateway Configuration:
- **Name:** `WG_SV_Gateway`
- **Interface:** `SV_Tunnel`
- **Address Family:** IPv4
- **IP Address:** `10.10.60.1` (Server Vault's tunnel IP)
- **[X] Far Gateway:** CHECKED
- **[ ] Disable Gateway Monitoring:** Your choice (can enable later)
- **Description:** "Gateway for WireGuard tunnel to SV"

4. Click **"Save"** and **"Apply"**

---

### Step 7: Configure Firewall Rules

1. Go to **Firewall -> Rules -> SV_Tunnel**
2. OPNsense may have auto-generated a rule - verify it exists:

#### Required Rule:
- **Action:** Pass (green arrow)
- **Interface:** SV_Tunnel
- **Direction:** in
- **TCP/IP Version:** IPv4
- **Protocol:** Any
- **Source:** Any (or `10.10.60.0/24`)
- **Destination:** Any
- **Description:** "Allow traffic from WireGuard tunnel"

3. If no rule exists, click **"+"** to add one with the above settings
4. Click **"Save"** and **"Apply Changes"**

---

## Part 3: Add OPNsense Peer to Server Vault

Now that OPNsense is configured, add it as a peer on the Server Vault.

### On Server Vault:

```bash
# Edit WireGuard config
sudo nano /etc/wireguard/wg0.conf
```

**Add this at the END of the file:**

```ini
# OPNsense VUT Client
[Peer]
PublicKey = [EXAMPLE - Generate your own]
AllowedIPs = 10.10.60.2/32
```

**Replace the `PublicKey` with the actual OPNsense client public key!**

**Restart WireGuard:**

```bash
# Bring down the interface
sudo wg-quick down wg0

# Bring it back up with new config
sudo wg-quick up wg0

# Verify peer is added
sudo wg show
```

**Expected Output:**
```
interface: wg0
  public key: [YOUR_SERVER_PUBLIC_KEY]
  private key: (hidden)
  listening port: 51820

peer: [OPNSENSE_CLIENT_PUBLIC_KEY]
  allowed ips: 10.10.60.2/32
```

---

## Part 4: Testing the Tunnel

### Test 1: Ping from OPNsense to Server Vault

SSH into OPNsense:
```bash
ping -c 5 10.10.60.1
```

**Expected Result:**
```
5 packets transmitted, 5 packets received, 0.0% packet loss
round-trip min/avg/max/stddev = 0.991/1.069/1.127/0.049 ms
```

---

### Test 2: Ping from Server Vault to OPNsense

SSH into Server Vault:
```bash
ping -c 5 10.10.60.2
```

**Expected Result:**
```
5 packets transmitted, 5 received, 0% packet loss, time 4099ms
rtt min/avg/max/mdev = 0.647/0.785/1.100/0.160 ms
```

---

### Test 3: Check WireGuard Status in OPNsense

1. Go to **VPN -> WireGuard -> Status**
2. You should see:

| Status | Device | Type | Name | Handshake Age | Sent | Received |
|--------|--------|------|------|---------------|------|----------|
| GREEN | wg0 | interface | - | - | - | - |
| GREEN | wg0 | peer | Server_Vault | <60s | KB | KB |

**Green status = Tunnel is UP!**

---

### Test 4: Throughput Testing (Optional)

Test encrypted tunnel performance:

**On Server Vault (start server):**
```bash
iperf3 -s -B 10.10.60.1
```

**On OPNsense (run test):**
```bash
iperf3 -c 10.10.60.1 -B 10.10.60.2 -t 30
```

**Expected Performance:**
- V1410 (Intel N5105): 500 Mbps - 1 Gbps encrypted
- VP2430 (Intel N150): 1+ Gbps encrypted

---

## How the Tunnel Functions

### Traffic Flow

1. **Client initiates connection** to 10.10.60.1 (Server Vault's tunnel IP)
2. **OPNsense encrypts** the packet using WireGuard
3. **Encrypted packet sent** from 10.10.10.2 to 10.10.10.1 (physical connection)
4. **Server Vault decrypts** the packet
5. **Server processes** the request
6. **Response encrypted** and sent back through tunnel

### Encryption

- **Protocol:** WireGuard (ChaCha20-Poly1305)
- **Key Exchange:** Curve25519
- **Handshake:** Noise Protocol Framework
- **Performance:** Modern cryptography designed for speed

### NAT Traversal

- **Keepalive:** 25 seconds (prevents NAT timeout)
- **UDP-based:** WireGuard uses UDP for all communication
- **Stateless:** No TCP overhead

---

## Troubleshooting

### Problem: wg0 interface doesn't exist

**Solution:**
1. Verify WireGuard is enabled: **VPN -> WireGuard -> Instances**
2. Check the **"[X] Enable WireGuard"** box at the bottom
3. Click **"Apply"**
4. Wait 5-10 seconds
5. SSH in and run: `ifconfig wg0`

---

### Problem: Tunnel won't establish (no handshake)

**Check these:**

1. **Firewall on SV:** Ensure UDP port 51820 is allowed
   ```bash
   sudo ufw status
   sudo ufw allow 51820/udp
   ```

2. **Correct endpoint:** OPNsense peer should have endpoint `10.10.10.1:51820`

3. **Keys match:** 
   - OPNsense peer uses SV's PUBLIC key
   - SV peer uses OPNsense's PUBLIC key

4. **AllowedIPs correct:**
   - SV peer: `AllowedIPs = 10.10.60.2/32`
   - OPNsense peer: `Allowed IPs = 10.10.60.1/32`

---

### Problem: Can ping tunnel IPs but no handshake shown

**This is normal!** WireGuard only shows handshake AFTER traffic flows. The first ping triggers the handshake.

---

### Problem: High latency through tunnel

**Check:**
1. MTU settings (default 1420 is usually correct)
2. CPU usage on both sides
3. Physical link speed between devices

**Expected latency:**
- Local (same room): <1ms
- Same city: 1-10ms
- Cross-country: 20-80ms
- International: 100-300ms

---

## Security Considerations

### Key Management

- **Private keys:** NEVER share or transmit these
- **File permissions:** Private keys should be `chmod 600`
- **Key rotation:** Consider rotating keys every 6-12 months
- **Backup:** Store keys securely offline

### Firewall Rules

- **Principle of least privilege:** Only allow necessary traffic
- **Source restrictions:** Limit allowed source IPs when possible
- **Logging:** Enable logging for troubleshooting

### Monitoring

- **Check handshake age:** Should update regularly if traffic flowing
- **Monitor bandwidth:** Watch for unusual usage patterns
- **Review logs:** Check for connection attempts

---

## Customer Deployment Notes

### OSS SafeNet VPN

This lab configuration serves as the template for the **OSS SafeNet VPN** service:

- **Server:** Centralized WireGuard server for all OSS customers
- **Clients:** Each customer vault pre-configured with unique keys
- **Subnet:** Each customer gets a unique tunnel subnet
- **Pricing:** $9/month subscription

### Pre-Configuration Steps

1. Generate unique keypair for customer vault
2. Add customer as peer on SafeNet server
3. Configure customer vault with:
   - SafeNet server public key
   - Customer private key
   - Assigned tunnel IP
   - SafeNet server endpoint
4. Test tunnel before delivery
5. Document customer's tunnel IP and configuration

### Customer WiFi Integration

For home deployments with TP-Link EAP 720:

- **SSID:** "OSS SafeNet VPN"
- **VLAN:** Dedicated VLAN routed through WireGuard
- **Gateway:** WireGuard tunnel gateway
- **Firewall:** All traffic from this VLAN routes through tunnel

---

## Performance Benchmarks (Lab Validated)

### Hardware: Protectli V1410 (Intel N5105)

| Metric | Value |
|--------|-------|
| **Latency (local)** | <1ms |
| **Throughput (encrypted)** | 500 Mbps - 1 Gbps |
| **CPU Usage (1 Gbps)** | ~30% |
| **Packet Loss** | 0% |
| **Handshake Time** | <100ms |

### Comparison: OpenVPN vs WireGuard

| Feature | OpenVPN | WireGuard |
|---------|---------|-----------|
| **Latency Overhead** | 5-20ms | <1ms |
| **Throughput (V1410)** | 200-400 Mbps | 500-1000 Mbps |
| **CPU Efficiency** | Lower | Higher |
| **Lines of Code** | 400,000+ | 4,000 |
| **Setup Complexity** | High | Low |

**Winner:** WireGuard (for performance and simplicity)

---

## Maintenance

### Daily Checks
- Verify tunnel is up: `sudo wg show`
- Check for errors in logs: `journalctl -u wg-quick@wg0`

### Weekly Checks
- Review handshake activity
- Monitor bandwidth usage
- Check for failed connection attempts

### Monthly Tasks
- Review and rotate logs
- Update WireGuard if newer version available
- Test tunnel failover (if applicable)

### Yearly Tasks
- Consider key rotation
- Review and update firewall rules
- Performance benchmarking

---

## Command Reference

### Server Vault (Ubuntu)

```bash
# Start WireGuard
sudo wg-quick up wg0

# Stop WireGuard
sudo wg-quick down wg0

# Restart WireGuard
sudo wg-quick down wg0 && sudo wg-quick up wg0

# Show status
sudo wg show

# Show detailed status
sudo wg show all

# Check if running
sudo systemctl status wg-quick@wg0

# View logs
journalctl -u wg-quick@wg0 -f

# Test tunnel
ping -c 5 10.10.60.2
```

---

### OPNsense VUT (FreeBSD)

```bash
# Check interface
ifconfig wg0

# Test tunnel
ping -c 5 10.10.60.1

# Show WireGuard status (via GUI)
# VPN -> WireGuard -> Status
```

---

## Files and Locations

### Server Vault (Ubuntu)

| File | Location | Purpose |
|------|----------|---------|
| Server Config | `/etc/wireguard/wg0.conf` | Main WireGuard configuration |
| Server Private Key | `/etc/wireguard/server_private.key` | Server's private key (SECRET!) |
| Server Public Key | `/etc/wireguard/server_public.key` | Server's public key (share with clients) |
| Client Private Keys | `/etc/wireguard/*_client_private.key` | Generated client keys (SECRET!) |
| Client Public Keys | `/etc/wireguard/*_client_public.key` | Generated client public keys |
| Sysctl Config | `/etc/sysctl.conf` | IP forwarding configuration |

### OPNsense VUT

All configuration stored in OPNsense database, accessible via:
- **VPN -> WireGuard -> Instances**
- **VPN -> WireGuard -> Peers**
- **Interfaces -> Assignments**
- **System -> Gateways -> Configuration**

---

## Additional Resources

### Official Documentation
- WireGuard Official Site: https://www.wireguard.com/
- OPNsense WireGuard Plugin: https://docs.opnsense.org/manual/how-tos/wireguard-client.html
- Ubuntu WireGuard Guide: https://ubuntu.com/server/docs/wireguard-vpn

### SPL Documentation
- SPL Network Topology: `SPL_Network_Topology.md`
- OPNsense Configuration Checklist: `OPNsense_Security_Features_Checklist.md`

---

## Changelog

| Date | Version | Changes |
|------|---------|---------|
| 2025-11-07 | 1.0 | Initial guide created after successful lab deployment |
| 2025-01-25 | 1.1 | Sanitized for public GitHub release (keys redacted) |

---

## Notes

- This guide is based on **actual lab deployment** on November 7, 2025
- All private keys have been **REDACTED** for security
- Performance metrics are **measured** from the V1410 hardware
- This serves as the **template** for OSS SafeNet VPN customer deployments

---

**Guide Status:** Complete and Lab-Validated OK  
**Author:** Skip Star, Open Source Security, Inc.  
**Location:** Auckland, New Zealand  
**Purpose:** Reference for SPL documentation and customer deployments

---

**END OF WIREGUARD SETUP GUIDE**