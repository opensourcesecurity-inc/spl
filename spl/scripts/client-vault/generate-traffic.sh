#!/bin/bash
# SPLv3 Traffic Generator
# High-performance traffic generation with multiple protocols
# For use with Security Performance Lab (SPL) environments
# Generates realistic network traffic between SV and TRV

# Default values
TARGET="${1:-10.10.10.1}"
DURATION="${2:-300}"
PROFILE="${3:-home}"
INTENSITY="${4:-medium}"

# Determine network interface
INTERFACE=$(ip route get $TARGET | grep -oP 'dev \K\S+')

# Ensure log directory exists
LOGS_DIR="$HOME/splv2-sv/logs"
mkdir -p "$LOGS_DIR"

# Log file
LOG_FILE="$LOGS_DIR/traffic_${PROFILE}_$(date +%Y%m%d_%H%M%S).log"

# Print banner
echo "============================================================"
echo "  SPLv3 Traffic Generator"
echo "  Target: $TARGET"
echo "  Duration: $DURATION seconds"
echo "  Profile: $PROFILE"
echo "  Intensity: $INTENSITY"
echo "  Interface: $INTERFACE"
echo "  Log: $LOG_FILE"
echo "============================================================"

# Create log file header
echo "timestamp,rx_bytes,tx_bytes,rx_rate_mbps,tx_rate_mbps,total_rate_mbps" > "$LOG_FILE"

# Set traffic distribution based on profile
case $PROFILE in
  home)
    # Primary: HTTP/streaming, Secondary: UDP gaming
    HTTP_WEIGHT=75
    UDP_WEIGHT=20
    FTP_WEIGHT=5
    echo "Home User Traffic Profile: 75% HTTP, 20% UDP, 5% FTP"
    ;;

  home_office)
    # Balance of web traffic and file transfers
    HTTP_WEIGHT=60
    UDP_WEIGHT=20
    FTP_WEIGHT=20
    echo "Home Office Profile: 60% HTTP, 20% UDP, 20% FTP"
    ;;

  small_business)
    # Heavier on FTP file transfers
    HTTP_WEIGHT=40
    UDP_WEIGHT=20
    FTP_WEIGHT=40
    echo "Small Business Profile: 40% HTTP, 20% UDP, 40% FTP"
    ;;

  saturation)
    # Maximum throughput test
    HTTP_WEIGHT=50
    UDP_WEIGHT=25
    FTP_WEIGHT=25
    echo "Bandwidth Saturation Profile: 50% HTTP, 25% UDP, 25% FTP"
    ;;

  *)
    # Default to home profile
    HTTP_WEIGHT=75
    UDP_WEIGHT=20
    FTP_WEIGHT=5
    echo "Using default Home User Profile"
    ;;
esac

# Set intensity parameters
case $INTENSITY in
  low)
    # Moderate traffic generation (~50 MB/s)
    MAX_CONCURRENT=2
    HTTP_RATE_MIN=5
    HTTP_RATE_MAX=15
    UDP_PACKET_RATE=20
    FTP_FREQUENCY=30     # 1 in 30 chance per cycle
    UDP_STREAM_FREQUENCY=20
    echo "Low Intensity: ~50 MB/s target"
    ;;

  medium)
    # Moderate-high traffic (~150 MB/s)
    MAX_CONCURRENT=4
    HTTP_RATE_MIN=10
    HTTP_RATE_MAX=30
    UDP_PACKET_RATE=50
    FTP_FREQUENCY=15     # 1 in 15 chance per cycle
    UDP_STREAM_FREQUENCY=10
    echo "Medium Intensity: ~150 MB/s target"
    ;;

  high)
    # High traffic level (~280+ MB/s)
    MAX_CONCURRENT=6
    HTTP_RATE_MIN=15
    HTTP_RATE_MAX=50
    UDP_PACKET_RATE=100
    FTP_FREQUENCY=10     # 1 in 10 chance per cycle
    UDP_STREAM_FREQUENCY=5
    echo "High Intensity: 280+ MB/s target"
    ;;

  ultra)
    # Maximum possible throughput
    MAX_CONCURRENT=10
    HTTP_RATE_MIN=30
    HTTP_RATE_MAX=100
    UDP_PACKET_RATE=200
    FTP_FREQUENCY=5      # 1 in 5 chance per cycle
    UDP_STREAM_FREQUENCY=3
    echo "Ultra Intensity: Maximum throughput"
    ;;

  *)
    # Default to medium
    MAX_CONCURRENT=4
    HTTP_RATE_MIN=10
    HTTP_RATE_MAX=30
    UDP_PACKET_RATE=50
    FTP_FREQUENCY=15
    UDP_STREAM_FREQUENCY=10
    echo "Using default Medium Intensity"
    ;;
