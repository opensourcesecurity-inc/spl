#!/bin/bash
# SPLv3 Server Vault (SV) Docker Compose Setup Script
# Comprehensive installation with auto-start capabilities

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Network configuration
VUT_IP="10.10.10.2"
MV_IP="10.10.30.1"

# Directory structure
BASE_DIR="$HOME/WSF"
NGINX_DIR="$BASE_DIR/nginx"
FTP_DIR="$BASE_DIR/ftp"
JELLYFIN_DIR="$BASE_DIR/jellyfin"
SCRIPTS_DIR="$BASE_DIR/scripts"

# Function to display banner
display_banner() {
    clear
    echo -e "${BLUE}+------------------------------------------------------------+${NC}"
    echo -e "${BLUE}|                                                            |${NC}"
    echo -e "${BLUE}|${GREEN}    SPLv3 Server Vault Docker Compose Setup                 ${BLUE}|${NC}"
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
        docker.io \
        docker-compose \
        curl \
        wget \
        net-tools

    check_success "Packages installed successfully" "Failed to install some packages"

    # Enable Docker
    sudo systemctl enable docker
    sudo systemctl start docker
    check_success "Docker service started" "Failed to start Docker"

    # Add user to docker group
    sudo usermod -aG docker $USER
    log "WARN" "You've been added to the docker group. Log out and back in for this to take effect."

    return 0
}

# Function to set up the network
setup_network() {
    log "INFO" "Setting up network configuration..."

    # Get network interfaces
    INTERFACES=($(ip -o link show | awk -F': ' '{print $2}' | grep -v lo))

    # Display available interfaces
    echo "Available network interfaces:"
    for i in "${!INTERFACES[@]}"; do
        echo "  $((i+1)). ${INTERFACES[$i]}"
    done

    # Prompt for interface selections
    read -p "Select management interface (DHCP) [1]: " mgmt_choice
    mgmt_choice=${mgmt_choice:-1}
    MGMT_IFACE=${INTERFACES[$((mgmt_choice-1))]}

    read -p "Select MV connection interface [2]: " mv_choice
    mv_choice=${mv_choice:-2}
    MV_IFACE=${INTERFACES[$((mv_choice-1))]}

    read -p "Select VUT connection interface [3]: " vut_choice
    vut_choice=${vut_choice:-3}
    VUT_IFACE=${INTERFACES[$((vut_choice-1))]}

    # Generate netplan configuration
    NETPLAN_CONFIG="network:\\n  version: 2\\n  ethernets:\\n"
    NETPLAN_CONFIG+="    $MGMT_IFACE:\\n      dhcp4: true\\n      dhcp6: false\\n"
    NETPLAN_CONFIG+="    $MV_IFACE:\\n      dhcp4: false\\n      dhcp6: false\\n"
    NETPLAN_CONFIG+="      addresses: [10.10.30.2/30]\\n"
    NETPLAN_CONFIG+="    $VUT_IFACE:\\n      dhcp4: false\\n      dhcp6: false\\n"
    NETPLAN_CONFIG+="      addresses: [10.10.10.1/30]\\n"
    NETPLAN_CONFIG+="      routes:\\n        - to: 10.10.20.0/30\\n          via: 10.10.10.2\\n"

    echo -e "$NETPLAN_CONFIG" > /tmp/netplan-config.yaml

    # Show the configuration and ask for confirmation
    echo -e "${YELLOW}Generated netplan configuration:${NC}"
    echo -e "$NETPLAN_CONFIG"
    echo

    read -p "Apply this network configuration? [y/N]: " apply_netplan
    if [[ $apply_netplan =~ ^[Yy]$ ]]; then
        sudo cp /tmp/netplan-config.yaml /etc/netplan/01-spl-config.yaml
        sudo chmod 600 /etc/netplan/01-spl-config.yaml
        sudo netplan apply
        check_success "Network configuration applied" "Failed to apply network configuration"
    else
        log "INFO" "Network configuration not applied"
    fi

    return 0
}

# Function to create directory structure
create_directories() {
    log "INFO" "Creating directory structure..."

    mkdir -p "$BASE_DIR"
    mkdir -p "$NGINX_DIR"/{html,conf,certs}
    mkdir -p "$FTP_DIR/data"
    mkdir -p "$JELLYFIN_DIR"/{config,cache,media}
    mkdir -p "$SCRIPTS_DIR"

    check_success "Directory structure created" "Failed to create directories"

    return 0
}

