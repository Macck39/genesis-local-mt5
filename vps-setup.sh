#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# GENESIS VPS Setup — Complete ARM64 VPS Preparation
# Run ONCE on a fresh Ubuntu 24.04 ARM64 VPS (Oracle, Hetzner, etc.)
# Usage:     bash vps-setup.sh
# ─────────────────────────────────────────────────────────────────────────────

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

echo ""
echo -e "${CYAN}${BOLD}"
echo "  ██████  ███████ ███    ██ ███████ ███████ ██ ███████ "
echo " ██       ██      ████   ██ ██      ██      ██ ██      "
echo " ██   ███ █████   ██ ██  ██ █████   ███████ ██ ███████ "
echo " ██    ██ ██      ██  ██ ██ ██           ██ ██      ██ "
echo "  ██████  ███████ ██   ████ ███████ ███████ ██ ███████ "
echo ""
echo -e "${NC}${BOLD}  GENESIS VPS Setup — ARM64 (Oracle/Hetzner) Complete${NC}"
echo -e "  Installs: Hangover Wine 11.4 + MT5 + Ollama + Python + Genesis"
echo ""
echo "─────────────────────────────────────────────────────"

# ── Check: Run as ubuntu user, not root ───────────────────────────────────────
if [ "$EUID" -eq 0 ]; then
    echo -e "${RED}✗ Do not run as root! Run as ubuntu user.${NC}"
    exit 1
fi

if [ "$USER" != "ubuntu" ]; then
    echo -e "${YELLOW}⚠ This script expects user 'ubuntu'. Current: $USER${NC}"
    read -p "Continue anyway? (y/N): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        exit 1
    fi
fi

# ── Step 1: System Update & Base Packages ─────────────────────────────────────
echo -e "\n${YELLOW}[1/8] System update & base packages...${NC}"
sudo apt-get update -qq
sudo apt-get upgrade -y -qq
sudo apt-get install -y -qq \
    curl wget tar gzip \
    git htop tmux \
    build-essential \
    software-properties-common \
    apt-transport-https \
    ca-certificates \
    gnupg \
    lsb-release \
    xvfb \
    x11-utils \
    libx11-6 \
    libxext6 \
    libxrender1 \
    libxrandr2 \
    libxinerama1 \
    libegl1 \
    libegl-mesa0 \
    libgl1 \
    libgl1-mesa-glx \
    libgbm1 \
    libdrm2 \
    mesa-vulkan-drivers \
    vulkan-tools

# Ensure /tmp/.X11-unix exists with world-writable permissions
sudo mkdir -p /tmp/.X11-unix
sudo chmod 1777 /tmp/.X11-unix

# Create render node for software rendering (critical for headless ARM64)
sudo mkdir -p /dev/dri
sudo chmod 666 /dev/dri/renderD128 2>/dev/null || true

# ── Step 2: Install Hangover Wine 11.4 (ARM64) ────────────────────────────────
echo -e "\n${YELLOW}[2/8] Installing Hangover Wine 11.4 (ARM64)...${NC}"
cd /tmp

# Remove any conflicting Wine packages
sudo dpkg -r fonts-wine libwine wine64 wine wine32 wine64-development wine32-development 2>/dev/null || true

# Download Hangover 11.4 for Ubuntu 24.04 (noble)
HANGOVER_URL="https://github.com/AndreRH/hangover/releases/download/hangover-11.4/hangover_11.4_ubuntu2404_noble_arm64.tar"
if [ ! -f "hangover.tar" ]; then
    echo -e "  ${CYAN}⬇${NC}  Downloading Hangover 11.4..."
    wget -q "$HANGOVER_URL" -O hangover.tar
fi
tar xf hangover.tar

echo -e "  ${CYAN}📦${NC}  Installing Hangover packages..."
sudo apt install -y -qq ./hangover-libwow64fex_11.4_arm64.deb
sudo apt install -y -qq ./hangover-libarm64ecfex_11.4_arm64.deb
sudo apt install -y -qq ./hangover-wowbox64_11.4_arm64.deb
sudo apt install -y -qq ./hangover-wine_11.4~noble_arm64.deb

# Verify Wine
wine_version=$(wine --version 2>&1)
echo -e "  ${GREEN}✓${NC} Wine: $wine_version"
if [[ "$wine_version" != *"Hangover"* ]]; then
    echo -e "  ${RED}✗${NC} Hangover not detected! Installation may have failed."
    exit 1
fi

# ── Step 3: Setup & Start Persistent Xvfb (:99) ──────────────────────────────
echo -e "\n${YELLOW}[3/8] Setting up persistent Xvfb display (:99)...${NC}"

sudo tee /etc/systemd/system/xvfb-mt5.service >/dev/null <<'EOF'
[Unit]
Description=Xvfb for MT5
After=network.target

