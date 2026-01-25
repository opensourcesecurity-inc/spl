#!/bin/bash
# SPLv2 Client Vault (SV) Setup Script - Part 1: Core Setup and Configuration
# This script sets up the SPLv2 Client Vault and provides traffic generation
# capabilities matching the TRV Web Server Farm patterns

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Network configuration
DUT_IP="10.10.20.1"
TRV_IP="10.10.10.1"
CWV_IP="10.10.50.1"

# Directory structure
BASE_DIR="$HOME/splv2-sv"
SCRIPTS_DIR="$BASE_DIR/scripts"
LOGS_DIR="$BASE_DIR/logs"
CAPTURES_DIR="$BASE_DIR/captures"
CONFIG_DIR="$BASE_DIR/config"

# Traffic profiles
declare -A TRAFFIC_PROFILES=(
    ["home"]="Home User Traffic Profile: 75% HTTPS/Web, 20% Streaming/Gaming, 5% Other"
    ["home_office"]="Home Office Traffic Profile: 65% HTTPS/Web, 15% Streaming, 15% Business Apps, 5% Other"
    ["small_business"]="Small Business Traffic Profile: 50% HTTPS/Web, 30% Business Apps, 15% Cloud Services, 5% Other"
    ["saturation"]="Bandwidth Saturation Test: Maximum throughput on all protocols"
)

# Function to display banner
display_banner() {
    clear
    echo -e "${BLUE}+------------------------------------------------------------+${NC}"
    echo -e "${BLUE}|                                                            |${NC}"
    echo -e "${BLUE}|${GREEN}             SPLv2 Client Vault (SV) Setup                   ${BLUE}|${NC}"
    echo -e "${BLUE}|                                                            |${NC}"
    echo -e "${BLUE}+------------------------------------------------------------+${NC}"
    echo
}

# Function to log messages
log() {
    local level=$1
    local message=$2
    local color=$NC

    case $level in
        INFO) color=$GREEN ;;
        WARN) color=$YELLOW ;;
        ERROR) color=$RED ;;
    esac

    echo -e "[$(date '+%Y-%m-%d %H:%M:%S')] ${color}${level}${NC}: ${message}"
}

# Function to check if command was successful
check_success() {
    if [ $? -eq 0 ]; then
        log "INFO" "$1"
        return 0
    else
        log "ERROR" "$2"
        return 1
    fi
}

# Function to install dependencies
install_dependencies() {
    log "INFO" "Installing required packages..."

    # Update package lists
    sudo apt update
    check_success "Package lists updated" "Failed to update package lists"

    # Install packages
    sudo apt install -y \
        curl wget git \
        ethtool net-tools iperf3 \
        tcpdump tshark \
        python3-pip python3-dev \
        netcat-openbsd dnsutils \
        apache2-utils bc nftables

    check_success "Packages installed successfully" "Failed to install some packages"

    # Enable nftables
    sudo systemctl enable nftables
    sudo systemctl start nftables
    check_success "nftables service started" "Failed to start nftables service"

    return 0
}

# Function to set up the network
setup_network() {
    log "INFO" "Setting up network configuration..."

    # Get network interfaces
    INTERFACES=($(ip -o link show | awk -F': ' '{print $2}' | grep -v lo))

    # Prompt for management interface
    echo "Available network interfaces:"
    for i in "${!INTERFACES[@]}"; do
        echo "  $((i+1)). ${INTERFACES[$i]}"
    done

    read -p "Select management interface (DHCP) [1]: " mgmt_choice
    mgmt_choice=${mgmt_choice:-1}
    MGMT_IFACE=${INTERFACES[$((mgmt_choice-1))]}

    read -p "Select DUT connection interface [2]: " dut_choice
    dut_choice=${dut_choice:-2}
    DUT_IFACE=${INTERFACES[$((dut_choice-1))]}

    read -p "Select CWV connection interface [3]: " cwv_choice
    cwv_choice=${cwv_choice:-3}
    CWV_IFACE=${INTERFACES[$((cwv_choice-1))]}

    # Generate netplan configuration
    NETPLAN_CONFIG="network:\n  version: 2\n  ethernets:\n"
    NETPLAN_CONFIG+="    $MGMT_IFACE:\n      dhcp4: true\n"
    NETPLAN_CONFIG+="    $DUT_IFACE:\n      addresses: [10.10.20.2/30]\n"
    NETPLAN_CONFIG+="      routes:\n        - to: 10.10.10.0/30\n          via: 10.10.20.1\n"
    NETPLAN_CONFIG+="    $CWV_IFACE:\n      addresses: [10.10.50.2/30]\n"

    echo -e "$NETPLAN_CONFIG" > /tmp/netplan-config.yaml

    # Show the configuration and ask for confirmation
    echo -e "${YELLOW}Generated netplan configuration:${NC}"
    echo -e "$NETPLAN_CONFIG"
    echo

    read -p "Apply this network configuration? [y/N]: " apply_netplan
    if [[ $apply_netplan =~ ^[Yy]$ ]]; then
        sudo cp /tmp/netplan-config.yaml /etc/netplan/00-installer-config.yaml
        sudo chmod 600 /etc/netplan/00-installer-config.yaml
        sudo netplan apply
        check_success "Network configuration applied" "Failed to apply network configuration"

        # Add routes if netplan fails to apply them
        sleep 2
        ping -c 1 -W 2 $DUT_IP > /dev/null 2>&1
        if [ $? -ne 0 ]; then
            log "WARN" "DUT not reachable, trying to add routes manually..."
            sudo ip route add 10.10.10.0/30 via $DUT_IP
        fi
    else
        log "INFO" "Network configuration not applied"
    fi

    # Optimize network performance
    log "INFO" "Optimizing network performance..."
    cat > /tmp/network-tuning.conf << EOF
net.core.rmem_max=16777216
net.core.wmem_max=16777216
net.ipv4.tcp_rmem=4096 87380 16777216
net.ipv4.tcp_wmem=4096 65536 16777216
net.core.netdev_max_backlog=30000
net.ipv4.tcp_mtu_probing=1
net.ipv4.tcp_congestion_control=bbr
EOF

    sudo cp /tmp/network-tuning.conf /etc/sysctl.d/10-network-tuning.conf
    sudo sysctl -p /etc/sysctl.d/10-network-tuning.conf
    check_success "Network performance optimized" "Failed to apply network optimizations"

    return 0
}

# Function to create traffic control script
create_traffic_control() {
    log "INFO" "Creating traffic monitoring script..."

    mkdir -p "$SCRIPTS_DIR"
    cat > "$SCRIPTS_DIR/traffic-control.sh" << 'EOF'
#!/bin/bash
# Traffic Monitoring and Control Script using nftables

MODE=$1

case $MODE in
  monitor)
    echo "Setting to Monitor Mode (allows all traffic with logging)"

    # Flush any existing rules
    sudo nft flush ruleset

    # Create a new table and chain
    sudo nft add table inet filter
    sudo nft add chain inet filter input { type filter hook input priority 0 \; }
    sudo nft add chain inet filter forward { type filter hook forward priority 0 \; }
    sudo nft add chain inet filter output { type filter hook output priority 0 \; }

    # Set default policies
    sudo nft add rule inet filter input counter accept
    sudo nft add rule inet filter forward counter accept
    sudo nft add rule inet filter output counter accept

    # Add logging for traffic from DUT
    sudo nft add rule inet filter input iifname enp1s0 counter log prefix \"SV-RECEIVED: \"

    echo "Monitor mode enabled. All traffic is being logged but not blocked."
    ;;

  block)
    echo "Setting to Block Mode (blocks all except SSH and established connections)"

    # Flush any existing rules
    sudo nft flush ruleset

    # Create a new table and chain
    sudo nft add table inet filter
    sudo nft add chain inet filter input { type filter hook input priority 0 \; policy drop \; }
    sudo nft add chain inet filter forward { type filter hook forward priority 0 \; policy drop \; }
    sudo nft add chain inet filter output { type filter hook output priority 0 \; policy accept \; }

    # Allow loopback traffic
    sudo nft add rule inet filter input iifname lo accept

    # Allow established and related connections
    sudo nft add rule inet filter input ct state established,related accept

    # Allow SSH
    sudo nft add rule inet filter input tcp dport 22 counter accept

    # Log dropped packets
    sudo nft add rule inet filter input counter log prefix \"SV-DROPPED: \"

    echo "Block mode enabled. All incoming traffic except SSH and established connections is blocked."
    ;;

  off)
    echo "Disabling traffic filtering and logging"
    sudo nft flush ruleset
    echo "All traffic filtering and logging disabled."
    ;;

  status)
    echo "Current nftables rules:"
    sudo nft list ruleset
    ;;

  *)
    echo "Usage: $0 {monitor|block|off|status}"
    echo "  monitor: Log all traffic without blocking"
    echo "  block: Block all traffic except SSH and established connections"
    echo "  off: Disable all filtering and logging"
    echo "  status: Show current rules"
    exit 1
    ;;
esac

exit 0
EOF

    chmod +x "$SCRIPTS_DIR/traffic-control.sh"
    check_success "Traffic monitoring script created" "Failed to create traffic monitoring script"

    return 0
}