# Function to create Docker Compose configuration
create_docker_compose() {
    log "INFO" "Creating Docker Compose configuration..."

    cat > "$BASE_DIR/docker-compose.yml" << 'EOF'
version: '3.8'

services:
  # HTTP/HTTPS Web Server
  nginx:
    image: nginx:latest
    container_name: wsf-nginx
    ports:
      - "8000:80"
      - "8443:443"
    volumes:
      - ./nginx/html:/usr/share/nginx/html:ro
      - ./nginx/conf:/etc/nginx/conf.d:ro
      - ./nginx/certs:/etc/nginx/certs:ro
    restart: unless-stopped
    networks:
      - wsf-network
    healthcheck:
      test: ["CMD", "curl", "-f", "http://localhost"]
      interval: 30s
      timeout: 10s
      retries: 3

  # FTP Server
  ftp:
    image: delfer/alpine-ftp-server
    container_name: wsf-ftp
    ports:
      - "21:21"
      - "21000-21010:21000-21010"
    volumes:
      - ./ftp/data:/ftp/data
    environment:
      - USERS=ftpuser|password|/ftp/data|1000
      - ADDRESS=10.10.10.1
    restart: unless-stopped
    networks:
      - wsf-network

  # Jellyfin Media Server
  jellyfin:
    image: jellyfin/jellyfin:latest
    container_name: wsf-jellyfin
    ports:
      - "8096:8096"
    volumes:
      - ./jellyfin/config:/config
      - ./jellyfin/cache:/cache
      - ./jellyfin/media:/media:ro
    restart: unless-stopped
    networks:
      - wsf-network
    healthcheck:
      test: ["CMD", "curl", "-f", "http://localhost:8096/health"]
      interval: 30s
      timeout: 10s
      retries: 3

  # iperf3 Server
  iperf3:
    image: networkstatic/iperf3
    container_name: wsf-iperf3
    ports:
      - "5201:5201"
    command: -s
    restart: unless-stopped
    networks:
      - wsf-network

networks:
  wsf-network:
    driver: bridge
EOF

    check_success "Docker Compose configuration created" "Failed to create Docker Compose config"

    return 0
}

# Function to create nginx configuration
create_nginx_config() {
    log "INFO" "Creating nginx configuration..."

    # Create nginx server config
    cat > "$NGINX_DIR/conf/default.conf" << 'EOF'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    
    root /usr/share/nginx/html;
    index index.html;
    
    server_name _;
    
    # Enable directory listing
    autoindex on;
    autoindex_exact_size off;
    autoindex_localtime on;
    
    # Allow large files
    client_max_body_size 10G;
    
    location / {
        try_files $uri $uri/ =404;
    }
    
    # Enable range requests for video streaming
    location ~* \.(mp4|mkv|avi|mov|webm|mp3|flac)$ {
        add_header Accept-Ranges bytes;
    }
}
EOF

    check_success "Nginx configuration created" "Failed to create nginx config"

    return 0
}

# Function to create web content
create_web_content() {
    log "INFO" "Creating web content..."

    # Create main index page
    cat > "$NGINX_DIR/html/index.html" << 'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>OSS SPL Server Vault</title>
    <style>
        * { margin: 0; padding: 0; box-sizing: border-box; }
        body { 
            font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Oxygen, Ubuntu, Cantarell, sans-serif;
            background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
            min-height: 100vh;
            padding: 20px;
        }
        .container {
            max-width: 1200px;
            margin: 0 auto;
        }
        .header {
            background: rgba(255, 255, 255, 0.95);
            padding: 40px;
            border-radius: 15px;
            margin-bottom: 30px;
            box-shadow: 0 10px 30px rgba(0, 0, 0, 0.3);
        }
        .header h1 {
            color: #667eea;
            font-size: 2.5em;
            margin-bottom: 10px;
        }
        .header p {
            color: #666;
            font-size: 1.2em;
        }
        .grid {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(300px, 1fr));
            gap: 20px;
            margin-bottom: 30px;
        }
        .card {
            background: rgba(255, 255, 255, 0.95);
            padding: 30px;
            border-radius: 15px;
            box-shadow: 0 5px 15px rgba(0, 0, 0, 0.2);
            transition: transform 0.3s ease;
        }
        .card:hover {
            transform: translateY(-5px);
        }
        .card h2 {
            color: #667eea;
            margin-bottom: 15px;
            font-size: 1.5em;
        }
        .card ul {
            list-style: none;
        }
        .card li {
            padding: 10px 0;
            border-bottom: 1px solid #eee;
        }
        .card li:last-child {
            border-bottom: none;
        }
        .card a {
            color: #667eea;
            text-decoration: none;
            font-weight: 500;
        }
        .card a:hover {
            text-decoration: underline;
        }
        .stats {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(200px, 1fr));
            gap: 15px;
        }
        .stat {
            background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
            color: white;
            padding: 20px;
            border-radius: 10px;
            text-align: center;
        }
        .stat h3 {
            font-size: 0.9em;
            opacity: 0.9;
            margin-bottom: 10px;
        }
        .stat p {
            font-size: 1.8em;
            font-weight: bold;
        }
        .emoji {
            font-size: 2em;
            margin-bottom: 10px;
        }
    </style>
