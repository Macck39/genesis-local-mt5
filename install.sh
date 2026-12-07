#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# GENESIS Local MT5 + Ollama — Auto-Installer for ARM64 VPS
# Tested on: Ubuntu 24.04 ARM64 (Oracle, Hetzner, any Ubuntu 24.04 ARM64)
# Usage:     bash install.sh
# ─────────────────────────────────────────────────────────────────────────────

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

INSTALL_DIR="/opt/genesis"
VENV="$INSTALL_DIR/venv"
PYTHON="$VENV/bin/python3"
PIP="$VENV/bin/pip"

echo ""
echo -e "${CYAN}${BOLD}"
echo "  ██████  ███████ ███    ██ ███████ ███████ ██ ███████ "
echo " ██       ██      ████   ██ ██      ██      ██ ██      "
echo " ██   ███ █████   ██ ██  ██ █████   ███████ ██ ███████ "
echo " ██    ██ ██      ██  ██ ██ ██           ██ ██      ██ "
echo "  ██████  ███████ ██   ████ ███████ ███████ ██ ███████ "
echo ""
echo -e "${NC}${BOLD}  GENESIS Local MT5 + Ollama — Autonomous Forex Trading${NC}"
echo -e "  Zero API costs • Runs on ARM64 via Hangover Wine • Local LLM"
echo ""
echo "─────────────────────────────────────────────────────"

# ── Step 1: System packages ───────────────────────────────────────────────────
echo -e "\n${YELLOW}[1/10] Installing system packages...${NC}"
sudo apt-get update -qq
sudo apt-get install -y -qq \
    python3.12 python3.12-venv python3-pip \
    git curl wget tar gzip \
    xvfb \
    build-essential \
    htop tmux

# ── Step 2: Create install directory ─────────────────────────────────────────
echo -e "\n${YELLOW}[2/10] Creating install directory at $INSTALL_DIR...${NC}"
sudo mkdir -p "$INSTALL_DIR"
sudo chown "$USER":"$USER" "$INSTALL_DIR"

# Copy all repo files into install dir (already there if running from repo)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ "$SCRIPT_DIR" != "$INSTALL_DIR" ]; then
    cp -r "$SCRIPT_DIR"/. "$INSTALL_DIR/"
fi
echo -e "  ${GREEN}✓${NC} Files ready at $INSTALL_DIR"

# ── Step 3: Python virtual environment ───────────────────────────────────────
echo -e "\n${YELLOW}[3/10] Creating Python virtual environment...${NC}"
python3.12 -m venv "$VENV"
"$PIP" install --upgrade pip -q
"$PIP" install -r "$INSTALL_DIR/requirements.txt" -q
echo -e "  ${GREEN}✓${NC} Virtual environment ready at $VENV"

# ── Step 4: Log directories ───────────────────────────────────────────────────
echo -e "\n${YELLOW}[4/10] Creating log directories...${NC}"
sudo mkdir -p /var/log/hermes
sudo chown "$USER":"$USER" /var/log/hermes
echo -e "  ${GREEN}✓${NC} /var/log/hermes"

# ── Step 5: Environment file ──────────────────────────────────────────────────
echo -e "\n${YELLOW}[5/10] Setting up environment variables...${NC}"
ENV_FILE="$INSTALL_DIR/.env"

if [ -f "$ENV_FILE" ]; then
    echo -e "  ${CYAN}ℹ${NC}  .env already exists — skipping (edit manually if needed)"
else
    cp "$INSTALL_DIR/.env.example" "$ENV_FILE"
    echo ""
    echo -e "  ${BOLD}You need to fill in your credentials.${NC}"
    echo -e "  ${CYAN}Telegram Bot:${NC}    https://t.me/BotFather → /newbot"
    echo -e "  ${CYAN}Chat ID:${NC}         https://t.me/userinfobot"
    echo -e "  ${CYAN}MT5 Path:${NC}        ~/.wine/drive_c/Program Files/MetaTrader 5/terminal64.exe"
    echo ""

    read -p "  Telegram Bot Token: " tgtoken
    read -p "  Telegram Chat ID:   " tgchat

    sed -i "s|YOUR_TELEGRAM_BOT_TOKEN|$tgtoken|g" "$ENV_FILE"
    sed -i "s|YOUR_TELEGRAM_CHAT_ID|$tgchat|g" "$ENV_FILE"

    chmod 600 "$ENV_FILE"
    echo -e "  ${GREEN}✓${NC} .env created and secured (chmod 600)"
    echo -e "  ${YELLOW}⚠${NC}  Edit $ENV_FILE to set MT5_PATH if different from default"