# Function to create traffic generation script
create_traffic_generator() {
    log "INFO" "Creating traffic generation script..."

    mkdir -p "$SCRIPTS_DIR"
    cat > "$SCRIPTS_DIR/generate-traffic.sh" << 'EOF'
#!/bin/bash
# SPLv2 Client Traffic Generator Script

# Default values
TARGET="${1:-10.10.10.1}"
DURATION="${2:-300}"
PROFILE="${3:-home}"
INTENSITY="${4:-medium}"

# Ensure log directory exists
LOGS_DIR="$HOME/splv2-sv/logs"
mkdir -p "$LOGS_DIR"

# Log file
LOG_FILE="$LOGS_DIR/traffic_${PROFILE}_$(date +%Y%m%d_%H%M%S).log"

# Print banner
echo "============================================================"
echo "  SPLv2 Client Traffic Generator"
echo "  Target: $TARGET"
echo "  Duration: $DURATION seconds"
echo "  Profile: $PROFILE"
echo "  Intensity: $INTENSITY"
echo "  Log: $LOG_FILE"
echo "============================================================"

# Log start
echo "Starting traffic generation at $(date)" > "$LOG_FILE"
echo "Profile: $PROFILE, Intensity: traffic intensity:$INTENSITY, Target: $TARGET" >> "$LOG_FILE"

# Calculate traffic distribution based on profile
case $PROFILE in
  home)
    # 75% HTTPS/Web, 20% Streaming/Gaming, 5% Other
    WEB_WEIGHT=75
    STREAM_WEIGHT=20
    OTHER_WEIGHT=5
    BUSINESS_WEIGHT=0
    CLOUD_WEIGHT=0
    echo "Home User Traffic Profile" >> "$LOG_FILE"
    ;;

  home_office)
    # 65% HTTPS/Web, 15% Streaming, 15% Business Apps, 5% Other
    WEB_WEIGHT=65
    STREAM_WEIGHT=15
    OTHER_WEIGHT=5
    BUSINESS_WEIGHT=15
    CLOUD_WEIGHT=0
    echo "Home Office Traffic Profile" >> "$LOG_FILE"
    ;;

  small_business)
    # 50% HTTPS/Web, 30% Business Apps, 15% Cloud Services, 5% Other
    WEB_WEIGHT=50
    STREAM_WEIGHT=0
    OTHER_WEIGHT=5
    BUSINESS_WEIGHT=30
    CLOUD_WEIGHT=15
    echo "Small Business Traffic Profile" >> "$LOG_FILE"
    ;;

  saturation)
    # Maximum throughput test with balanced protocols
    WEB_WEIGHT=34
    STREAM_WEIGHT=33
    OTHER_WEIGHT=0
    BUSINESS_WEIGHT=33
    CLOUD_WEIGHT=0
    echo "Bandwidth Saturation Test" >> "$LOG_FILE"
    ;;

  *)
    echo "Invalid profile: $PROFILE. Using home profile."
    WEB_WEIGHT=75
    STREAM_WEIGHT=20
    OTHER_WEIGHT=5
    BUSINESS_WEIGHT=0
    CLOUD_WEIGHT=0
    echo "Home User Traffic Profile (default)" >> "$LOG_FILE"
    ;;
esac

# Set timing based on intensity
case $INTENSITY in
  low)
    HTTP_DELAY=3.0
    HTTPS_DELAY=4.0
    STREAM_DELAY=10.0
    GAMING_DELAY=3.0
    BUSINESS_DELAY=8.0
    CLOUD_DELAY=10.0
    OTHER_DELAY=5.0
    echo "Low Intensity Traffic" >> "$LOG_FILE"
    ;;

  medium)
    HTTP_DELAY=1.5
    HTTPS_DELAY=2.0
    STREAM_DELAY=5.0
    GAMING_DELAY=1.5
    BUSINESS_DELAY=4.0
    CLOUD_DELAY=5.0
    OTHER_DELAY=3.0
    echo "Medium Intensity Traffic (default)" >> "$LOG_FILE"
    ;;

  high)
    HTTP_DELAY=0.5
    HTTPS_DELAY=0.8
    STREAM_DELAY=2.0
    GAMING_DELAY=0.5
    BUSINESS_DELAY=1.0
    CLOUD_DELAY=2.0
    OTHER_DELAY=1.0
    echo "High Intensity Traffic" >> "$LOG_FILE"
    ;;

  ultra)
    HTTP_DELAY=0.1
    HTTPS_DELAY=0.1
    STREAM_DELAY=0.1
    GAMING_DELAY=0.1
    BUSINESS_DELAY=0.1
    CLOUD_DELAY=0.1
    OTHER_DELAY=0.1
    echo "Ultra-High Intensity Traffic" >> "$LOG_FILE"
    ;;

  *)
    echo "Invalid intensity: $INTENSITY. Using medium."
    HTTP_DELAY=1.5
    HTTPS_DELAY=2.0
    STREAM_DELAY=5.0
    GAMING_DELAY=1.5
    BUSINESS_DELAY=4.0
    CLOUD_DELAY=5.0
    OTHER_DELAY=3.0
    echo "Medium Intensity Traffic (default)" >> "$LOG_FILE"
    ;;
esac

# Start time
START_TIME=$(date +%s)
END_TIME=$((START_TIME + DURATION))

# HTTP pages to request
HTTP_PAGES=("/" "/index.html" "/about.html" "/contact.html" "/services.html")

# FTP files to request
FTP_FILES=("test_10mb.bin" "test_100mb.bin" "test_1gb.bin")

# Initialize counters for traffic statistics
WEB_BYTES_SENT=0
STREAM_BYTES_SENT=0
BUSINESS_BYTES_SENT=0
CLOUD_BYTES_SENT=0
OTHER_BYTES_SENT=0
TOTAL_BYTES_SENT=0

# Statistics output interval (in seconds)
STATS_INTERVAL=10
LAST_STATS_TIME=$START_TIME

