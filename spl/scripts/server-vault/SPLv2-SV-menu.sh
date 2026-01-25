#!/bin/bash
# SPLv2 Client Vault (SV) Main Menu - FIXED & OPTIMIZED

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
    echo -e "${BLUE}|${GREEN}           SPLv3 Client Vault (CV) Control Panel            ${BLUE}|${NC}"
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

# Function to set traffic intensity and duration - FULLY FIXED!
set_traffic_params() {
    # Default values
    local duration=300
    local intensity="medium"

    # Ask for duration (redirect prompt to stderr)
    read -p "Enter traffic duration in seconds [300]: " input_duration >&2
    if [[ -n "$input_duration" ]] && [[ "$input_duration" =~ ^[0-9]+$ ]]; then
        duration=$input_duration
    fi

    # Ask for intensity (ALL output to stderr)
    echo "Select traffic intensity:" >&2
    echo "  1) Low" >&2
    echo "  2) Medium (default)" >&2
    echo "  3) High" >&2
    echo "  4) Ultra (saturation mode)" >&2
    read -p "Enter choice [2]: " intensity_choice >&2

    case $intensity_choice in
        1) intensity="low" ;;
        3) intensity="high" ;;
        4) intensity="ultra" ;;
        *) intensity="medium" ;;
    esac

    # Display to user (to stderr)
    echo "Duration: $duration seconds, Intensity: $intensity" >&2
    echo >&2

    # Return ONLY the values to stdout (this is what gets captured)
    echo "$duration $intensity"
}