[Service]
User=ubuntu
ExecStart=/usr/bin/Xvfb :99 -screen 0 1024x768x24 -ac
Restart=always

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable xvfb-mt5
sudo systemctl restart xvfb-mt5
sleep 3

# Verify Xvfb is running
if xdpyinfo -display :99 >/dev/null 2>&1; then
    echo -e "  ${GREEN}✓${NC} Xvfb active on display :99"
else
    echo -e "  ${RED}✗${NC} Xvfb failed to start on :99!"
    sudo systemctl status xvfb-mt5 --no-pager
    echo -e "  ${CYAN}ℹ${NC}  Checking Xvfb logs..."
    journalctl -u xvfb-mt5 --no-pager -n 20
    exit 1
fi

export DISPLAY=:99

# ── Step 4: Create Clean ARM64 Wine Prefix ────────────────────────────────────
echo -e "\n${YELLOW}[4/8] Creating clean ARM64 Wine prefix...${NC}"
rm -rf ~/.wine
echo -e "  ${CYAN}⏳${NC}  Initializing Wine prefix with DISPLAY=:99..."
DISPLAY=:99 WINEPREFIX=/home/ubuntu/.wine WINEARCH=win64 wine wineboot --init

# Wait for wineserver to settle (critical on ARM64)
echo -e "  ${CYAN}⏳${NC}  Waiting for wineserver to stabilize..."
for i in {1..30}; do
    if ! pgrep -f "wineserver" >/dev/null 2>&1; then
        break
    fi
    sleep 1
done
sleep 5

# Verify ARM64 DLLs
kernel32=$(file ~/.wine/drive_c/windows/system32/kernel32.dll 2>&1)
echo -e "  ${CYAN}🔍${NC}  kernel32.dll: $kernel32"
if [[ "$kernel32" != *"Aarch64"* ]]; then
    echo -e "  ${RED}✗${NC} Wine prefix is NOT ARM64! Old prefix may exist."
    exit 1
fi
echo -e "  ${GREEN}✓${NC} Clean ARM64 Wine prefix verified"

# ── Step 5: Install MT5 Terminal ──────────────────────────────────────────────
echo -e "\n${YELLOW}[5/8] Installing MetaTrader 5...${NC}"
cd /home/ubuntu
if [ ! -f "mt5setup.exe" ]; then
    wget -q https://download.mql5.com/cdn/web/metaquotes.software.corp/mt5/mt5setup.exe
fi

echo -e "  ${CYAN}⏳${NC}  Launching MT5 installer with DISPLAY=:99..."

# Force software rendering for headless ARM64 (fixes libEGL/Vulkan errors)
export LIBGL_ALWAYS_SOFTWARE=1
export GALLIUM_DRIVER=llvmpipe
export MESA_LOADER_DRIVER_OVERRIDE=kms_swrast

DISPLAY=:99 WINEPREFIX=/home/ubuntu/.wine wine mt5setup.exe /auto &
INSTALLER_PID=$!

echo -e "  ${CYAN}⏳${NC}  Waiting for terminal64.exe to appear (polling up to 180s)..."
MT5_FOUND=0
for i in {1..36}; do
    MT5_PATH=$(find ~/.wine -name "terminal64.exe" 2>/dev/null | head -1)
    if [ -n "$MT5_PATH" ] && [ -f "$MT5_PATH" ]; then
        echo -e "\n  ${GREEN}✓${NC} MT5 installed at: $MT5_PATH"
        MT5_FOUND=1
        break
    fi
    echo -n "."
    sleep 5
done
echo ""

if [ $MT5_FOUND -eq 0 ]; then
    echo -e "  ${RED}✗${NC} MT5 installation timed out after 180 seconds!"
    echo -e "  Killing installer (PID: $INSTALLER_PID) and wine processes..."
    kill $INSTALLER_PID 2>/dev/null || true
    sleep 2
    DISPLAY=:99 WINEPREFIX=/home/ubuntu/.wine wineserver -k 2>/dev/null || true
    pkill -f "mt5setup.exe" 2>/dev/null || true
    exit 1
fi

# Wait for installer process to exit cleanly
echo -e "  ${CYAN}⏳${NC}  Waiting for installer to finalize..."
wait $INSTALLER_PID 2>/dev/null || true
sleep 5

# Clean up any remaining wine processes
DISPLAY=:99 WINEPREFIX=/home/ubuntu/.wine wineserver -k 2>/dev/null || true
sleep 3
echo -e "  ${GREEN}✓${NC} MT5 terminal ready"

# ── Step 6: Install Ollama + Default Model ────────────────────────────────────
echo -e "\n${YELLOW}[6/8] Installing Ollama + LLM model...${NC}"
if ! command -v ollama &>/dev/null; then
    curl -fsSL https://ollama.com/install.sh | sh