esac

# Files we know exist on TRV
LARGE_FILES=(
  "/test_files/xlarge_1gb.bin"
  "/test_files/large_100mb.bin"
  "/test_files/medium_10mb.bin"
  "/test_files/small_1mb.bin"
)

# UDP ports for streaming
UDP_PORTS=(8096 27015 27016 1935)

# FTP credentials
FTP_USER="ftpuser"
FTP_PASS="password"

# Timing variables
START_TIME=$(date +%s)
END_TIME=$((START_TIME + DURATION))
LAST_STATS_TIME=$START_TIME

# Starting network stats
INITIAL_RX=$(cat /sys/class/net/$INTERFACE/statistics/rx_bytes)
INITIAL_TX=$(cat /sys/class/net/$INTERFACE/statistics/tx_bytes)
LAST_RX=$INITIAL_RX
LAST_TX=$INITIAL_TX

# Track processes
PIDS=()
trap 'kill ${PIDS[@]} 2>/dev/null' EXIT

# Function to generate UDP streaming traffic
generate_udp_stream() {
  PORT=$1
  DURATION=$2
  PACKET_RATE=$3  # packets per second
  
  # Create a background process for UDP streaming
  (
    END_TIME=$(($(date +%s) + DURATION))
    while [ $(date +%s) -lt $END_TIME ]; do
      # Create a random payload (1-4KB)
      SIZE=$((RANDOM % 4096 + 1024))
      
      # Send UDP packet
      dd if=/dev/urandom bs=$SIZE count=1 2>/dev/null | nc -u -w0 $TARGET $PORT > /dev/null 2>&1
      
      # Sleep according to packet rate
      sleep $(echo "scale=4; 1/$PACKET_RATE" | bc)
    done
  ) &
  
  PIDS+=($!)
  echo "Started UDP stream to port $PORT (PID: $!)"
}

# Function to perform FTP operations
perform_ftp() {
  echo "Starting FTP session"
  
  # Create temporary FTP commands file
  FTP_CMDS="/tmp/ftp_commands_$$.txt"
  
  # Choose random FTP operation
  OPERATION=$((RANDOM % 3))
  
  case $OPERATION in
    0)
      # List and navigate directories
      cat > $FTP_CMDS << EOF
user $FTP_USER $FTP_PASS
ls
cd movies
ls
cd ..
cd documents
ls
quit
EOF
      ;;
    1)
      # Download a large movie file
      cat > $FTP_CMDS << EOF
user $FTP_USER $FTP_PASS
cd movies
binary
get "Deadpool and Wolverine.mkv" /dev/null
quit
EOF
      ;;
    2)
      # Download a test file
      cat > $FTP_CMDS << EOF
user $FTP_USER $FTP_PASS
binary
get test_10mb.bin /dev/null
quit
EOF
      ;;
  esac
  
  # Execute FTP commands
  cat $FTP_CMDS | nc -w30 $TARGET 2121 > /dev/null &
  PIDS+=($!)
  echo "Started FTP session (PID: $!)"
  
  # Clean up
  rm -f $FTP_CMDS
}

# Function to capture and log traffic statistics
log_traffic_stats() {
  CURRENT_TIME=$(date +%s)
  ELAPSED=$((CURRENT_TIME - LAST_STATS_TIME))
  
  # Only update if at least 1 second has passed
  if [ $ELAPSED -ge 1 ]; then
    # Get current network counters
    CURRENT_RX=$(cat /sys/class/net/$INTERFACE/statistics/rx_bytes)
    CURRENT_TX=$(cat /sys/class/net/$INTERFACE/statistics/tx_bytes)
    
    # Calculate deltas
    RX_DELTA=$((CURRENT_RX - LAST_RX))
    TX_DELTA=$((CURRENT_TX - LAST_TX))
    
    # Calculate rates in MB/s
    RX_RATE=$(echo "scale=2; $RX_DELTA / $ELAPSED / 1048576" | bc)
    TX_RATE=$(echo "scale=2; $TX_DELTA / $ELAPSED / 1048576" | bc)
    TOTAL_RATE=$(echo "scale=2; $RX_RATE + $TX_RATE" | bc)
    
    # Log statistics
    echo "$CURRENT_TIME,$RX_DELTA,$TX_DELTA,$RX_RATE,$TX_RATE,$TOTAL_RATE" >> "$LOG_FILE"
    
    # Display current stats
    echo -ne "Traffic at $(date +%H:%M:%S): RX: ${RX_RATE} MB/s, TX: ${TX_RATE} MB/s, Total: ${TOTAL_RATE} MB/s\r"
    
    # Update timestamps and counters
    LAST_STATS_TIME=$CURRENT_TIME
    LAST_RX=$CURRENT_RX
    LAST_TX=$CURRENT_TX
    
    return 0
  fi
  
  return 1
}