</head>
<body>
    <div class="container">
        <div class="header">
            <h1>OSS Security Performance Lab</h1>
            <p>Server Vault - Content Distribution & Traffic Generation</p>
        </div>
        
        <div class="grid">
            <div class="card">
                <h2>About This Server</h2>
                <p>This is the OSS SPL Server Vault (SV), providing content and services for network security testing and performance analysis of firewall appliances.</p>
            </div>
            
            <div class="card">
                <h2>Available Content</h2>
                <ul>
                    <li><a href="/test_files/">Test Files Directory</a></li>
                    <li><a href="/media/">Media Content</a></li>
                    <li><a href="/documents/">Documents</a></li>
                </ul>
            </div>
            
            <div class="card">
                <h2>Services</h2>
                <ul>
                    <li><strong>HTTP:</strong> Port 8000</li>
                    <li><strong>HTTPS:</strong> Port 8443</li>
                    <li><strong>FTP:</strong> Port 21</li>
                    <li><strong>Jellyfin:</strong> Port 8096</li>
                    <li><strong>iperf3:</strong> Port 5201</li>
                </ul>
            </div>
        </div>
        
        <div class="card">
            <h2>Server Statistics</h2>
            <div class="stats">
                <div class="stat">
                    <h3>HTTP Port</h3>
                    <p>8000</p>
                </div>
                <div class="stat">
                    <h3>FTP Port</h3>
                    <p>21</p>
                </div>
                <div class="stat">
                    <h3>Streaming</h3>
                    <p>8096</p>
                </div>
                <div class="stat">
                    <h3>iperf3</h3>
                    <p>5201</p>
                </div>
                <div class="stat">
                    <h3>Status</h3>
                    <p>ONLINE</p>
                </div>
            </div>
        </div>
        
        <div class="card">
            <h2>Testing Endpoints</h2>
            <ul>
                <li><strong>HTTP:</strong> http://10.10.10.1:8000/</li>
                <li><strong>FTP:</strong> ftp://ftpuser:password@10.10.10.1:21/</li>
                <li><strong>Jellyfin:</strong> http://10.10.10.1:8096/</li>
                <li><strong>iperf3:</strong> iperf3 -c 10.10.10.1 -p 5201</li>
            </ul>
        </div>
    </div>
</body>
</html>
EOF

    # Create test files directory
    mkdir -p "$NGINX_DIR/html/test_files"
    mkdir -p "$NGINX_DIR/html/media"
    mkdir -p "$NGINX_DIR/html/documents"

    # Create test files of various sizes
    log "INFO" "Creating test files..."
    dd if=/dev/urandom of="$NGINX_DIR/html/test_files/small_1mb.bin" bs=1M count=1 2>/dev/null
    dd if=/dev/urandom of="$NGINX_DIR/html/test_files/medium_10mb.bin" bs=1M count=10 2>/dev/null
    dd if=/dev/urandom of="$NGINX_DIR/html/test_files/large_100mb.bin" bs=1M count=100 2>/dev/null
    dd if=/dev/urandom of="$NGINX_DIR/html/test_files/xlarge_1gb.bin" bs=1M count=1024 2>/dev/null

    # Create sample documents
    for i in {1..20}; do
        cat > "$NGINX_DIR/html/documents/sample_doc_$i.txt" << EOF
Sample Document $i
===================

This is a test document for HTTP traffic generation.
Created: $(date)