fi

echo -e "  ${CYAN}⬇${NC}  Pulling qwen2.5:7b-instruct-q4_K_M (4.4GB)..."
ollama pull qwen2.5:7b-instruct-q4_K_M &
OLLAMA_PID=$!

# ── Step 7: Python 3.12 + Genesis ─────────────────────────────────────────────
echo -e "\n${YELLOW}[7/8] Installing Python 3.12 + Genesis...${NC}"
sudo apt-get install -y -qq python3.12 python3.12-venv python3-pip

# Clone Genesis (if not already present)
if [ ! -d "/opt/genesis" ]; then
    sudo mkdir -p /opt/genesis
    sudo chown ubuntu:ubuntu /opt/genesis
    git clone https://github.com/api2trade/Genesis-Metatrader-Automatic-AI-Trading-System.git /opt/genesis
    cd /opt/genesis
else
    echo -e "  ${CYAN}ℹ${NC}  Genesis already at /opt/genesis"
fi

# Wait for Ollama model pull
wait $OLLAMA_PID 2>/dev/null || true
echo -e "  ${GREEN}✓${NC} Ollama model ready"

# ── Step 8: MT5 Live Service & Wrapper ────────────────────────────────────────
echo -e "\n${YELLOW}[8/8] Setting up systemd service for 24/7 MT5...${NC}"

# MT5 start wrapper
cat > /home/ubuntu/start-mt5-live.sh <<'EOF'
#!/bin/bash
# Force software rendering for headless ARM64
export LIBGL_ALWAYS_SOFTWARE=1
export GALLIUM_DRIVER=llvmpipe
export MESA_LOADER_DRIVER_OVERRIDE=kms_swrast

DISPLAY=:99 WINEPREFIX=/home/ubuntu/.wine wine \
"/home/ubuntu/.wine/drive_c/Program Files/MetaTrader 5/terminal64.exe" \
/portable "/config:C:\\windows\\temp\\live.ini"
EOF
chmod +x /home/ubuntu/start-mt5-live.sh

# MT5 live service
sudo tee /etc/systemd/system/mt5-live.service >/dev/null <<EOF
[Unit]
Description=MT5 Live Terminal
After=xvfb-mt5.service
Requires=xvfb-mt5.service

[Service]
User=ubuntu
ExecStart=/home/ubuntu/start-mt5-live.sh
Restart=no
Environment=DISPLAY=:99
Environment=WINEPREFIX=/home/ubuntu/.wine

[Install]
WantedBy=multi-user.target
EOF

# live.ini template
mkdir -p ~/.wine/drive_c/windows/temp
if [ ! -f ~/.wine/drive_c/windows/temp/live.ini ]; then
    cat > ~/.wine/drive_c/windows/temp/live.ini <<'EOF'
[Common]
Login=YOUR_MT5_LOGIN
Password=YOUR_MT5_PASSWORD
Server=YOUR_BROKER_SERVER
EnableAlgoTrading=1
EnableDllImports=0
EOF
fi

sudo systemctl daemon-reload
echo -e "  ${GREEN}✓${NC} MT5 live systemd service installed"

# Install Tailscale (Optional but Recommended)
if ! command -v tailscale &>/dev/null; then
    echo -e "  ${CYAN}ℹ${NC}  Installing Tailscale..."
    curl -fsSL https://tailscale.com/install.sh | sh || true
fi

# ── Final Summary ─────────────────────────────────────────────────────────────
echo ""
echo "─────────────────────────────────────────────────────"
echo -e "${GREEN}${BOLD}  ✓ VPS Setup Complete!${NC}"
echo "─────────────────────────────────────────────────────"
echo ""
echo -e "  ${BOLD}Installed:${NC}"
echo -e "    ${GREEN}✓${NC} Hangover Wine 11.4 (ARM64)"
echo -e "    ${GREEN}✓${NC} MetaTrader 5 (in ~/.wine)"
echo -e "    ${GREEN}✓${NC} Xvfb on :99 (systemd service active)"
echo -e "    ${GREEN}✓${NC} Ollama + qwen2.5:7b-instruct-q4_K_M"
echo -e "    ${GREEN}✓${NC} Python 3.12 + pip"
echo -e "    ${GREEN}✓${NC} MT5 live service configured"
echo ""
echo -e "  ${BOLD}Next Steps:${NC}"
echo -e "    1. ${CYAN}nano ~/.wine/drive_c/windows/temp/live.ini${NC}  (fill your MT5 login, password, server)"
echo -e "    2. ${CYAN}sudo systemctl start mt5-live${NC}  (starts MT5)"
echo -e "    3. ${CYAN}sudo systemctl status mt5-live${NC}  (verify running)"
echo -e "    4. ${CYAN}cd /opt/genesis && bash install.sh${NC}  (deploys bot)"
echo ""