# Generate traffic functions with byte tracking
generate_web_traffic() {
    if [ $WEB_WEIGHT -eq 0 ]; then
        return
    fi

    local debug_rand=$((RANDOM % 100))
    echo "DEBUG: Random value: $debug_rand" >> "$LOG_FILE"
    echo "DEBUG: Generating web traffic" >> "$LOG_FILE"
    echo "$(date +%H:%M:%S) - Generating web traffic..." >> "$LOG_FILE"

    local bytes_sent=0

    # HTTP request to a random page
    if [ $((RANDOM % 100)) -lt 40 ]; then
        page=${HTTP_PAGES[$RANDOM % ${#HTTP_PAGES[@]}]}
        echo "$(date +%H:%M:%S) HTTP GET $page" >> "$LOG_FILE"
        local size=$(curl -s "http://$TARGET:8000$page" | wc -c)
        bytes_sent=$((bytes_sent + size))
    fi

    # HTTPS request (more common than HTTP)
    if [ $((RANDOM % 100)) -lt 60 ]; then
        echo "$(date +%H:%M:%S) HTTPS request" >> "$LOG_FILE"
        local size=$(curl -sk "https://$TARGET:8443/" | wc -c)
        bytes_sent=$((bytes_sent + size))
    fi

    # Update traffic statistics
    WEB_BYTES_SENT=$((WEB_BYTES_SENT + bytes_sent))
    TOTAL_BYTES_SENT=$((TOTAL_BYTES_SENT + bytes_sent))

    echo "DEBUG: Web traffic delay: $HTTP_DELAY seconds" >> "$LOG_FILE"
    # Sleep with randomized delay
    sleep $(echo "$HTTP_DELAY * 0.8 + $HTTP_DELAY * 0.4 * $RANDOM / 32767" | bc)
}

generate_streaming_traffic() {
    if [ $STREAM_WEIGHT -eq 0 ]; then
        return
    fi

    echo "$(date +%H:%M:%S) - Generating streaming traffic..." >> "$LOG_FILE"

    local bytes_sent=0

    # Video streaming simulation
    if [ $((RANDOM % 100)) -lt 70 ]; then
        echo "$(date +%H:%M:%S) Media stream request" >> "$LOG_FILE"
        local size=$(curl -s "http://$TARGET:8096/items" | wc -c)
        bytes_sent=$((bytes_sent + size))

        # Simulate continued streaming with multiple requests
        local stream_duration=$((RANDOM % 20 + 5))
        echo "DEBUG: Streaming for $stream_duration seconds" >> "$LOG_FILE"
        local stream_start=$(date +%s)
        local stream_end=$((stream_start + stream_duration))

        while [ $(date +%s) -lt $stream_end ]; do
            # Request video segments
            local segment_size=$(curl -s "http://$TARGET:8096/video/segments" | wc -c)
            bytes_sent=$((bytes_sent + segment_size))
            sleep 2
        done
    fi

    # Gaming traffic (shorter UDP packets)
    if [ $((RANDOM % 100)) -lt 30 ]; then
        echo "$(date +%H:%M:%S) Gaming UDP traffic" >> "$LOG_FILE"
        for i in {1..10}; do
            echo "GAME_DATA_PACKET" | nc -u -w0 $TARGET 27015 > /dev/null 2>&1
            bytes_sent=$((bytes_sent + 16))  # Approximate UDP packet size
            sleep 0.1
        done
    fi

    # Update traffic statistics
    STREAM_BYTES_SENT=$((STREAM_BYTES_SENT + bytes_sent))
    TOTAL_BYTES_SENT=$((TOTAL_BYTES_SENT + bytes_sent))

    # Sleep with randomized delay
    sleep $STREAM_DELAY
}

generate_business_traffic() {
    if [ $BUSINESS_WEIGHT -eq 0 ]; then
        return
    fi

    echo "$(date +%H:%M:%S) - Generating business app traffic..." >> "$LOG_FILE"

    local bytes_sent=0

    # Email traffic simulation
    if [ $((RANDOM % 100)) -lt 40 ]; then
        echo "$(date +%H:%M:%S) Email traffic (IMAP)" >> "$LOG_FILE"
        echo "a1 LOGIN user password" | nc -w1 $TARGET 143 > /dev/null 2>&1
        bytes_sent=$((bytes_sent + 24))
        echo "a2 LIST \"\" *" | nc -w1 $TARGET 143 > /dev/null 2>&1
        bytes_sent=$((bytes_sent + 12))
        echo "a3 LOGOUT" | nc -w1 $TARGET 143 > /dev/null 2>&1
        bytes_sent=$((bytes_sent + 10))
    fi

    # FTP file transfer
    if [ $((RANDOM % 100)) -lt 20 ]; then
        echo "$(date +%H:%M:%S) FTP download" >> "$LOG_FILE"
        file=${FTP_FILES[$RANDOM % ${#FTP_FILES[@]}]}
        echo -e "user ftpuser password\nget $file /dev/null\nquit" | nc $TARGET 2121 > /dev/null 2>&1
        bytes_sent=$((bytes_sent + 50))  # Command bytes

        # Estimate file size based on filename
        case $file in
            *10mb*) bytes_sent=$((bytes_sent + 10485760)) ;;  # 10MB
            *100mb*) bytes_sent=$((bytes_sent + 104857600)) ;;  # 100MB
            *1gb*) bytes_sent=$((bytes_sent + 1073741824)) ;;  # 1GB
            *) bytes_sent=$((bytes_sent + 1048576)) ;;  # Default: 1MB
        esac
    fi

    # Update traffic statistics
    BUSINESS_BYTES_SENT=$((BUSINESS_BYTES_SENT + bytes_sent))
    TOTAL_BYTES_SENT=$((TOTAL_BYTES_SENT + bytes_sent))

    # Sleep with randomized delay
    sleep $BUSINESS_DELAY
}

generate_cloud_traffic() {
    if [ $CLOUD_WEIGHT -eq 0 ]; then
        return
    fi

    echo "$(date +%H:%M:%S) - Generating cloud service traffic..." >> "$LOG_FILE"

    local bytes_sent=0

    # API calls simulation
    if [ $((RANDOM % 100)) -lt 60 ]; then
        echo "$(date +%H:%M:%S) Cloud API call" >> "$LOG_FILE"
        local size=$(curl -sk "https://$TARGET:8443/api/data" | wc -c)
        bytes_sent=$((bytes_sent + size))
    fi

    # Object storage simulation
    if [ $((RANDOM % 100)) -lt 40 ]; then
        echo "$(date +%H:%M:%S) Cloud storage operation" >> "$LOG_FILE"
        local upload_size=10240  # 10KB
        dd if=/dev/urandom bs=1K count=10 2>/dev/null | \
        curl -sk -X PUT -d @- "https://$TARGET:8443/storage/object" > /dev/null 2>&1
        bytes_sent=$((bytes_sent + upload_size))
    fi

    # Update traffic statistics
    CLOUD_BYTES_SENT=$((CLOUD_BYTES_SENT + bytes_sent))
    TOTAL_BYTES_SENT=$((TOTAL_BYTES_SENT + bytes_sent))

    # Sleep with randomized delay
    sleep $CLOUD_DELAY
}

generate_other_traffic() {
    if [ $OTHER_WEIGHT -eq 0 ]; then
        return
    fi

    echo "$(date +%H:%M:%S) - Generating other traffic..." >> "$LOG_FILE"

    local bytes_sent=0

    # DNS query
    if [ $((RANDOM % 100)) -lt 50 ]; then
        echo "$(date +%H:%M:%S) DNS query" >> "$LOG_FILE"
        dig @$TARGET google.com > /dev/null 2>&1
        bytes_sent=$((bytes_sent + 64))  # Approximate DNS packet size
    fi

    # ICMP
    if [ $((RANDOM % 100)) -lt 30 ]; then
        echo "$(date +%H:%M:%S) ICMP ping" >> "$LOG_FILE"
        ping -c 1 $TARGET > /dev/null 2>&1
        bytes_sent=$((bytes_sent + 84))  # Approximate ICMP packet size
    fi

    # Update traffic statistics
    OTHER_BYTES_SENT=$((OTHER_BYTES_SENT + bytes_sent))
    TOTAL_BYTES_SENT=$((TOTAL_BYTES_SENT + bytes_sent))

    # Sleep with randomized delay
    sleep $OTHER_DELAY
}

# Traffic generation loop with concurrent traffic types
echo "Generating traffic until $(date -d @$END_TIME)..."
PROGRESS_SHOWN=0

run_concurrent_traffic() {
    while [ $(date +%s) -lt $END_TIME ]; do
        current_time=$(date +%s)
        elapsed=$((current_time - START_TIME))
        progress=$((elapsed * 100 / DURATION))

        # Show progress every 10%
        if [ $((progress / 10)) -gt $((PROGRESS_SHOWN / 10)) ]; then
            PROGRESS_SHOWN=$progress
            echo -ne "Progress: ${progress}%\r"
            echo "DEBUG: Progress update: ${progress}%" >> "$LOG_FILE"
        fi

        # Output statistics every STATS_INTERVAL
        if [ $((current_time - LAST_STATS_TIME)) -ge $STATS_INTERVAL ]; then
            # Calculate rates in KB/s
            local elapsed_stats=$((current_time - LAST_STATS_TIME))
            local rate_total=$(echo "scale=2; $TOTAL_BYTES_SENT / $elapsed_stats / 1024" | bc)

            echo "STATS,$current_time,$TOTAL_BYTES_SENT,$rate_total,$WEB_BYTES_SENT,$STREAM_BYTES_SENT,$BUSINESS_BYTES_SENT,$CLOUD_BYTES_SENT,$OTHER_BYTES_SENT" >> "$LOG_FILE"
            echo "Traffic statistics at $(date): $rate_total KB/s total"

            # Reset counters
            WEB_BYTES_SENT=0
            STREAM_BYTES_SENT=0
            BUSINESS_BYTES_SENT=0
            CLOUD_BYTES_SENT=0
            OTHER_BYTES_SENT=0
            TOTAL_BYTES_SENT=0
            LAST_STATS_TIME=$current_time
        fi

        # Generate traffic concurrently based on weights
        # Web traffic (always run if weight > 0)
        if [ $WEB_WEIGHT -gt 0 ] && [ $((RANDOM % 100)) -lt $WEB_WEIGHT ]; then
            generate_web_traffic &
            sleep 0.1
        fi

        # Streaming traffic
        if [ $STREAM_WEIGHT -gt 0 ] && [ $((RANDOM % 100)) -lt $STREAM_WEIGHT ]; then
            generate_streaming_traffic &
            sleep 0.1
        fi

        # Business traffic
        if [ $BUSINESS_WEIGHT -gt 0 ] && [ $((RANDOM % 100)) -lt $BUSINESS_WEIGHT ]; then
            generate_business_traffic &
            sleep 0.1
        fi

        # Cloud traffic
        if [ $CLOUD_WEIGHT -gt 0 ] && [ $((RANDOM % 100)) -lt $CLOUD_WEIGHT ]; then
            generate_cloud_traffic &
            sleep 0.1
        fi

        # Other traffic
        if [ $OTHER_WEIGHT -gt 0 ] && [ $((RANDOM % 100)) -lt $OTHER_WEIGHT ]; then
            generate_other_traffic &
            sleep 0.1
        fi

        # Small sleep to control CPU usage
        sleep 0.5
    done
}

# Start the concurrent traffic generation
run_concurrent_traffic

echo "Traffic generation completed at $(date)"
echo "Traffic generation completed at $(date)" >> "$LOG_FILE"
echo "Log file: $LOG_FILE"

exit 0
EOF

    chmod +x "$SCRIPTS_DIR/generate-traffic.sh"
    check_success "Traffic generation script created" "Failed to create traffic generation script"

    return 0
}

# Function to create capture script
create_capture_script() {
    log "INFO" "Creating packet capture script..."

    mkdir -p "$SCRIPTS_DIR"
    cat > "$SCRIPTS_DIR/capture-traffic.sh" << 'EOF'
#!/bin/bash
# Traffic Capture Script

# Default values
INTERFACE="${1:-enp1s0}"
DURATION="${2:-300}"
FILTER="${3:-host 10.10.10.1}"

# Ensure captures directory exists
CAPTURES_DIR="$HOME/splv2-sv/captures"
mkdir -p "$CAPTURES_DIR"

# Capture file
CAPTURE_FILE="$CAPTURES_DIR/capture_$(date +%Y%m%d_%H%M%S).pcap"

echo "Starting packet capture on interface $INTERFACE"
echo "Duration: $DURATION seconds"
echo "Filter: $FILTER"
echo "Output file: $CAPTURE_FILE"

# Start tcpdump
sudo tcpdump -i "$INTERFACE" -s 0 -w "$CAPTURE_FILE" "$FILTER" &
TCPDUMP_PID=$!

# Show progress
START_TIME=$(date +%s)
END_TIME=$((START_TIME + DURATION))

while [ $(date +%s) -lt $END_TIME ] && kill -0 $TCPDUMP_PID 2>/dev/null; do
    current_time=$(date +%s)
    elapsed=$((current_time - START_TIME))
    percent=$((elapsed * 100 / DURATION))

    # Calculate progress bar
    completed=$((percent / 2))
    remaining=$((50 - completed))

    # Create progress bar
    progress_bar="["
    for ((i=0; i<completed; i++)); do progress_bar+="#"; done
    for ((i=0; i<remaining; i++)); do progress_bar+="-"; done
    progress_bar+="]"

    # Show progress
    echo -ne "Progress: $percent% $progress_bar\r"

    sleep 1
done

# Stop tcpdump if it's still running
if kill -0 $TCPDUMP_PID 2>/dev/null; then
    sudo kill $TCPDUMP_PID
    wait $TCPDUMP_PID 2>/dev/null
fi

echo -e "\nCapture completed: $CAPTURE_FILE"

# Show capture summary
FILESIZE=$(du -h "$CAPTURE_FILE" | cut -f1)
PACKETS=$(tcpdump -r "$CAPTURE_FILE" -nn 2>/dev/null | wc -l)

echo "Capture summary:"
echo "  File size: $FILESIZE"
echo "  Packets captured: $PACKETS"
echo

# Detailed protocol breakdown
echo "Protocol breakdown:"
TCP_COUNT=$(tcpdump -r "$CAPTURE_FILE" -nn "tcp" 2>/dev/null | wc -l)
UDP_COUNT=$(tcpdump -r "$CAPTURE_FILE" -nn "udp" 2>/dev/null | wc -l)
ICMP_COUNT=$(tcpdump -r "$CAPTURE_FILE" -nn "icmp or icmp6" 2>/dev/null | wc -l)
HTTP_COUNT=$(tcpdump -r "$CAPTURE_FILE" -nn "tcp port 80 or tcp port 8000" 2>/dev/null | wc -l)
HTTPS_COUNT=$(tcpdump -r "$CAPTURE_FILE" -nn "tcp port 443 or tcp port 8443" 2>/dev/null | wc -l)
DNS_COUNT=$(tcpdump -r "$CAPTURE_FILE" -nn "udp port 53" 2>/dev/null | wc -l)

echo "  TCP: $TCP_COUNT packets"
echo "  UDP: $UDP_COUNT packets"
echo "  ICMP: $ICMP_COUNT packets"
echo "  HTTP: $HTTP_COUNT packets"
echo "  HTTPS: $HTTPS_COUNT packets"
echo "  DNS: $DNS_COUNT packets"
echo

echo "To analyze this capture:"
echo "  sudo tcpdump -r $CAPTURE_FILE -nn"
echo "  tshark -r $CAPTURE_FILE -Y 'http'"

# Create a quick traffic graph if gnuplot is available
if command -v gnuplot &> /dev/null; then
    echo "Generating traffic graph..."
    GRAPH_FILE="${CAPTURE_FILE%.pcap}.png"

    # Extract traffic data by time
    tcpdump -r "$CAPTURE_FILE" -nn -q -tttt | awk '{print $1, $2}' > /tmp/traffic_data.txt

    # Create gnuplot script
    cat > /tmp/plot_script.gp << GNUPLOT
set terminal png size 800,400
set output "$GRAPH_FILE"
set title "Traffic Capture Overview"
set xlabel "Time"
set ylabel "Packet Count"
set grid
set style fill solid
bin_width = 60  # 1 minute bins
bin_number(x) = floor(x/bin_width)
rounded(x) = bin_width * ( bin_number(x) + 0.5 )
set boxwidth bin_width
plot "/tmp/traffic_data.txt" using (rounded(\$1)):(1) smooth frequency with boxes title "Packets per minute"
GNUPLOT

    # Run gnuplot
    gnuplot /tmp/plot_script.gp

    echo "Traffic graph saved as: $GRAPH_FILE"
fi

exit 0
EOF

    chmod +x "$SCRIPTS_DIR/capture-traffic.sh"
    check_success "Packet capture script created" "Failed to create packet capture script"

    return 0
}

# Function to create throughput measurement script
create_throughput_script() {
    log "INFO" "Creating throughput measurement script..."

    mkdir -p "$SCRIPTS_DIR"
    cat > "$SCRIPTS_DIR/measure-throughput.sh" << 'EOF'
#!/bin/bash
# Throughput Measurement Script

# Default values
INTERFACE="${1:-enp1s0}"
DURATION="${2:-60}"
INTERVAL="${3:-1}"

# Ensure logs directory exists
LOGS_DIR="$HOME/splv2-sv/logs"
mkdir -p "$LOGS_DIR"

# Log file
LOG_FILE="$LOGS_DIR/throughput_$(date +%Y%m%d_%H%M%S).csv"

# Function to get RX/TX bytes
get_interface_stats() {
    local iface=$1
    local stats=$(cat /sys/class/net/$iface/statistics/rx_bytes /sys/class/net/$iface/statistics/tx_bytes)
    echo $stats
}

# Print header
echo "Starting throughput measurement on interface $INTERFACE"
echo "Duration: $DURATION seconds"
echo "Sampling interval: $INTERVAL seconds"
echo "Log file: $LOG_FILE"

# Write CSV header
echo "timestamp,rx_bytes,tx_bytes,rx_bytes_delta,tx_bytes_delta,rx_mbps,tx_mbps,total_mbps" > "$LOG_FILE"

# Get initial stats
read rx_prev tx_prev <<< $(get_interface_stats $INTERFACE)

# Start time
START_TIME=$(date +%s)
END_TIME=$((START_TIME + DURATION))
last_time=$START_TIME

# Measurement loop
while [ $(date +%s) -lt $END_TIME ]; do
    # Sleep for the interval
    sleep $INTERVAL

    # Get current stats
    read rx_current tx_current <<< $(get_interface_stats $INTERFACE)
    current_time=$(date +%s)
    time_delta=$((current_time - last_time))

    # Calculate deltas
    rx_delta=$((rx_current - rx_prev))
    tx_delta=$((tx_current - tx_prev))

    # Calculate Mbps (bytes to bits, then to Mbps)
    rx_mbps=$(echo "scale=3; $rx_delta * 8 / 1000000 / $time_delta" | bc)
    tx_mbps=$(echo "scale=3; $tx_delta * 8 / 1000000 / $time_delta" | bc)
    total_mbps=$(echo "scale=3; $rx_mbps + $tx_mbps" | bc)

    # Output current stats
    echo "$(date +%H:%M:%S) - RX: $rx_mbps Mbps, TX: $tx_mbps Mbps, Total: $total_mbps Mbps"

    # Write to CSV
    echo "$current_time,$rx_current,$tx_current,$rx_delta,$tx_delta,$rx_mbps,$tx_mbps,$total_mbps" >> "$LOG_FILE"

    # Update previous values
    rx_prev=$rx_current
    tx_prev=$tx_current
    last_time=$current_time
done

echo "Measurement completed."
echo "Results saved to: $LOG_FILE"

# Generate report if gnuplot is available
if command -v gnuplot &> /dev/null; then
    echo "Generating throughput graph..."
    GRAPH_FILE="${LOG_FILE%.csv}.png"

    # Create gnuplot script
    cat > /tmp/throughput_plot.gp << GNUPLOT
set terminal png size 1000,600
set output "$GRAPH_FILE"
set title "Network Throughput ($INTERFACE)"
set xlabel "Time"
set ylabel "Throughput (Mbps)"
set grid
set xdata time
set timefmt "%s"
set format x "%H:%M:%S"
set key outside right
set style data lines
set style line 1 linecolor rgb "red" linewidth 2
set style line 2 linecolor rgb "blue" linewidth 2
set style line 3 linecolor rgb "green" linewidth 2
plot "$LOG_FILE" using 1:6 title "RX (Mbps)" with lines linestyle 1, \
     "$LOG_FILE" using 1:7 title "TX (Mbps)" with lines linestyle 2, \
     "$LOG_FILE" using 1:8 title "Total (Mbps)" with lines linestyle 3
GNUPLOT

    # Run gnuplot
    gnuplot /tmp/throughput_plot.gp

    echo "Throughput graph saved as: $GRAPH_FILE"
fi

exit 0
EOF

    chmod +x "$SCRIPTS_DIR/measure-throughput.sh"
    check_success "Throughput measurement script created" "Failed to create throughput measurement script"

    return 0
}


# Function to create bandwidth saturation script (continued)
create_saturation_script() {
    log "INFO" "Creating bandwidth saturation script..."

    mkdir -p "$SCRIPTS_DIR"
    cat > "$SCRIPTS_DIR/saturate-bandwidth.sh" << 'EOF'
#!/bin/bash
# Bandwidth Saturation Test Script

# Default values
TARGET="${1:-10.10.10.1}"
DURATION="${2:-60}"
PORT="${3:-5201}"

# Ensure logs directory exists
LOGS_DIR="$HOME/splv2-sv/logs"
mkdir -p "$LOGS_DIR"

# Log file
LOG_FILE="$LOGS_DIR/saturation_$(date +%Y%m%d_%H%M%S).log"

echo "============================================================"
echo "  SPLv2 Client Bandwidth Saturation Test"
echo "  Target: $TARGET"
echo "  Duration: $DURATION seconds"
echo "  Port: $PORT"
echo "  Log: $LOG_FILE"
echo "============================================================"

# Log start
echo "Starting bandwidth saturation test at $(date)" > "$LOG_FILE"

# Verify iperf3 is installed
if ! command -v iperf3 &> /dev/null; then
    echo "Error: iperf3 is not installed. Please install it first."
    echo "Error: iperf3 not found" >> "$LOG_FILE"
    exit 1
fi

# Check connectivity to target
echo "Checking connectivity to $TARGET..."
if ! ping -c 1 -W 2 $TARGET > /dev/null 2>&1; then
    echo "Error: Cannot reach target $TARGET"
    echo "Error: Target unreachable" >> "$LOG_FILE"
    exit 1
fi

# Test if iperf3 server is running
echo "Checking if iperf3 server is running on $TARGET:$PORT..."
if ! nc -z -w 2 $TARGET $PORT > /dev/null 2>&1; then
    echo "Warning: iperf3 server may not be running on $TARGET:$PORT"
    echo "Warning: iperf3 server not detected" >> "$LOG_FILE"
    echo "Continuing anyway, but test may fail."
fi

# Run phases of the saturation test
echo "Running TCP download test (Client to Server)..."
echo "Phase 1: TCP Download Test" >> "$LOG_FILE"
iperf3 -c $TARGET -p $PORT -t $DURATION -i 1 | tee -a "$LOG_FILE"

echo "Running TCP upload test (Server to Client)..."
echo "Phase 2: TCP Upload Test" >> "$LOG_FILE"
iperf3 -c $TARGET -p $PORT -t $DURATION -i 1 -R | tee -a "$LOG_FILE"

echo "Running bidirectional test..."
echo "Phase 3: Bidirectional Test" >> "$LOG_FILE"
iperf3 -c $TARGET -p $PORT -t $DURATION -i 1 --bidir | tee -a "$LOG_FILE"

echo "Running multiple-stream test (8 streams)..."
echo "Phase 4: Multiple Stream Test" >> "$LOG_FILE"
iperf3 -c $TARGET -p $PORT -t $DURATION -i 1 -P 8 | tee -a "$LOG_FILE"

echo "Running UDP test (100 Mbps)..."
echo "Phase 5: UDP Test" >> "$LOG_FILE"
iperf3 -c $TARGET -p $PORT -t $DURATION -i 1 -u -b 100M | tee -a "$LOG_FILE"

echo "Running UDP test (maximum bandwidth)..."
echo "Phase 6: UDP Maximum Bandwidth Test" >> "$LOG_FILE"
iperf3 -c $TARGET -p $PORT -t $DURATION -i 1 -u -b 0 | tee -a "$LOG_FILE"

echo "Bandwidth saturation test completed at $(date)"
echo "Test completed at $(date)" >> "$LOG_FILE"
echo "Results saved to: $LOG_FILE"

exit 0
EOF

    chmod +x "$SCRIPTS_DIR/saturate-bandwidth.sh"
    check_success "Bandwidth saturation script created" "Failed to create bandwidth saturation script"

    return 0
}

# Function to create main menu script
create_main_menu() {
    log "INFO" "Creating main menu script..."

    mkdir -p "$SCRIPTS_DIR"
    cat > "$SCRIPTS_DIR/splv2-sv-menu.sh" << 'EOF'
#!/bin/bash
# SPLv2 Client Vault (SV) Main Menu

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Directories
SCRIPTS_DIR="$HOME/splv2-sv/scripts"
LOGS_DIR="$HOME/splv2-sv/logs"
CAPTURES_DIR="$HOME/splv2-sv/captures"

# Ensure directories exist
mkdir -p "$SCRIPTS_DIR" "$LOGS_DIR" "$CAPTURES_DIR"

# Default values
TRV_IP="10.10.10.1"

# Function to display banner
display_banner() {
    clear
    echo -e "${BLUE}+------------------------------------------------------------+${NC}"
    echo -e "${BLUE}|                                                            |${NC}"
    echo -e "${BLUE}|${GREEN}           SPLv2 Client Vault (SV) Control Panel            ${BLUE}|${NC}"
    echo -e "${BLUE}|                                                            |${NC}"
    echo -e "${BLUE}+------------------------------------------------------------+${NC}"
    echo
}

# Function to show menu
show_menu() {
    echo -e "${YELLOW}TRAFFIC GENERATION${NC}"
    echo "  1) Generate Home User Traffic"
    echo "  2) Generate Home Office Traffic"
    echo "  3) Generate Small Business Traffic"
    echo "  4) Run Bandwidth Saturation Test"
    echo
    echo -e "${YELLOW}TRAFFIC MONITORING${NC}"
    echo "  5) Enable Monitor Mode (log all traffic)"
    echo "  6) Enable Block Mode (block all except SSH)"
    echo "  7) Disable Traffic Filtering"
    echo
    echo -e "${YELLOW}CAPTURE & ANALYSIS${NC}"
    echo "  8) Capture Traffic"
    echo "  9) Measure Throughput"
    echo " 10) Show Traffic Statistics"
    echo
    echo -e "${YELLOW}SYSTEM${NC}"
    echo " 11) Check Network Status"
    echo " 12) View Logs"
    echo
    echo "  0) Exit"
    echo
}

# Function to set traffic intensity and duration
set_traffic_params() {
    # Default values
    local duration=300
    local intensity="medium"

    # Ask for duration
    read -p "Enter traffic duration in seconds [300]: " input_duration
    if [[ -n "$input_duration" ]] && [[ "$input_duration" =~ ^[0-9]+$ ]]; then
        duration=$input_duration
    fi

    # Ask for intensity
    echo "Select traffic intensity:"
    echo "  1) Low"
    echo "  2) Medium (default)"
    echo "  3) High"
    echo "  4) Ultra (saturation mode)"
    read -p "Enter choice [2]: " intensity_choice

    case $intensity_choice in
        1) intensity="low" ;;
        3) intensity="high" ;;
        4) intensity="ultra" ;;
        *) intensity="medium" ;;
    esac

    echo "Duration: $duration seconds, Intensity: $intensity"
    echo

    # Return values
    echo "$duration $intensity"
}