# Main traffic generation loop
echo "Generating traffic until $(date -d @$END_TIME)..."

# Start a base UDP stream for consistent traffic
generate_udp_stream ${UDP_PORTS[0]} $DURATION $UDP_PACKET_RATE

# Track progress
PROGRESS_SHOWN=0

# Main loop
while [ $(date +%s) -lt $END_TIME ]; do
  # Show current progress
  CURRENT_TIME=$(date +%s)
  ELAPSED=$((CURRENT_TIME - START_TIME))
  PROGRESS=$((ELAPSED * 100 / DURATION))
  
  # Display progress every 5%
  if [ $((PROGRESS / 5)) -gt $((PROGRESS_SHOWN / 5)) ]; then
    PROGRESS_SHOWN=$PROGRESS
    echo -ne "Progress: ${PROGRESS}%\r"
  fi
  
  # Count active processes
  ACTIVE_COUNT=0
  for PID in "${PIDS[@]}"; do
    if kill -0 $PID 2>/dev/null; then
      ACTIVE_COUNT=$((ACTIVE_COUNT + 1))
    fi
  done
  
  # Clean up PIDs array - remove completed processes
  for i in "${!PIDS[@]}"; do
    if ! kill -0 ${PIDS[i]} 2>/dev/null; then
      unset "PIDS[$i]"
    fi
  done
  # Re-index array
  PIDS=("${PIDS[@]}")
  
  # Generate HTTP traffic
  if [ $ACTIVE_COUNT -lt $MAX_CONCURRENT ] && [ $((RANDOM % 100)) -lt $HTTP_WEIGHT ]; then
    # Choose a random file
    FILE=${LARGE_FILES[$RANDOM % ${#LARGE_FILES[@]}]}
    
    # Choose a random rate limit between min and max
    RATE=$((RANDOM % (HTTP_RATE_MAX - HTTP_RATE_MIN + 1) + HTTP_RATE_MIN))
    
    # Start download
    curl -s -o /dev/null --limit-rate "${RATE}M" "http://$TARGET:8000$FILE" &
    PIDS+=($!)
  fi
  
  # Generate FTP traffic
  if [ $((RANDOM % FTP_FREQUENCY)) -eq 0 ] && [ $((RANDOM % 100)) -lt $FTP_WEIGHT ]; then
    perform_ftp
  fi
  
  # Generate additional UDP streams
  if [ $((RANDOM % UDP_STREAM_FREQUENCY)) -eq 0 ] && [ $((RANDOM % 100)) -lt $UDP_WEIGHT ]; then
    PORT=${UDP_PORTS[$RANDOM % ${#UDP_PORTS[@]}]}
    STREAM_DURATION=$((RANDOM % 30 + 10))  # 10-40 seconds
    
    generate_udp_stream $PORT $STREAM_DURATION $UDP_PACKET_RATE
  fi
  
  # Log and display traffic statistics
  log_traffic_stats
  
  # Short delay to prevent CPU overload
  sleep 0.5
done

echo -e "\nTraffic generation complete!"

# Final statistics - Calculate actual test duration
ACTUAL_END_TIME=$(date +%s)
ACTUAL_DURATION=$((ACTUAL_END_TIME - START_TIME))

RX_FINAL=$(cat /sys/class/net/$INTERFACE/statistics/rx_bytes)
TX_FINAL=$(cat /sys/class/net/$INTERFACE/statistics/tx_bytes)
RX_TOTAL=$((RX_FINAL - INITIAL_RX))
TX_TOTAL=$((TX_FINAL - INITIAL_TX))
TOTAL_MB_RX=$(echo "scale=2; $RX_TOTAL/1048576" | bc)
TOTAL_MB_TX=$(echo "scale=2; $TX_TOTAL/1048576" | bc)

echo "Final statistics:"
echo "  Test duration: $ACTUAL_DURATION seconds (target: $DURATION seconds)"
echo "  Total downloaded: $TOTAL_MB_RX MB"
echo "  Total uploaded: $TOTAL_MB_TX MB"
echo "  Average download rate: $(echo "scale=2; $TOTAL_MB_RX/$ACTUAL_DURATION" | bc) MB/s"
echo "  Average upload rate: $(echo "scale=2; $TOTAL_MB_TX/$ACTUAL_DURATION" | bc) MB/s"
echo "Traffic generation completed at $(date)"
echo "Log file: $LOG_FILE"

# Clean up
trap '' EXIT
kill ${PIDS[@]} 2>/dev/null
PIDS=()

exit 0