fi

# ── Step 6: Install Ollama + Model ────────────────────────────────────────────
echo -e "\n${YELLOW}[6/10] Installing Ollama + LLM model...${NC}"
if ! command -v ollama &> /dev/null; then
    curl -fsSL https://ollama.com/install.sh | sh
    echo -e "  ${GREEN}✓${NC} Ollama installed"
else
    echo -e "  ${CYAN}ℹ${NC}  Ollama already installed"
fi

# Pull default model
MODEL=$(grep OLLAMA_MODEL "$ENV_FILE" | cut -d= -f2 | tr -d ' ' | tr -d '"')
if [ -z "$MODEL" ]; then
    MODEL="qwen2.5:7b-instruct-q4_K_M"
fi
echo -e "  ${CYAN}⬇${NC}  Pulling model: $MODEL (this may take a few minutes)..."
ollama pull "$MODEL" || echo -e "  ${YELLOW}⚠${NC}  Model pull failed — run manually: ollama pull $MODEL"
echo -e "  ${GREEN}✓${NC} Ollama model ready"

# ── Step 7: Verify Hangover Wine + MT5 ────────────────────────────────────────
echo -e "\n${YELLOW}[7/10] Verifying MT5 via Hangover Wine...${NC}"
if command -v wine &> /dev/null; then
    wine_version=$(wine --version 2>&1)
    echo -e "  ${CYAN}ℹ${NC}  Wine: $wine_version"
    if [[ "$wine_version" == *"Hangover"* ]]; then
        echo -e "  ${GREEN}✓${NC} Hangover Wine detected"
    else
        echo -e "  ${YELLOW}⚠${NC}  Not Hangover Wine — MT5 may not work correctly"
    fi
else
    echo -e "  ${RED}✗${NC}  Wine not found — run vps-setup.sh first!"
fi

MT5_PATH=$(grep MT5_PATH "$ENV_FILE" | cut -d= -f2- | tr -d ' ' | tr -d '"')
if [ -f "$MT5_PATH" ]; then
    echo -e "  ${GREEN}✓${NC} MT5 terminal found at $MT5_PATH"
else
    echo -e "  ${YELLOW}⚠${NC}  MT5 not found at $MT5_PATH — install via: wine mt5setup.exe /auto"
fi

# ── Step 8: Systemd services for 24/7 MT5 ────────────────────────────────────
echo -e "\n${YELLOW}[8/10] Installing systemd services for 24/7 MT5...${NC}"

# Xvfb service
sudo tee /etc/systemd/system/xvfb-mt5.service >/dev/null <<'EOF'
[Unit]
Description=Xvfb for MT5
After=network.target

[Service]
User=ubuntu
ExecStart=/usr/bin/Xvfb :99 -screen 0 1024x768x24
Restart=always

[Install]
WantedBy=multi-user.target
EOF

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

# MT5 start wrapper
cat > /home/ubuntu/start-mt5-live.sh <<'EOF'
#!/bin/bash
DISPLAY=:99 WINEPREFIX=/home/ubuntu/.wine wine \
"/home/ubuntu/.wine/drive_c/Program Files/MetaTrader 5/terminal64.exe" \
/portable "/config:C:\\windows\\temp\\live.ini"
EOF
chmod +x /home/ubuntu/start-mt5-live.sh

# live.ini template
mkdir -p ~/.wine/drive_c/windows/temp
cat > ~/.wine/drive_c/windows/temp/live.ini <<'EOF'
[Common]
Login=YOUR_MT5_LOGIN
Password=YOUR_MT5_PASSWORD
Server=YOUR_BROKER_SERVER
EnableAlgoTrading=1
EnableDllImports=0
EOF

sudo systemctl daemon-reload
sudo systemctl enable xvfb-mt5
echo -e "  ${GREEN}✓${NC} Systemd services installed"
echo -e "  ${CYAN}ℹ${NC}  After filling live.ini, start MT5: sudo systemctl start mt5-live"

# ── Step 9: Cron jobs ─────────────────────────────────────────────────────────
echo -e "\n${YELLOW}[9/10] Installing cron jobs...${NC}"
CRON_TMP=$(mktemp)
crontab -l 2>/dev/null > "$CRON_TMP" || true

add_cron() {
    local entry=$1
    grep -qF "$entry" "$CRON_TMP" || echo "$entry" >> "$CRON_TMP"
}