# Function to generate traffic
generate_traffic() {
    local profile=$1

    display_banner
    echo -e "${GREEN}Traffic Generation: $profile Profile${NC}"
    echo

    # Get duration and intensity
    read -r duration intensity <<< $(set_traffic_params)

    # Start traffic generation
    echo -e "${YELLOW}Starting traffic generation...${NC}"
    $SCRIPTS_DIR/generate-traffic.sh $TRV_IP $duration $profile $intensity

    echo
    read -p "Press Enter to continue..."
}

# Function to run saturation test
run_saturation_test() {
    display_banner
    echo -e "${GREEN}Bandwidth Saturation Test${NC}"
    echo

    # Get duration
    read -p "Enter test duration in seconds [60]: " duration
    duration=${duration:-60}

    # Get target port
    read -p "Enter iperf3 server port [5201]: " port
    port=${port:-5201}

    # Start throughput measurement in background
    echo -e "${YELLOW}Starting throughput measurement...${NC}"
    $SCRIPTS_DIR/measure-throughput.sh enp1s0 $duration 1 &
    THROUGHPUT_PID=$!

    # Start saturation test
    echo -e "${YELLOW}Starting bandwidth saturation test...${NC}"
    $SCRIPTS_DIR/saturate-bandwidth.sh $TRV_IP $duration $port

    # Wait for throughput measurement to complete
    wait $THROUGHPUT_PID

    echo
    echo -e "${GREEN}Saturation test completed${NC}"
    echo
    read -p "Press Enter to continue..."
}