# Function to generate traffic - WITH DEBUG OUTPUT
generate_traffic() {
    local profile=$1

    display_banner
    echo -e "${GREEN}Traffic Generation: $profile Profile${NC}"
    echo

    # Get duration and intensity
    echo -e "${YELLOW}DEBUG: Calling set_traffic_params...${NC}" >&2
    read -r duration intensity <<< $(set_traffic_params)

    echo -e "${YELLOW}DEBUG: Captured values:${NC}" >&2
    echo "  duration = [$duration]" >&2
    echo "  intensity = [$intensity]" >&2
    echo "  profile = [$profile]" >&2
    echo >&2

    # Verify parameters were received
    if [[ -z "$duration" ]] || [[ -z "$intensity" ]]; then
        echo -e "${RED}Error: Parameters are empty!${NC}"
        echo -e "${RED}This means set_traffic_params did not return values correctly${NC}"
        read -p "Press Enter to continue..."
        return 1
    fi

    # Start traffic generation
    echo -e "${YELLOW}Starting traffic generation...${NC}"
    echo -e "${BLUE}Target: $TRV_IP | Duration: $duration seconds | Intensity: $intensity${NC}"
    echo

    # Show the exact command
    echo -e "${YELLOW}DEBUG: Executing command:${NC}" >&2
    echo "  $SCRIPTS_DIR/generate-traffic.sh $TRV_IP $duration $profile $intensity" >&2
    echo >&2

    # Run the traffic generator
    $SCRIPTS_DIR/generate-traffic.sh $TRV_IP $duration $profile $intensity

    # Check if it completed successfully
    local exit_code=$?
    if [ $exit_code -eq 0 ]; then
        echo
        echo -e "${GREEN}Traffic generation completed successfully!${NC}"
    else
        echo
        echo -e "${RED}Traffic generation encountered an error (exit code: $exit_code)${NC}"
    fi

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
    $SCRIPTS_DIR/measure-throughput.sh eno1 $duration 1 &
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

    # Show stats
    echo -e "${YELLOW}Real-time traffic on $interface:${NC}"

    # Get initial values
    initial_rx=$(cat /sys/class/net/$interface/statistics/rx_bytes)
    initial_tx=$(cat /sys/class/net/$interface/statistics/tx_bytes)

    sleep $duration

    # Get final values
    final_rx=$(cat /sys/class/net/$interface/statistics/rx_bytes)
    final_tx=$(cat /sys/class/net/$interface/statistics/tx_bytes)

    # Calculate rates
    rx_bytes=$((final_rx - initial_rx))
    tx_bytes=$((final_tx - initial_tx))
    rx_mbps=$(echo "scale=2; $rx_bytes * 8 / $duration / 1000000" | bc)
    tx_mbps=$(echo "scale=2; $tx_bytes * 8 / $duration / 1000000" | bc)

    echo -e "${GREEN}Results:${NC}"
    echo "  RX: $rx_mbps Mbps ($(echo "scale=2; $rx_bytes / 1048576" | bc) MB)"
    echo "  TX: $tx_mbps Mbps ($(echo "scale=2; $tx_bytes / 1048576" | bc) MB)"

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
    echo -n "VUT/DUT (10.10.20.1): "
    ping -c 1 -W 2 10.10.20.1 > /dev/null 2>&1 && \
        echo -e "${GREEN}Reachable${NC}" || \
        echo -e "${RED}Unreachable${NC}"

    echo -n "SV via VUT (10.10.10.1): "
    ping -c 1 -W 2 10.10.10.1 > /dev/null 2>&1 && \
        echo -e "${GREEN}Reachable${NC}" || \
        echo -e "${RED}Unreachable${NC}"

    echo -n "MV (10.10.50.1): "
    ping -c 1 -W 2 10.10.50.1 > /dev/null 2>&1 && \
        echo -e "${GREEN}Reachable${NC}" || \
        echo -e "${RED}Unreachable${NC}"

    echo
    echo -e "${YELLOW}Interface Statistics:${NC}"
    for iface in $(ip -o link show | awk -F': ' '{print $2}' | grep -v lo); do
        if [ -f /sys/class/net/${iface}/statistics/rx_bytes ]; then
            echo "${iface}:"
            cat /sys/class/net/${iface}/statistics/rx_bytes | awk '{printf "  RX bytes: %s (%.2f MB)\n", $1, $1/1024/1024}'
            cat /sys/class/net/${iface}/statistics/tx_bytes | awk '{printf "  TX bytes: %s (%.2f MB)\n", $1, $1/1024/1024}'
        fi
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
    local log_count=$(find "$LOGS_DIR" -type f 2>/dev/null | wc -l)

    if [ "$log_count" -eq 0 ]; then
        echo -e "${YELLOW}No logs found in $LOGS_DIR${NC}"
        read -p "Press Enter to continue..."
        return
    fi

    # List logs
    echo -e "${YELLOW}Available logs:${NC}"
    local logs=($(find "$LOGS_DIR" -type f \( -name "*.log" -o -name "*.csv" \) 2>/dev/null | sort -r))

    for i in "${!logs[@]}"; do
        local log_file="${logs[$i]}"
        local log_name=$(basename "$log_file")
        local log_size=$(du -h "$log_file" 2>/dev/null | cut -f1)
        local log_date=$(stat -c "%y" "$log_file" 2>/dev/null | cut -d. -f1)

        echo "  $((i+1))) $log_name ($log_size, $log_date)"
    done

    echo
    read -p "Select log file to view [1]: " log_choice
    log_choice=${log_choice:-1}

    local selected_log="${logs[$((log_choice-1))]}"

    if [ -f "$selected_log" ]; then
        echo
        echo -e "${GREEN}Viewing: $(basename "$selected_log")${NC}"
        echo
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
                echo "Exiting SPLv3 Control Panel..."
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
                if [ -f "$SCRIPTS_DIR/traffic-control.sh" ]; then
                    $SCRIPTS_DIR/traffic-control.sh monitor
                else
                    echo -e "${YELLOW}traffic-control.sh not found${NC}"
                fi
                echo
                read -p "Press Enter to continue..."
                ;;
            6)
                display_banner
                echo -e "${GREEN}Traffic Blocking${NC}"
                echo
                if [ -f "$SCRIPTS_DIR/traffic-control.sh" ]; then
                    $SCRIPTS_DIR/traffic-control.sh block
                else
                    echo -e "${YELLOW}traffic-control.sh not found${NC}"
                fi
                echo
                read -p "Press Enter to continue..."
                ;;
            7)
                display_banner
                echo -e "${GREEN}Disable Traffic Filtering${NC}"
                echo
                if [ -f "$SCRIPTS_DIR/traffic-control.sh" ]; then
                    $SCRIPTS_DIR/traffic-control.sh off
                else
                    echo -e "${YELLOW}traffic-control.sh not found${NC}"
                fi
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