Content:
Lorem ipsum dolor sit amet, consectetur adipiscing elit. Sed do eiusmod 
tempor incididunt ut labore et dolore magna aliqua. Ut enim ad minim veniam, 
quis nostrud exercitation ullamco laboris nisi ut aliquip ex ea commodo consequat.

Document ID: $i
EOF
    done

    # Create README files
    cat > "$NGINX_DIR/html/media/README.txt" << 'EOF'
Media Content Directory
=======================

Place your media files (movies, music) here for:
- Jellyfin streaming tests
- HTTP download tests
- Bandwidth saturation tests

Supported formats: mp4, mkv, avi, mov, mp3, flac
EOF

    check_success "Web content created" "Failed to create web content"

    return 0
}

# Function to create FTP content
create_ftp_content() {
    log "INFO" "Creating FTP test content..."

    # Create test files for FTP
    dd if=/dev/urandom of="$FTP_DIR/data/ftp_small_1mb.bin" bs=1M count=1 2>/dev/null
    dd if=/dev/urandom of="$FTP_DIR/data/ftp_medium_10mb.bin" bs=1M count=10 2>/dev/null
    dd if=/dev/urandom of="$FTP_DIR/data/ftp_large_100mb.bin" bs=1M count=100 2>/dev/null

    # Create directory structure for Rust server backup simulation
    mkdir -p "$FTP_DIR/data/rust_backup"/{blueprints,saves,config,plugins}
    
    # Create many small files to simulate Rust server
    for i in {1..100}; do
        echo "Rust server file $i - $(date)" > "$FTP_DIR/data/rust_backup/blueprints/blueprint_$i.json"
    done

    cat > "$FTP_DIR/data/README.txt" << 'EOF'
FTP Server Content
==================

This FTP server contains test files for transfer testing.

Credentials:
- Username: ftpuser
- Password: password

Connect with: ftp://ftpuser:password@10.10.10.1:21/

Directory structure:
- /rust_backup/ - Simulated Rust game server backup (many small files)
- /*.bin - Various sized test files
EOF

    check_success "FTP content created" "Failed to create FTP content"

    return 0
}

# Function to apply network tuning
apply_network_tuning() {
    log "INFO" "Applying network performance tuning..."

    cat > /tmp/network-tuning.conf << 'EOF'
net.core.rmem_max=16777216
net.core.wmem_max=16777216
net.ipv4.tcp_rmem=4096 87380 16777216
net.ipv4.tcp_wmem=4096 65536 16777216
net.core.netdev_max_backlog=30000
net.ipv4.tcp_mtu_probing=1
net.ipv4.tcp_congestion_control=bbr
net.ipv4.tcp_fastopen=3
net.ipv4.tcp_slow_start_after_idle=0
EOF

    sudo cp /tmp/network-tuning.conf /etc/sysctl.d/10-network-tuning.conf
    sudo sysctl -p /etc/sysctl.d/10-network-tuning.conf >/dev/null 2>&1

    check_success "Network tuning applied" "Failed to apply network tuning"

    return 0
}

# Function to create management scripts
create_management_scripts() {
    log "INFO" "Creating management scripts..."

    # Create start script
    cat > "$SCRIPTS_DIR/start-wsf.sh" << 'EOF'
#!/bin/bash
cd ~/WSF
docker-compose up -d
echo "Web Server Farm started!"
echo "Services available at:"
echo "  - HTTP: http://10.10.10.1:8000/"
echo "  - FTP: ftp://ftpuser:password@10.10.10.1:21/"
echo "  - Jellyfin: http://10.10.10.1:8096/"
echo "  - iperf3: iperf3 -c 10.10.10.1"
EOF

    # Create stop script
    cat > "$SCRIPTS_DIR/stop-wsf.sh" << 'EOF'
#!/bin/bash
cd ~/WSF
docker-compose down
echo "Web Server Farm stopped!"
EOF

    # Create status script
    cat > "$SCRIPTS_DIR/status-wsf.sh" << 'EOF'
#!/bin/bash
cd ~/WSF

echo "================================"
echo "  Web Server Farm Status"
echo "================================"
echo

docker-compose ps

echo
echo "Service URLs:"
echo "  - HTTP: http://10.10.10.1:8000/"
echo "  - FTP: ftp://ftpuser:password@10.10.10.1:21/"
echo "  - Jellyfin: http://10.10.10.1:8096/"
echo "  - iperf3: iperf3 -c 10.10.10.1"

echo
echo "Docker container logs:"
docker-compose logs --tail=5
EOF

    # Create restart script
    cat > "$SCRIPTS_DIR/restart-wsf.sh" << 'EOF'
#!/bin/bash
cd ~/WSF
docker-compose restart
echo "Web Server Farm restarted!"
EOF

    chmod +x "$SCRIPTS_DIR"/*.sh

    # Create aliases
    cat >> ~/.bashrc << 'EOF'

# WSF Management Aliases
alias wsf-start='~/WSF/scripts/start-wsf.sh'
alias wsf-stop='~/WSF/scripts/stop-wsf.sh'
alias wsf-status='~/WSF/scripts/status-wsf.sh'
alias wsf-restart='~/WSF/scripts/restart-wsf.sh'
alias wsf-logs='cd ~/WSF && docker-compose logs -f'
EOF

    check_success "Management scripts created" "Failed to create management scripts"

    return 0
}

# Function to start services
start_services() {
    log "INFO" "Starting Docker Compose services..."

    cd "$BASE_DIR"
    
    # Start services with newgrp to ensure docker group membership works immediately
    sg docker -c "docker-compose up -d"
    
    if [ $? -eq 0 ]; then
        log "INFO" "Services started successfully!"
        sleep 5
        sg docker -c "docker-compose ps"
    else
        log "ERROR" "Failed to start services. You may need to log out and back in for docker group membership to take effect."
        return 1
    fi

    return 0
}

# Function to display completion message
display_completion() {
    echo
    echo -e "${GREEN}+------------------------------------------------------------+${NC}"
    echo -e "${GREEN}|                                                            |${NC}"
    echo -e "${GREEN}|          Server Vault Setup Complete!                      |${NC}"
    echo -e "${GREEN}|                                                            |${NC}"
    echo -e "${GREEN}+------------------------------------------------------------+${NC}"
    echo
    echo -e "${YELLOW}Services Running:${NC}"
    echo "  [OK] nginx - HTTP/HTTPS server (ports 8000, 8443)"
    echo "  [OK] FTP server (port 21)"
    echo "  [OK] Jellyfin media server (port 8096)"
    echo "  [OK] iperf3 server (port 5201)"
    echo
    echo -e "${YELLOW}Content Directories:${NC}"
    echo "  - Web: $NGINX_DIR/html/"
    echo "  - FTP: $FTP_DIR/data/"
    echo "  - Media: $JELLYFIN_DIR/media/"
    echo
    echo -e "${YELLOW}Management Commands:${NC}"
    echo "  - wsf-start   : Start all services"
    echo "  - wsf-stop    : Stop all services"
    echo "  - wsf-status  : Check service status"
    echo "  - wsf-restart : Restart all services"
    echo "  - wsf-logs    : View service logs"
    echo
    echo -e "${YELLOW}Test the services:${NC}"
    echo "  - HTTP: curl http://10.10.10.1:8000/"
    echo "  - FTP: ftp ftpuser@10.10.10.1"
    echo "  - Jellyfin: http://10.10.10.1:8096/"
    echo "  - iperf3: iperf3 -c 10.10.10.1"
    echo
    echo -e "${YELLOW}Auto-start on boot:${NC}"
    echo "  All services will automatically start when the vault boots!"
    echo "  (Docker Compose restart policy: unless-stopped)"
    echo
    echo -e "${YELLOW}Next Steps:${NC}"
    echo "  1. Add your media files to $JELLYFIN_DIR/media/"
    echo "  2. Access Jellyfin at http://10.10.10.1:8096/ for initial setup"
    echo "  3. Add your Rust backup to $FTP_DIR/data/rust_backup/"
    echo "  4. Connect the SV to the VUT and test traffic flow"
    echo
    echo -e "${YELLOW}IMPORTANT:${NC}"
    echo "  You may need to log out and back in for docker commands to work"
    echo "  without sudo. After that, use 'wsf-start' to manage services."
    echo
}

# Main installation function
main() {
    display_banner

    log "INFO" "Starting Server Vault installation..."
    echo

    # Run installation steps
    install_dependencies
    setup_network
    create_directories
    create_docker_compose
    create_nginx_config
    create_web_content
    create_ftp_content
    apply_network_tuning
    create_management_scripts
    start_services

    # Source bashrc to enable aliases
    source ~/.bashrc 2>/dev/null

    display_completion

    return 0
}

# Run main function
main "$@"