# Function to capture traffic
capture_traffic() {
    display_banner
    echo -e "${GREEN}Traffic Capture${NC}"
    echo

    # Get interface
    echo "Available interfaces:"
    interfaces=($(ip -o link show | awk -F': ' '{print $2}' | grep -v lo))
    for i in "${!interfaces[@]}"; do
        echo "  $((i+1))) ${interfaces[$i]}"
    done

    read -p "Select interface [1]: " iface_choice
    iface_choice=${iface_choice:-1}
    local interface=${interfaces[$((iface_choice-1))]}

    # Get duration
    read -p "Enter capture duration in seconds [300]: " duration
    duration=${duration:-300}

    # Get filter
    read -p "Enter capture filter [host 10.10.10.1]: " filter
    filter=${filter:-"host 10.10.10.1"}

    # Start capture
    $SCRIPTS_DIR/capture-traffic.sh "$interface" "$duration" "$filter"

    echo
    read -p "Press Enter to continue..."
}

# Function to measure throughput
measure_throughput() {
    display_banner
    echo -e "${GREEN}Throughput Measurement${NC}"
    echo

    # Get interface
    echo "Available interfaces:"
    interfaces=($(ip -o link show | awk -F': ' '{print $2}' | grep -v lo))
    for i in "${!interfaces[@]}"; do
        echo "  $((i+1))) ${interfaces[$i]}"
    done

    read -p "Select interface [1]: " iface_choice
    iface_choice=${iface_choice:-1}
    local interface=${interfaces[$((iface_choice-1))]}

    # Get duration
    read -p "Enter measurement duration in seconds [60]: " duration
    duration=${duration:-60}

    # Get interval
    read -p "Enter sampling interval in seconds [1]: " interval
    interval=${interval:-1}

    # Start measurement
    $SCRIPTS_DIR/measure-throughput.sh "$interface" "$duration" "$interval"

    echo
    read -p "Press Enter to continue..."
}