# Genesis autonomous engine (every 5 min)
add_cron "*/5 * * * * cd $INSTALL_DIR && $PYTHON $INSTALL_DIR/core/genesis_autonomous.py >> /var/log/hermes/autonomous.log 2>&1"
# Hermes LLM macro cycle (hourly)
add_cron "0 * * * * cd $INSTALL_DIR && $PYTHON $INSTALL_DIR/core/trading_cycle.py >> /var/log/hermes/trading_cycle.log 2>&1"
# Daily report (6 AM)
add_cron "0 6 * * * cd $INSTALL_DIR && $PYTHON $INSTALL_DIR/core/genesis_daily_report.py >> /var/log/hermes/daily_report.log 2>&1"
# Heartbeat (every 10 min)
add_cron "*/10 * * * * cd $INSTALL_DIR && $PYTHON $INSTALL_DIR/core/heartbeat.py >> /var/log/hermes/heartbeat.log 2>&1"

crontab "$CRON_TMP"
rm "$CRON_TMP"
echo -e "  ${GREEN}✓${NC} Cron jobs installed"

# ── Step 10: CLI shortcuts ────────────────────────────────────────────────────
echo -e "\n${YELLOW}[10/10] Installing CLI shortcuts...${NC}"

sudo bash -c "cat > /usr/local/bin/genesis-scan << 'EOF'
#!/usr/bin/env bash
SYMBOL=\${1:-EURUSDxx}
echo ""
echo "=== GENESIS FULL SCAN: \$SYMBOL ==="
echo ""
for bot in ares apollo athena artemis zeus; do
    echo "--- \$bot ---"
    \$bot analyze \$SYMBOL 2>/dev/null | python3 -c "import sys,json; d=json.load(sys.stdin); print(f'  Action: {d.get(\"action\",\"?\")}' + (f' | {d.get(\"direction\",\"?\")} | R:R {d.get(\"rr_ratio\",\"?\")}' if d.get(\"action\")==\"trade\" else f' — {str(d.get(\"reason\",\""))[:80]}')" 2>/dev/null || echo "  (scan error)"
done
echo ""
EOF"

# Strategy shortcuts
for bot in ares apollo athena artemis zeus; do
    sudo bash -c "cat > /usr/local/bin/$bot << 'EOF'
#!/usr/bin/env bash
$PYTHON $INSTALL_DIR/strategies/$bot/${bot}_tool.py \"\$@\"
EOF"
done

sudo chmod +x /usr/local/bin/genesis-scan /usr/local/bin/ares /usr/local/bin/apollo /usr/local/bin/athena /usr/local/bin/artemis /usr/local/bin/zeus
echo -e "  ${GREEN}✓${NC} CLI shortcuts: genesis-scan, ares, apollo, athena, artemis, zeus"

# ── Done ──────────────────────────────────────────────────────────────────────
echo ""
echo "─────────────────────────────────────────────────────"
echo -e "${GREEN}${BOLD}  ✓ GENESIS Local MT5 + Ollama installed successfully!${NC}"
echo "─────────────────────────────────────────────────────"
echo ""
echo -e "  ${BOLD}Next Steps:${NC}"
echo -e "    1. Edit ~/.wine/drive_c/windows/temp/live.ini with MT5 credentials"
echo -e "    2. Edit $ENV_FILE to verify MT5_PATH and settings"
echo -e "    3. Start MT5: ${CYAN}sudo systemctl start mt5-live${NC}"
echo -e "    4. Verify MT5 running: ${CYAN}tail -f /var/log/hermes/autonomous.log${NC}"
echo -e "    5. Test scan: ${CYAN}genesis-scan EURUSDxx${NC}"
echo ""
echo -e "  ${BOLD}Logs:${NC}"
echo -e "    tail -f /var/log/hermes/autonomous.log      # 5-min strategy engine"
echo -e "    tail -f /var/log/hermes/trading_cycle.log   # Hourly LLM macro"
echo -e "    tail -f /var/log/hermes/daily_report.log    # Daily summary"
echo ""
echo -e "  ${BOLD}MT5 Control:${NC}"
echo -e "    sudo systemctl status mt5-live              # Check MT5 status"
echo -e "    sudo systemctl restart mt5-live             # Restart MT5"
echo -e "    sudo systemctl stop mt5-live                # Stop MT5 (e.g. for backtest)"
echo ""
echo -e "  ${BOLD}Ollama:${NC}"
echo -e "    ollama list                                 # List models"
echo -e "    ollama pull llama3.1:8b-instruct-q4_K_M     # Pull different model"
echo ""
echo -e "  ${YELLOW}⚠  Hephaestus (Grid/Martingale) is DISABLED by default.${NC}"
echo -e "     Enable in .env if you understand the risks."
echo ""