# Function to show traffic statistics
show_traffic_stats() {
    display_banner
    echo -e "${GREEN}Traffic Statistics${NC}"
    echo

    # Get interface
    echo "Available interfaces:"
    interfaces=($(ip -o link show | awk -F': ' '{print $2}' | grep -v lo))
    for i in "${!interfaces[@]}"; do
        echo "  $((i+1))) ${interfaces[$i]}"
    done

    read -p "Select interface [1]: " iface_choice
    iface_choice=${iface_choice:-1}
    local interface=${interfaces[$((iface_choice-1))]}

    # Duration
    read -p "How many seconds to sample [10]: " duration
    duration=${duration:-10}

    echo -e "\n${YELLOW}Collecting statistics for $duration seconds...${NC}"

    # Start monitoring
    sudo timeout "$duration" nftables -i "$interface" > /tmp/traffic_stats.txt &

    # Show simple stats with sar
    sudo sar -n DEV 1 $duration | grep "$interface"

    echo
    echo -e "${YELLOW}Top destinations:${NC}"
    sort /tmp/traffic_stats.txt | uniq -c | sort -nr | head -10

    echo
    read -p "Press Enter to continue..."
}

# Function to check network status
check_network() {
    display_banner
    echo -e "${GREEN}Network Status${NC}"
    echo

    echo -e "${YELLOW}Network Interfaces:${NC}"
    ip -c addr show

    echo
    echo -e "${YELLOW}Routing Table:${NC}"
    ip -c route

    echo
    echo -e "${YELLOW}Connectivity Tests:${NC}"
    echo -n "DUT (10.10.20.1): "
    ping -c 1 -W 2 10.10.20.1 > /dev/null 2>&1 && \
        echo -e "${GREEN}Reachable${NC}" || \
        echo -e "${RED}Unreachable${NC}"

    echo -n "TRV (10.10.10.1): "
    ping -c 1 -W 2 10.10.10.1 > /dev/null 2>&1 && \
        echo -e "${GREEN}Reachable${NC}" || \
        echo -e "${RED}Unreachable${NC}"

    echo -n "CWV (10.10.50.1): "
    ping -c 1 -W 2 10.10.50.1 > /dev/null 2>&1 && \
        echo -e "${GREEN}Reachable${NC}" || \
        echo -e "${RED}Unreachable${NC}"

    echo
    echo -e "${YELLOW}Current Traffic Filtering Status:${NC}"
    sudo nft list ruleset

    echo
    echo -e "${YELLOW}Interface Statistics:${NC}"
    for iface in $(ip -o link show | awk -F': ' '{print $2}' | grep -v lo); do
        echo "${iface}:"
        cat /sys/class/net/${iface}/statistics/rx_bytes | awk '{printf "  RX bytes: %s (%.2f MB)\n", $1, $1/1024/1024}'
        cat /sys/class/net/${iface}/statistics/tx_bytes | awk '{printf "  TX bytes: %s (%.2f MB)\n", $1, $1/1024/1024}'
    done

    echo
    read -p "Press Enter to continue..."
}

# Function to view logs
view_logs() {
    display_banner
    echo -e "${GREEN}Log Viewer${NC}"
    echo

    # Check if there are any logs
    local log_count=$(find "$LOGS_DIR" -type f | wc -l)

    if [ "$log_count" -eq 0 ]; then
        echo -e "${YELLOW}No logs found.${NC}"
        read -p "Press Enter to continue..."
        return
    fi

    # List logs
    echo -e "${YELLOW}Available logs:${NC}"
    local logs=($(find "$LOGS_DIR" -type f -name "*.log" | sort -r))

    for i in "${!logs[@]}"; do
        local log_file="${logs[$i]}"
        local log_name=$(basename "$log_file")
        local log_size=$(du -h "$log_file" | cut -f1)
        local log_date=$(stat -c "%y" "$log_file" | cut -d. -f1)

        echo "  $((i+1))) $log_name ($log_size, $log_date)"
    done

    echo
    read -p "Select log file to view [1]: " log_choice
    log_choice=${log_choice:-1}

    local selected_log="${logs[$((log_choice-1))]}"

    if [ -f "$selected_log" ]; then
        # View log
        less "$selected_log"
    else
        echo -e "${RED}Invalid selection.${NC}"
    fi

    echo
    read -p "Press Enter to continue..."
}

# Main function
main() {
    while true; do
        display_banner
        show_menu

        read -p "Enter choice [0]: " choice
        choice=${choice:-0}

        case $choice in
            0)
                echo "Exiting..."
                exit 0
                ;;
            1)
                generate_traffic "home"
                ;;
            2)
                generate_traffic "home_office"
                ;;
            3)
                generate_traffic "small_business"
                ;;
            4)
                run_saturation_test
                ;;
            5)
                display_banner
                echo -e "${GREEN}Traffic Monitoring${NC}"
                echo
                $SCRIPTS_DIR/traffic-control.sh monitor
                echo
                read -p "Press Enter to continue..."
                ;;
            6)
                display_banner
                echo -e "${GREEN}Traffic Blocking${NC}"
                echo
                $SCRIPTS_DIR/traffic-control.sh block
                echo
                read -p "Press Enter to continue..."
                ;;
            7)
                display_banner
                echo -e "${GREEN}Disable Traffic Filtering${NC}"
                echo
                $SCRIPTS_DIR/traffic-control.sh off
                echo
                read -p "Press Enter to continue..."
                ;;
            8)
                capture_traffic
                ;;
            9)
                measure_throughput
                ;;
            10)
                show_traffic_stats
                ;;
            11)
                check_network
                ;;
            12)
                view_logs
                ;;
            *)
                echo -e "${RED}Invalid choice.${NC}"
                sleep 1
                ;;
        esac
    done
}

# Start the menu
main

exit 0
EOF

    chmod +x "$SCRIPTS_DIR/splv2-sv-menu.sh"
    check_success "Main menu script created" "Failed to create main menu script"

    return 0
}

# Function to create the launcher
create_launcher() {
    log "INFO" "Creating launcher..."

    # Create launcher script in user's home directory
    cat > "$HOME/splv2-sv-launcher.sh" << EOF
#!/bin/bash
# SPLv2 Client Vault Launcher

SPLV2_DIR="$BASE_DIR"
SCRIPTS_DIR="$SCRIPTS_DIR"

if [ ! -d "\$SCRIPTS_DIR" ]; then
    echo "SPLv2 Client Vault not installed. Please run the setup script first."
    exit 1
fi

exec "\$SCRIPTS_DIR/splv2-sv-menu.sh"
EOF

    chmod +x "$HOME/splv2-sv-launcher.sh"

    # Create desktop entry
    mkdir -p "$HOME/.local/share/applications"
    cat > "$HOME/.local/share/applications/splv2-sv.desktop" << EOF
[Desktop Entry]
Type=Application
Name=SPLv2 Client Vault
Comment=SPLv2 Client Vault Control Panel
Exec=$HOME/splv2-sv-launcher.sh
Terminal=true
Categories=Network;System;
EOF

    check_success "Launcher created" "Failed to create launcher"

    return 0
}

# Function to install SPLv2 SV
install_sv() {
    display_banner

    log "INFO" "Starting SPLv2 Client Vault installation..."

    # Create base directory structure
    mkdir -p "$BASE_DIR"
    mkdir -p "$SCRIPTS_DIR"
    mkdir -p "$LOGS_DIR"
    mkdir -p "$CAPTURES_DIR"
    mkdir -p "$CONFIG_DIR"

    # Install dependencies
    install_dependencies

    # Set up network
    setup_network

    # Create scripts
    create_traffic_control
    create_traffic_generator
    create_capture_script
    create_throughput_script
    create_saturation_script
    create_main_menu

    # Create launcher
    create_launcher

    log "INFO" "SPLv2 Client Vault installation completed successfully!"
    log "INFO" "You can now run $HOME/splv2-sv-launcher.sh to start the control panel"

    # Ask to start control panel
    read -p "Start control panel now? [Y/n]: " start_now
    if [[ ! $start_now =~ ^[Nn]$ ]]; then
        exec "$HOME/splv2-sv-launcher.sh"
    fi

    return 0
}

# Main function
main() {
    display_banner

    echo -e "Welcome to the SPLv2 Client Vault (SV) Setup Script!"
    echo -e "This script will set up the SPLv2 Client Vault with traffic generation"
    echo -e "capabilities that match the TRV Web Server Farm patterns."
    echo
    echo -e "It will:"
    echo -e "  - Install required dependencies"
    echo -e "  - Configure network settings"
    echo -e "  - Set up traffic monitoring"
    echo -e "  - Create traffic generation profiles"
    echo -e "  - Provide an interactive control panel"
    echo

    read -p "Continue with installation? [Y/n]: " continue_setup

    if [[ $continue_setup =~ ^[Nn]$ ]]; then
        log "INFO" "Setup canceled by user"
        exit 0
    fi

    install_sv

    return 0
}

# Start the script
main "$@"


# Function to create bandwidth saturation script (continued)
create_saturation_script() {
    log "INFO" "Creating bandwidth saturation script..."

    mkdir -p "$SCRIPTS_DIR"
    cat > "$SCRIPTS_DIR/saturate-bandwidth.sh" << 'EOF'
#!/bin/bash
# Bandwidth Saturation Test Script

# Default values
TARGET="${1:-10.10.10.1}"
DURATION="${2:-60}"
PORT="${3:-5201}"

# Ensure logs directory exists
LOGS_DIR="$HOME/splv2-sv/logs"
mkdir -p "$LOGS_DIR"

# Log file
LOG_FILE="$LOGS_DIR/saturation_$(date +%Y%m%d_%H%M%S).log"

echo "============================================================"
echo "  SPLv2 Client Bandwidth Saturation Test"
echo "  Target: $TARGET"
echo "  Duration: $DURATION seconds"
echo "  Port: $PORT"
echo "  Log: $LOG_FILE"
echo "============================================================"

# Log start
echo "Starting bandwidth saturation test at $(date)" > "$LOG_FILE"

# Verify iperf3 is installed
if ! command -v iperf3 &> /dev/null; then
    echo "Error: iperf3 is not installed. Please install it first."
    echo "Error: iperf3 not found" >> "$LOG_FILE"
    exit 1
fi

# Check connectivity to target
echo "Checking connectivity to $TARGET..."
if ! ping -c 1 -W 2 $TARGET > /dev/null 2>&1; then
    echo "Error: Cannot reach target $TARGET"
    echo "Error: Target unreachable" >> "$LOG_FILE"
    exit 1
fi

# Test if iperf3 server is running
echo "Checking if iperf3 server is running on $TARGET:$PORT..."
if ! nc -z -w 2 $TARGET $PORT > /dev/null 2>&1; then
    echo "Warning: iperf3 server may not be running on $TARGET:$PORT"
    echo "Warning: iperf3 server not detected" >> "$LOG_FILE"
    echo "Continuing anyway, but test may fail."
fi

# Run phases of the saturation test
echo "Running TCP download test (Client to Server)..."
echo "Phase 1: TCP Download Test" >> "$LOG_FILE"
iperf3 -c $TARGET -p $PORT -t $DURATION -i 1 | tee -a "$LOG_FILE"

echo "Running TCP upload test (Server to Client)..."
echo "Phase 2: TCP Upload Test" >> "$LOG_FILE"
iperf3 -c $TARGET -p $PORT -t $DURATION -i 1 -R | tee -a "$LOG_FILE"

echo "Running bidirectional test..."
echo "Phase 3: Bidirectional Test" >> "$LOG_FILE"
iperf3 -c $TARGET -p $PORT -t $DURATION -i 1 --bidir | tee -a "$LOG_FILE"

echo "Running multiple-stream test (8 streams)..."
echo "Phase 4: Multiple Stream Test" >> "$LOG_FILE"
iperf3 -c $TARGET -p $PORT -t $DURATION -i 1 -P 8 | tee -a "$LOG_FILE"

echo "Running UDP test (100 Mbps)..."
echo "Phase 5: UDP Test" >> "$LOG_FILE"
iperf3 -c $TARGET -p $PORT -t $DURATION -i 1 -u -b 100M | tee -a "$LOG_FILE"

echo "Running UDP test (maximum bandwidth)..."
echo "Phase 6: UDP Maximum Bandwidth Test" >> "$LOG_FILE"
iperf3 -c $TARGET -p $PORT -t $DURATION -i 1 -u -b 0 | tee -a "$LOG_FILE"

echo "Bandwidth saturation test completed at $(date)"
echo "Test completed at $(date)" >> "$LOG_FILE"
echo "Results saved to: $LOG_FILE"

exit 0
EOF

    chmod +x "$SCRIPTS_DIR/saturate-bandwidth.sh"
    check_success "Bandwidth saturation script created" "Failed to create bandwidth saturation script"

    return 0
}

# Function to create main menu script
create_main_menu() {
    log "INFO" "Creating main menu script..."

    mkdir -p "$SCRIPTS_DIR"
    cat > "$SCRIPTS_DIR/splv2-sv-menu.sh" << 'EOF'
#!/bin/bash
# SPLv2 Client Vault (SV) Main Menu

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Directories
SCRIPTS_DIR="$HOME/splv2-sv/scripts"
LOGS_DIR="$HOME/splv2-sv/logs"
CAPTURES_DIR="$HOME/splv2-sv/captures"

# Ensure directories exist
mkdir -p "$SCRIPTS_DIR" "$LOGS_DIR" "$CAPTURES_DIR"

# Default values
TRV_IP="10.10.10.1"

# Function to display banner
display_banner() {
    clear
    echo -e "${BLUE}+------------------------------------------------------------+${NC}"
    echo -e "${BLUE}|                                                            |${NC}"
    echo -e "${BLUE}|${GREEN}           SPLv2 Client Vault (SV) Control Panel            ${BLUE}|${NC}"
    echo -e "${BLUE}|                                                            |${NC}"
    echo -e "${BLUE}+------------------------------------------------------------+${NC}"
    echo
}

# Function to show menu
show_menu() {
    echo -e "${YELLOW}TRAFFIC GENERATION${NC}"
    echo "  1) Generate Home User Traffic"
    echo "  2) Generate Home Office Traffic"
    echo "  3) Generate Small Business Traffic"
    echo "  4) Run Bandwidth Saturation Test"
    echo
    echo -e "${YELLOW}TRAFFIC MONITORING${NC}"
    echo "  5) Enable Monitor Mode (log all traffic)"
    echo "  6) Enable Block Mode (block all except SSH)"
    echo "  7) Disable Traffic Filtering"
    echo
    echo -e "${YELLOW}CAPTURE & ANALYSIS${NC}"
    echo "  8) Capture Traffic"
    echo "  9) Measure Throughput"
    echo " 10) Show Traffic Statistics"
    echo
    echo -e "${YELLOW}SYSTEM${NC}"
    echo " 11) Check Network Status"
    echo " 12) View Logs"
    echo
    echo "  0) Exit"
    echo
}

# Function to set traffic intensity and duration
set_traffic_params() {
    # Default values
    local duration=300
    local intensity="medium"

    # Ask for duration
    read -p "Enter traffic duration in seconds [300]: " input_duration
    if [[ -n "$input_duration" ]] && [[ "$input_duration" =~ ^[0-9]+$ ]]; then
        duration=$input_duration
    fi

    # Ask for intensity
    echo "Select traffic intensity:"
    echo "  1) Low"
    echo "  2) Medium (default)"
    echo "  3) High"
    echo "  4) Ultra (saturation mode)"
    read -p "Enter choice [2]: " intensity_choice

    case $intensity_choice in
        1) intensity="low" ;;
        3) intensity="high" ;;
        4) intensity="ultra" ;;
        *) intensity="medium" ;;
    esac

    echo "Duration: $duration seconds, Intensity: $intensity"
    echo

    # Return values
    echo "$duration $intensity"
}

# Function to generate traffic
generate_traffic() {
    local profile=$1

    display_banner
    echo -e "${GREEN}Traffic Generation: $profile Profile${NC}"
    echo

    # Get duration and intensity
    read -r duration intensity <<< $(set_traffic_params)

    # Start traffic generation
    echo -e "${YELLOW}Starting traffic generation...${NC}"
    $SCRIPTS_DIR/generate-traffic.sh $TRV_IP $duration $profile $intensity

    echo
    read -p "Press Enter to continue..."
}

# Function to run saturation test
run_saturation_test() {
    display_banner
    echo -e "${GREEN}Bandwidth Saturation Test${NC}"
    echo

    # Get duration
    read -p "Enter test duration in seconds [60]: " duration
    duration=${duration:-60}

    # Get target port
    read -p "Enter iperf3 server port [5201]: " port
    port=${port:-5201}

    # Start throughput measurement in background
    echo -e "${YELLOW}Starting throughput measurement...${NC}"
    $SCRIPTS_DIR/measure-throughput.sh enp1s0 $duration 1 &
    THROUGHPUT_PID=$!

    # Start saturation test
    echo -e "${YELLOW}Starting bandwidth saturation test...${NC}"
    $SCRIPTS_DIR/saturate-bandwidth.sh $TRV_IP $duration $port

    # Wait for throughput measurement to complete
    wait $THROUGHPUT_PID

    echo
    echo -e "${GREEN}Saturation test completed${NC}"
    echo
    read -p "Press Enter to continue..."
}

# Function to capture traffic
capture_traffic() {
    display_banner
    echo -e "${GREEN}Traffic Capture${NC}"
    echo

    # Get interface
    echo "Available interfaces:"
    interfaces=($(ip -o link show | awk -F': ' '{print $2}' | grep -v lo))
    for i in "${!interfaces[@]}"; do
        echo "  $((i+1))) ${interfaces[$i]}"
    done

    read -p "Select interface [1]: " iface_choice
    iface_choice=${iface_choice:-1}
    local interface=${interfaces[$((iface_choice-1))]}

    # Get duration
    read -p "Enter capture duration in seconds [300]: " duration
    duration=${duration:-300}

    # Get filter
    read -p "Enter capture filter [host 10.10.10.1]: " filter
    filter=${filter:-"host 10.10.10.1"}

    # Start capture
    $SCRIPTS_DIR/capture-traffic.sh "$interface" "$duration" "$filter"

    echo
    read -p "Press Enter to continue..."
}

# Function to measure throughput
measure_throughput() {
    display_banner
    echo -e "${GREEN}Throughput Measurement${NC}"
    echo

    # Get interface
    echo "Available interfaces:"
    interfaces=($(ip -o link show | awk -F': ' '{print $2}' | grep -v lo))
    for i in "${!interfaces[@]}"; do
        echo "  $((i+1))) ${interfaces[$i]}"
    done

    read -p "Select interface [1]: " iface_choice
    iface_choice=${iface_choice:-1}
    local interface=${interfaces[$((iface_choice-1))]}

    # Get duration
    read -p "Enter measurement duration in seconds [60]: " duration
    duration=${duration:-60}

    # Get interval
    read -p "Enter sampling interval in seconds [1]: " interval
    interval=${interval:-1}

    # Start measurement
    $SCRIPTS_DIR/measure-throughput.sh "$interface" "$duration" "$interval"

    echo
    read -p "Press Enter to continue..."
}

# Function to show traffic statistics
show_traffic_stats() {
    display_banner
    echo -e "${GREEN}Traffic Statistics${NC}"
    echo

    # Get interface
    echo "Available interfaces:"
    interfaces=($(ip -o link show | awk -F': ' '{print $2}' | grep -v lo))
    for i in "${!interfaces[@]}"; do
        echo "  $((i+1))) ${interfaces[$i]}"
    done

    read -p "Select interface [1]: " iface_choice
    iface_choice=${iface_choice:-1}
    local interface=${interfaces[$((iface_choice-1))]}

    # Duration
    read -p "How many seconds to sample [10]: " duration
    duration=${duration:-10}

    echo -e "\n${YELLOW}Collecting statistics for $duration seconds...${NC}"

    # Start monitoring
    sudo timeout "$duration" nftables -i "$interface" > /tmp/traffic_stats.txt &

    # Show simple stats with sar
    sudo sar -n DEV 1 $duration | grep "$interface"

    echo
    echo -e "${YELLOW}Top destinations:${NC}"
    sort /tmp/traffic_stats.txt | uniq -c | sort -nr | head -10

    echo
    read -p "Press Enter to continue..."
}

# Function to check network status
check_network() {
    display_banner
    echo -e "${GREEN}Network Status${NC}"
    echo

    echo -e "${YELLOW}Network Interfaces:${NC}"
    ip -c addr show

    echo
    echo -e "${YELLOW}Routing Table:${NC}"
    ip -c route

    echo
    echo -e "${YELLOW}Connectivity Tests:${NC}"
    echo -n "DUT (10.10.20.1): "
    ping -c 1 -W 2 10.10.20.1 > /dev/null 2>&1 && \
        echo -e "${GREEN}Reachable${NC}" || \
        echo -e "${RED}Unreachable${NC}"

    echo -n "TRV (10.10.10.1): "
    ping -c 1 -W 2 10.10.10.1 > /dev/null 2>&1 && \
        echo -e "${GREEN}Reachable${NC}" || \
        echo -e "${RED}Unreachable${NC}"

    echo -n "CWV (10.10.50.1): "
    ping -c 1 -W 2 10.10.50.1 > /dev/null 2>&1 && \
        echo -e "${GREEN}Reachable${NC}" || \
        echo -e "${RED}Unreachable${NC}"

    echo
    echo -e "${YELLOW}Current Traffic Filtering Status:${NC}"
    sudo nft list ruleset

    echo
    echo -e "${YELLOW}Interface Statistics:${NC}"
    for iface in $(ip -o link show | awk -F': ' '{print $2}' | grep -v lo); do
        echo "${iface}:"
        cat /sys/class/net/${iface}/statistics/rx_bytes | awk '{printf "  RX bytes: %s (%.2f MB)\n", $1, $1/1024/1024}'
        cat /sys/class/net/${iface}/statistics/tx_bytes | awk '{printf "  TX bytes: %s (%.2f MB)\n", $1, $1/1024/1024}'
    done

    echo
    read -p "Press Enter to continue..."
}

# Function to view logs
view_logs() {
    display_banner
    echo -e "${GREEN}Log Viewer${NC}"
    echo

    # Check if there are any logs
    local log_count=$(find "$LOGS_DIR" -type f | wc -l)

    if [ "$log_count" -eq 0 ]; then
        echo -e "${YELLOW}No logs found.${NC}"
        read -p "Press Enter to continue..."
        return
    fi

    # List logs
    echo -e "${YELLOW}Available logs:${NC}"
    local logs=($(find "$LOGS_DIR" -type f -name "*.log" | sort -r))

    for i in "${!logs[@]}"; do
        local log_file="${logs[$i]}"
        local log_name=$(basename "$log_file")
        local log_size=$(du -h "$log_file" | cut -f1)
        local log_date=$(stat -c "%y" "$log_file" | cut -d. -f1)

        echo "  $((i+1))) $log_name ($log_size, $log_date)"
    done

    echo
    read -p "Select log file to view [1]: " log_choice
    log_choice=${log_choice:-1}

    local selected_log="${logs[$((log_choice-1))]}"

    if [ -f "$selected_log" ]; then
        # View log
        less "$selected_log"
    else
        echo -e "${RED}Invalid selection.${NC}"
    fi

    echo
    read -p "Press Enter to continue..."
}

# Main function
main() {
    while true; do
        display_banner
        show_menu

        read -p "Enter choice [0]: " choice
        choice=${choice:-0}

        case $choice in
            0)
                echo "Exiting..."
                exit 0
                ;;
            1)
                generate_traffic "home"
                ;;
            2)
                generate_traffic "home_office"
                ;;
            3)
                generate_traffic "small_business"
                ;;
            4)
                run_saturation_test
                ;;
            5)
                display_banner
                echo -e "${GREEN}Traffic Monitoring${NC}"
                echo
                $SCRIPTS_DIR/traffic-control.sh monitor
                echo
                read -p "Press Enter to continue..."
                ;;
            6)
                display_banner
                echo -e "${GREEN}Traffic Blocking${NC}"
                echo
                $SCRIPTS_DIR/traffic-control.sh block
                echo
                read -p "Press Enter to continue..."
                ;;
            7)
                display_banner
                echo -e "${GREEN}Disable Traffic Filtering${NC}"
                echo
                $SCRIPTS_DIR/traffic-control.sh off
                echo
                read -p "Press Enter to continue..."
                ;;
            8)
                capture_traffic
                ;;
            9)
                measure_throughput
                ;;
            10)
                show_traffic_stats
                ;;
            11)
                check_network
                ;;
            12)
                view_logs
                ;;
            *)
                echo -e "${RED}Invalid choice.${NC}"
                sleep 1
                ;;
        esac
    done
}

# Start the menu
main

exit 0
EOF

    chmod +x "$SCRIPTS_DIR/splv2-sv-menu.sh"
    check_success "Main menu script created" "Failed to create main menu script"

    return 0
}

# Function to create the launcher
create_launcher() {
    log "INFO" "Creating launcher..."

    # Create launcher script in user's home directory
    cat > "$HOME/splv2-sv-launcher.sh" << EOF
#!/bin/bash
# SPLv2 Client Vault Launcher

SPLV2_DIR="$BASE_DIR"
SCRIPTS_DIR="$SCRIPTS_DIR"

if [ ! -d "\$SCRIPTS_DIR" ]; then
    echo "SPLv2 Client Vault not installed. Please run the setup script first."
    exit 1
fi

exec "\$SCRIPTS_DIR/splv2-sv-menu.sh"
EOF

    chmod +x "$HOME/splv2-sv-launcher.sh"

    # Create desktop entry
    mkdir -p "$HOME/.local/share/applications"
    cat > "$HOME/.local/share/applications/splv2-sv.desktop" << EOF
[Desktop Entry]
Type=Application
Name=SPLv2 Client Vault
Comment=SPLv2 Client Vault Control Panel
Exec=$HOME/splv2-sv-launcher.sh
Terminal=true
Categories=Network;System;
EOF

    check_success "Launcher created" "Failed to create launcher"

    return 0
}

# Function to install SPLv2 SV
install_sv() {
    display_banner

    log "INFO" "Starting SPLv2 Client Vault installation..."

    # Create base directory structure
    mkdir -p "$BASE_DIR"
    mkdir -p "$SCRIPTS_DIR"
    mkdir -p "$LOGS_DIR"
    mkdir -p "$CAPTURES_DIR"
    mkdir -p "$CONFIG_DIR"

    # Install dependencies
    install_dependencies

    # Set up network
    setup_network

    # Create scripts
    create_traffic_control
    create_traffic_generator
    create_capture_script
    create_throughput_script
    create_saturation_script
    create_main_menu

    # Create launcher
    create_launcher

    log "INFO" "SPLv2 Client Vault installation completed successfully!"
    log "INFO" "You can now run $HOME/splv2-sv-launcher.sh to start the control panel"

    # Ask to start control panel
    read -p "Start control panel now? [Y/n]: " start_now
    if [[ ! $start_now =~ ^[Nn]$ ]]; then
        exec "$HOME/splv2-sv-launcher.sh"
    fi

    return 0
}

# Main function
main() {
    display_banner

    echo -e "Welcome to the SPLv2 Client Vault (SV) Setup Script!"
    echo -e "This script will set up the SPLv2 Client Vault with traffic generation"
    echo -e "capabilities that match the TRV Web Server Farm patterns."
    echo
    echo -e "It will:"
    echo -e "  - Install required dependencies"
    echo -e "  - Configure network settings"
    echo -e "  - Set up traffic monitoring"
    echo -e "  - Create traffic generation profiles"
    echo -e "  - Provide an interactive control panel"
    echo

    read -p "Continue with installation? [Y/n]: " continue_setup

    if [[ $continue_setup =~ ^[Nn]$ ]]; then
        log "INFO" "Setup canceled by user"
        exit 0
    fi

    install_sv

    return 0
}

# Start the script
main "$@"