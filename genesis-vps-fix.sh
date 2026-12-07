#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# GENESIS VPS Complete Fix Script
# Run ONCE on a fresh Ubuntu 24.04 ARM64 VPS (Oracle, Hetzner, etc.)
# Usage:     bash genesis-vps-fix.sh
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
echo -e "${NC}${BOLD}  GENESIS VPS Complete Fix — ARM64 (Oracle/Hetzner)${NC}"
echo -e "  Installs: Hangover Wine 11.4 + MT5 + Ollama + Python + Genesis (patched)"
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

# ── Step 1: Clean Slate ───────────────────────────────────────────────────────
echo -e "\n${YELLOW}[1/16] Cleaning previous failed attempts...${NC}"
sudo systemctl stop mt5-live 2>/dev/null || true
sudo systemctl stop xvfb-mt5 2>/dev/null || true
sudo pkill -9 -f "wine" 2>/dev/null || true
sudo pkill -9 -f "Xvfb" 2>/dev/null || true
rm -rf ~/.wine

# ── Step 2: Base Packages (Ubuntu 24.04 compatible) ───────────────────────────
echo -e "\n${YELLOW}[2/16] Installing base packages...${NC}"
sudo apt-get update -qq
sudo apt-get install -y -qq \
    curl wget git xvfb x11-utils unzip \
    libx11-6 libxext6 libxrender1 libxrandr2 libxinerama1 \
    libegl1 libegl-mesa0 libgl1 libgbm1 libdrm2 \
    mesa-vulkan-drivers vulkan-tools \
    python3.12 python3.12-venv python3-pip

# Ensure /tmp/.X11-unix exists
sudo mkdir -p /tmp/.X11-unix
sudo chmod 1777 /tmp/.X11-unix

# Create render node for software rendering
sudo mkdir -p /dev/dri
sudo chmod 666 /dev/dri/renderD128 2>/dev/null || true

# ── Step 3: Hangover Wine 11.4 (ARM64) ────────────────────────────────────────
echo -e "\n${YELLOW}[3/16] Installing Hangover Wine 11.4 (ARM64)...${NC}"
cd /tmp
sudo dpkg -r fonts-wine libwine wine64 wine wine32 wine64-development wine32-development 2>/dev/null || true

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

# ── Step 4: Persistent Xvfb on :99 ────────────────────────────────────────────
echo -e "\n${YELLOW}[4/16] Setting up persistent Xvfb display (:99)...${NC}"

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
sudo systemctl enable --now xvfb-mt5
sleep 3

# Verify Xvfb is running
if xdpyinfo -display :99 >/dev/null 2>&1; then
    echo -e "  ${GREEN}✓${NC} Xvfb active on display :99"
else
    echo -e "  ${RED}✗${NC} Xvfb failed to start on :99!"
    sudo systemctl status xvfb-mt5 --no-pager
    journalctl -u xvfb-mt5 --no-pager -n 20
    exit 1
fi

export DISPLAY=:99

# ── Step 5: Clean ARM64 Wine Prefix ───────────────────────────────────────────
echo -e "\n${YELLOW}[5/16] Creating clean ARM64 Wine prefix...${NC}"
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

# ── Step 6: Install MT5 Terminal ──────────────────────────────────────────────
echo -e "\n${YELLOW}[6/16] Installing MetaTrader 5...${NC}"
cd /home/ubuntu
if [ ! -f "mt5setup.exe" ]; then
    wget -q https://download.mql5.com/cdn/web/metaquotes.software.corp/mt5/mt5setup.exe
fi

# Force software rendering for headless ARM64
export LIBGL_ALWAYS_SOFTWARE=1
export GALLIUM_DRIVER=llvmpipe
export MESA_LOADER_DRIVER_OVERRIDE=kms_swrast

echo -e "  ${CYAN}⏳${NC}  Launching MT5 installer with DISPLAY=:99..."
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

# ── Step 7: MT5 Start Wrapper (with software rendering) ───────────────────────
echo -e "\n${YELLOW}[7/16] Creating MT5 start wrapper...${NC}"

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
echo -e "  ${GREEN}✓${NC} Wrapper created: /home/ubuntu/start-mt5-live.sh"

# ── Step 8: MT5 Live Systemd Service ──────────────────────────────────────────
echo -e "\n${YELLOW}[8/16] Setting up MT5 systemd service...${NC}"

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

sudo systemctl daemon-reload
echo -e "  ${GREEN}✓${NC} MT5 live systemd service installed"

# ── Step 9: live.ini Template ─────────────────────────────────────────────────
echo -e "\n${YELLOW}[9/16] Creating live.ini template...${NC}"

mkdir -p ~/.wine/drive_c/windows/temp
cat > ~/.wine/drive_c/windows/temp/live.ini <<'EOF'
[Common]
Login=YOUR_MT5_LOGIN
Password=YOUR_MT5_PASSWORD
Server=ICMarketsSC-Demo
EnableAlgoTrading=1
EnableDllImports=0
EOF

echo -e "  ${GREEN}✓${NC} Template created: ~/.wine/drive_c/windows/temp/live.ini"
echo -e "  ${YELLOW}⚠${NC}  YOU MUST EDIT THIS FILE WITH YOUR CREDENTIALS"

# ── Step 10: Clone Genesis Repo ───────────────────────────────────────────────
echo -e "\n${YELLOW}[10/16] Cloning Genesis repository...${NC}"

sudo rm -rf /opt/genesis
sudo mkdir -p /opt/genesis
sudo chown ubuntu:ubuntu /opt/genesis
git clone https://github.com/api2trade/Genesis-Metatrader-Automatic-AI-Trading-System.git /opt/genesis
cd /opt/genesis
echo -e "  ${GREEN}✓${NC} Genesis cloned to /opt/genesis"

# ── Step 11: Apply Patched Files ──────────────────────────────────────────────
echo -e "\n${YELLOW}[11/16] Applying patched files (local MT5 + Ollama)...${NC}"

# services/mt5_client.py
cat > services/mt5_client.py <<'PYEOF'
"""
MT5 Client for ARM64 Linux - uses Wine Python subprocess for MetaTrader5
MetaTrader5 package is Windows-only, so we run it via Wine Python
"""
import os
import json
import subprocess
from typing import Dict, Any, List
from threading import Lock

_client = None
_lock = Lock()

def get_mt5_client():
    global _client
    with _lock:
        if _client is None:
            _client = MT5Client()
        return _client

class MT5Client:
    def __init__(self):
        # Find Wine Python
        self.wine_python = self._find_wine_python()
        if not self.wine_python:
            raise RuntimeError("Wine Python not found. Run genesis-vps-fix.sh first.")
        
        # Initialize MT5 in Wine
        self._wine_run("init_mt5.py")
    
    def _find_wine_python(self) -> str:
        """Find Python executable in Wine prefix."""
        paths = [
            "/home/ubuntu/.wine/drive_c/python312/python.exe",
            "/home/ubuntu/.wine/drive_c/Python312/python.exe",
            "/home/ubuntu/.wine/drive_c/Program Files/Python312/python.exe",
        ]
        for p in paths:
            if os.path.exists(p):
                return p
        # Search
        import glob
        found = glob.glob("/home/ubuntu/.wine/drive_c/**/python.exe", recursive=True)
        return found[0] if found else ""
    
    def _wine_run(self, script_name: str, args: list = None, input_data: dict = None) -> dict:
        """Run a Python script in Wine and return JSON output."""
        script_path = f"/opt/genesis/mt5_bridge/{script_name}"
        cmd = [
            "DISPLAY=:99",
            "WINEPREFIX=/home/ubuntu/.wine",
            "wine", self.wine_python, script_path
        ]
        if args:
            cmd.extend(args)
        
        env = os.environ.copy()
        env["DISPLAY"] = ":99"
        env["WINEPREFIX"] = "/home/ubuntu/.wine"
        
        proc = subprocess.run(
            " ".join(cmd), shell=True, capture_output=True, text=True,
            env=env, timeout=60, input=json.dumps(input_data) if input_data else None
        )
        
        if proc.returncode != 0:
            raise RuntimeError(f"Wine MT5 error: {proc.stderr}")
        
        try:
            return json.loads(proc.stdout.strip())
        except json.JSONDecodeError:
            return {"raw": proc.stdout.strip()}
    
    def get_account_info(self) -> Dict[str, Any]:
        return self._wine_run("get_account_info.py")
    
    def get_symbol_info(self, symbol: str) -> Dict[str, Any]:
        return self._wine_run("get_symbol_info.py", [symbol])
    
    def get_rates(self, symbol: str, timeframe: int, count: int) -> List[Dict]:
        return self._wine_run("get_rates.py", [symbol, str(timeframe), str(count)])
    
    def get_positions(self) -> List[Dict]:
        return self._wine_run("get_positions.py")
    
    def get_orders(self) -> List[Dict]:
        return self._wine_run("get_orders.py")
    
    def order_send(self, request: Dict) -> Dict:
        return self._wine_run("order_send.py", input_data=request)
    
    def symbol_select(self, symbol: str, enable: bool = True) -> bool:
        result = self._wine_run("symbol_select.py", [symbol, "1" if enable else "0"])
        return result.get("success", False)
    
    def shutdown(self):
        self._wine_run("shutdown.py")
PYEOF

# Create mt5_bridge scripts directory
mkdir -p mt5_bridge

# mt5_bridge/init_mt5.py
cat > mt5_bridge/init_mt5.py <<'PYEOF'
import MetaTrader5 as mt5
import os
import json
import sys

def main():
    try:
        if not mt5.initialize():
            print(json.dumps({"error": f"MT5 init failed: {mt5.last_error()}"}))
            sys.exit(1)
        
        login = int(os.getenv("MT5_LOGIN", "0"))
        password = os.getenv("MT5_PASSWORD", "")
        server = os.getenv("MT5_SERVER", "")
        
        if login and password and server:
            if not mt5.login(login, password=password, server=server):
                print(json.dumps({"error": f"MT5 login failed: {mt5.last_error()}"}))
                sys.exit(1)
        
        print(json.dumps({"success": True}))
    except Exception as e:
        print(json.dumps({"error": str(e)}))
        sys.exit(1)

if __name__ == "__main__":
    main()
PYEOF

# mt5_bridge/get_account_info.py
cat > mt5_bridge/get_account_info.py <<'PYEOF'
import MetaTrader5 as mt5
import json
import sys

def main():
    try:
        info = mt5.account_info()
        if info is None:
            print(json.dumps({"error": f"Account info failed: {mt5.last_error()}"}))
            sys.exit(1)
        
        print(json.dumps({
            "login": info.login,
            "server": info.server,
            "balance": info.balance,
            "equity": info.equity,
            "margin": info.margin,
            "free_margin": info.margin_free,
            "leverage": info.leverage,
            "currency": info.currency,
            "trade_allowed": info.trade_allowed,
            "trade_expert": info.trade_expert
        }))
    except Exception as e:
        print(json.dumps({"error": str(e)}))
        sys.exit(1)

if __name__ == "__main__":
    main()
PYEOF

# mt5_bridge/get_symbol_info.py
cat > mt5_bridge/get_symbol_info.py <<'PYEOF'
import MetaTrader5 as mt5
import json
import sys

def main():
    try:
        symbol = sys.argv[1] if len(sys.argv) > 1 else "EURUSDm"
        info = mt5.symbol_info(symbol)
        if info is None:
            print(json.dumps({"error": f"Symbol {symbol} not found"}))
            sys.exit(1)
        
        print(json.dumps({
            "symbol": info.name,
            "bid": info.bid,
            "ask": info.ask,
            "spread": info.spread,
            "point": info.point,
            "digits": info.digits,
            "trade_mode": info.trade_mode,
            "min_lot": info.volume_min,
            "max_lot": info.volume_max,
            "step_lot": info.volume_step
        }))
    except Exception as e:
        print(json.dumps({"error": str(e)}))
        sys.exit(1)

if __name__ == "__main__":
    main()
PYEOF

# mt5_bridge/get_rates.py
cat > mt5_bridge/get_rates.py <<'PYEOF'
import MetaTrader5 as mt5
import json
import sys
from datetime import datetime

def main():
    try:
        symbol = sys.argv[1] if len(sys.argv) > 1 else "EURUSDm"
        timeframe = int(sys.argv[2]) if len(sys.argv) > 2 else mt5.TIMEFRAME_H1
        count = int(sys.argv[3]) if len(sys.argv) > 3 else 100
        
        rates = mt5.copy_rates_from_pos(symbol, timeframe, 0, count)
        if rates is None:
            print(json.dumps({"error": f"Rates failed: {mt5.last_error()}"}))
            sys.exit(1)
        
        result = [{
            "time": datetime.fromtimestamp(r.time).isoformat(),
            "open": r.open, "high": r.high, "low": r.low, "close": r.close,
            "tick_volume": r.tick_volume, "spread": r.spread, "real_volume": r.real_volume
        } for r in rates]
        print(json.dumps(result))
    except Exception as e:
        print(json.dumps({"error": str(e)}))
        sys.exit(1)

if __name__ == "__main__":
    main()
PYEOF

# mt5_bridge/get_positions.py
cat > mt5_bridge/get_positions.py <<'PYEOF'
import MetaTrader5 as mt5
import json
import sys

def main():
    try:
        positions = mt5.positions_get()
        if positions is None:
            print(json.dumps([]))
            return
        
        result = [{
            "ticket": p.ticket, "symbol": p.symbol,
            "type": "BUY" if p.type == mt5.ORDER_TYPE_BUY else "SELL",
            "volume": p.volume, "open_price": p.price_open, "sl": p.sl, "tp": p.tp,
            "profit": p.profit, "swap": p.swap, "comment": p.comment
        } for p in positions]
        print(json.dumps(result))
    except Exception as e:
        print(json.dumps({"error": str(e)}))
        sys.exit(1)

if __name__ == "__main__":
    main()
PYEOF

# mt5_bridge/get_orders.py
cat > mt5_bridge/get_orders.py <<'PYEOF'
import MetaTrader5 as mt5
import json
import sys

def main():
    try:
        orders = mt5.orders_get()
        if orders is None:
            print(json.dumps([]))
            return
        
        result = [{
            "ticket": o.ticket, "symbol": o.symbol, "type": o.type,
            "volume": o.volume_initial, "price": o.price_open, "sl": o.sl, "tp": o.tp
        } for o in orders]
        print(json.dumps(result))
    except Exception as e:
        print(json.dumps({"error": str(e)}))
        sys.exit(1)

if __name__ == "__main__":
    main()
PYEOF

# mt5_bridge/order_send.py
cat > mt5_bridge/order_send.py <<'PYEOF'
import MetaTrader5 as mt5
import json
import sys

def main():
    try:
        request = json.load(sys.stdin)
        result = mt5.order_send(request)
        if result is None:
            print(json.dumps({"error": f"Order failed: {mt5.last_error()}"}))
            sys.exit(1)
        
        print(json.dumps({
            "retcode": result.retcode, "deal": result.deal, "order": result.order,
            "volume": result.volume, "price": result.price, "comment": result.comment,
            "request_id": result.request_id
        }))
    except Exception as e:
        print(json.dumps({"error": str(e)}))
        sys.exit(1)

if __name__ == "__main__":
    main()
PYEOF

# mt5_bridge/symbol_select.py
cat > mt5_bridge/symbol_select.py <<'PYEOF'
import MetaTrader5 as mt5
import json
import sys

def main():
    try:
        symbol = sys.argv[1] if len(sys.argv) > 1 else "EURUSDm"
        enable = sys.argv[2] == "1" if len(sys.argv) > 2 else True
        success = mt5.symbol_select(symbol, enable)
        print(json.dumps({"success": success}))
    except Exception as e:
        print(json.dumps({"error": str(e)}))
        sys.exit(1)

if __name__ == "__main__":
    main()
PYEOF

# mt5_bridge/shutdown.py
cat > mt5_bridge/shutdown.py <<'PYEOF'
import MetaTrader5 as mt5
import json

mt5.shutdown()
print(json.dumps({"success": True}))
PYEOF

echo -e "  ${GREEN}✓${NC} MT5 bridge scripts created"

# services/llm_client.py
cat > services/llm_client.py <<'PYEOF'
import json
import httpx
import os
from typing import Dict, Any, Optional

_client = None

def get_llm_client():
    global _client
    if _client is None:
        _client = OllamaClient(
            os.getenv("OLLAMA_BASE_URL", "http://localhost:11434"),
            os.getenv("OLLAMA_MODEL", "qwen2.5:7b-instruct-q4_K_M")
        )
    return _client

class OllamaClient:
    def __init__(self, base_url: str, model: str):
        self.base_url = base_url.rstrip("/")
        self.model = model
        self.client = httpx.Client(timeout=120.0)
    
    def generate(self, prompt: str, max_tokens: int = 512, temperature: float = 0.1, json_schema: Optional[Dict] = None) -> str:
        payload = {"model": self.model, "prompt": prompt, "stream": False,
                   "options": {"num_predict": max_tokens, "temperature": temperature, "top_p": 0.9}}
        if json_schema: payload["format"] = json_schema
        resp = self.client.post(f"{self.base_url}/api/generate", json=payload)
        resp.raise_for_status()
        return resp.json().get("response", "").strip()
    
    def generate_json(self, prompt: str, schema: Dict[str, Any], max_tokens: int = 1024) -> Dict:
        json_prompt = f"{prompt}\n\nRespond ONLY with valid JSON matching this schema:\n{json.dumps(schema)}"
        response = self.generate(json_prompt, max_tokens=max_tokens, temperature=0.0)
        try:
            start, end = response.find("{"), response.rfind("}") + 1
            if start >= 0 and end > start: return json.loads(response[start:end])
        except: pass
        raise ValueError(f"Failed to parse JSON: {response[:200]}")
PYEOF

# requirements.txt
cat > requirements.txt <<'PYEOF'
httpx
psutil
pydantic
pydantic-settings
python-dotenv
requests
schedule
ta
pandas
numpy
PYEOF

# .env.example
cat > .env.example <<'PYEOF'
TELEGRAM_BOT_TOKEN=
TELEGRAM_CHAT_ID=
OLLAMA_BASE_URL=http://localhost:11434
OLLAMA_MODEL=qwen2.5:7b-instruct-q4_K_M
MT5_LOGIN=
MT5_PASSWORD=
MT5_SERVER=ICMarketsSC-Demo
SYMBOL_SUFFIX=m
RISK_PER_TRADE=0.02
MAX_DAILY_DRAWDOWN=0.05
MAX_OPEN_TRADES=5
MAGIC_NUMBER=20240101
TRADING_START_HOUR=0
TRADING_END_HOUR=23
PYEOF

echo -e "  ${GREEN}✓${NC} Patched files applied"

# ── Step 12: Python Venv + Dependencies ───────────────────────────────────────
echo -e "\n${YELLOW}[12/16] Setting up Python virtual environment...${NC}"

# Clean tmp first (remove old installers)
echo -e "  ${CYAN}🧹${NC}  Cleaning /tmp..."
rm -f /tmp/hangover.tar /tmp/mt5setup.exe /tmp/python-embed.zip /tmp/python-*.msi 2>/dev/null || true

# Install Python in Wine using embeddable zip (reliable, no MSI issues)
echo -e "  ${CYAN}⏳${NC}  Installing Python 3.12 embeddable in Wine..."
cd /tmp
wget -q https://www.python.org/ftp/python/3.12.7/python-3.12.7-embed-amd64.zip -O python-embed.zip
unzip -q python-embed.zip -d ~/.wine/drive_c/python312

# Fix python312._pth to enable site-packages
echo "import site" >> ~/.wine/drive_c/python312/python312._pth

WINE_PYTHON=~/.wine/drive_c/python312/python.exe
echo -e "  ${GREEN}✓${NC} Wine Python: $WINE_PYTHON"

# Install pip in Wine Python
echo -e "  ${CYAN}⏳${NC}  Installing pip in Wine Python..."
DISPLAY=:99 WINEPREFIX=/home/ubuntu/.wine wine "$WINE_PYTHON" -m ensurepip --upgrade 2>/dev/null

# Install MetaTrader5 in Wine Python
echo -e "  ${CYAN}⏳${NC}  Installing MetaTrader5 in Wine Python..."
DISPLAY=:99 WINEPREFIX=/home/ubuntu/.wine wine "$WINE_PYTHON" -m pip install --upgrade pip 2>/dev/null
DISPLAY=:99 WINEPREFIX=/home/ubuntu/.wine wine "$WINE_PYTHON" -m pip install MetaTrader5 httpx pydantic python-dotenv requests 2>/dev/null
echo -e "  ${GREEN}✓${NC} MetaTrader5 installed in Wine Python"

# Native Linux Python for Ollama + Genesis orchestration
python3.12 -m venv venv
source venv/bin/activate
pip install -q --upgrade pip
pip install -q httpx psutil pydantic pydantic-settings python-dotenv requests schedule ta pandas numpy
echo -e "  ${GREEN}✓${NC} Native Python dependencies installed"

# ── Step 13: Install Ollama ───────────────────────────────────────────────────
echo -e "\n${YELLOW}[13/16] Installing Ollama...${NC}"

if ! command -v ollama &>/dev/null; then
    curl -fsSL https://ollama.com/install.sh | sh
fi

# Start Ollama in background
ollama serve >/dev/null 2>&1 &
sleep 5

# Pull model
echo -e "  ${CYAN}⬇${NC}  Pulling qwen2.5:7b-instruct-q4_K_M (4.4GB)..."
ollama pull qwen2.5:7b-instruct-q4_K_M
echo -e "  ${GREEN}✓${NC} Ollama model ready"

# ── Step 14: Install Tailscale (Optional) ─────────────────────────────────────
echo -e "\n${YELLOW}[14/16] Installing Tailscale (optional)...${NC}"
if ! command -v tailscale &>/dev/null; then
    curl -fsSL https://tailscale.com/install.sh | sh || true
    echo -e "  ${CYAN}ℹ${NC}  Run 'sudo tailscale up' to connect to your tailnet"
else
    echo -e "  ${GREEN}✓${NC} Tailscale already installed"
fi

# ── Step 15: Install Aider for Development (Optional) ─────────────────────────
echo -e "\n${YELLOW}[15/16] Installing Aider for development...${NC}"
if ! command -v aider &>/dev/null; then
    source /opt/genesis/venv/bin/activate
    pip install -q aider-chat
    echo -e "  ${GREEN}✓${NC} Aider installed (use: aider --model ollama/qwen2.5:7b-instruct-q4_K_M)"
else
    echo -e "  ${GREEN}✓${NC} Aider already installed"
fi

# ── Step 16: Enable Swap (Recommended for 24GB RAM) ───────────────────────────
echo -e "\n${YELLOW}[16/17] Configuring swap...${NC}"
if [ ! -f /swapfile ]; then
    sudo fallocate -l 8G /swapfile
    sudo chmod 600 /swapfile
    sudo mkswap /swapfile
    sudo swapon /swapfile
    echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
    echo -e "  ${GREEN}✓${NC} 8GB swap created"
else
    echo -e "  ${CYAN}ℹ${NC} Swap already exists"
fi

# ── Step 17: Firewall (UFW) ───────────────────────────────────────────────────
echo -e "\n${YELLOW}[17/17] Configuring firewall...${NC}"
sudo ufw allow 22/tcp >/dev/null 2>&1 || true
sudo ufw allow 41641/udp >/dev/null 2>&1 || true  # Tailscale
sudo ufw --force enable >/dev/null 2>&1 || true
echo -e "  ${GREEN}✓${NC} UFW configured (SSH + Tailscale)"

# ── Final Summary ─────────────────────────────────────────────────────────────
echo ""
echo "─────────────────────────────────────────────────────"
echo -e "${GREEN}${BOLD}  ✓ VPS Setup Complete!${NC}"
echo "─────────────────────────────────────────────────────"
echo ""
echo -e "  ${BOLD}Installed & Configured:${NC}"
echo -e "    ${GREEN}✓${NC} Hangover Wine 11.4 (ARM64)"
echo -e "    ${GREEN}✓${NC} MetaTrader 5 (in ~/.wine)"
echo -e "    ${GREEN}✓${NC} Xvfb on :99 (systemd service)"
echo -e "    ${GREEN}✓${NC} Ollama + qwen2.5:7b-instruct-q4_K_M"
echo -e "    ${GREEN}✓${NC} Python 3.12 + venv + dependencies (native)"
echo -e "    ${GREEN}✓${NC} Wine Python 3.12 + MetaTrader5 (for MT5 bridge)"
echo -e "    ${GREEN}✓${NC} Genesis repo with local MT5 + Ollama patches"
echo -e "    ${GREEN}✓${NC} MT5 systemd service (mt5-live)"
echo -e "    ${GREEN}✓${NC} 8GB swap + UFW firewall"
echo -e "    ${GREEN}✓${NC} Aider (AI coding assistant with Ollama)"
echo ""
echo -e "  ${BOLD}${YELLOW}REQUIRED NEXT STEPS:${NC}"
echo ""
echo -e "  ${CYAN}1.${NC} Edit MT5 credentials:"
echo -e "     ${CYAN}nano ~/.wine/drive_c/windows/temp/live.ini${NC}"
echo -e "     Replace YOUR_MT5_LOGIN, YOUR_MT5_PASSWORD with your IC Markets demo credentials"
echo ""
echo -e "  ${CYAN}2.${NC} Start MT5:"
echo -e "     ${CYAN}sudo systemctl start mt5-live && sleep 15 && sudo systemctl status mt5-live${NC}"
echo ""
echo -e "  ${CYAN}3.${NC} Configure Genesis:"
echo -e "     ${CYAN}cd /opt/genesis && cp .env.example .env && nano .env${NC}"
echo -e "     Fill: TELEGRAM_BOT_TOKEN, TELEGRAM_CHAT_ID, MT5_LOGIN, MT5_PASSWORD"
echo ""
echo -e "  ${CYAN}4.${NC} Test connections:"
echo -e "     ${CYAN}cd /opt/genesis && source venv/bin/activate${NC}"
echo -e "     ${CYAN}python -c \"from services.mt5_client import get_mt5_client; print(get_mt5_client().get_account_info())\"${NC}"
echo -e "     ${CYAN}python -c \"from services.llm_client import get_llm_client; print(get_llm_client().generate('OK', max_tokens=5))\"${NC}"
echo ""
echo -e "  ${CYAN}5.${NC} Test trading (DRY RUN first):"
echo -e "     ${CYAN}python -m core.genesis_autonomous --once --dry-run${NC}"
echo -e "     ${CYAN}python -m core.genesis_autonomous --once${NC}"
echo ""
echo -e "  ${CYAN}6.${NC} Enable automation:"
echo -e "     ${CYAN}bash install.sh${NC}"
echo ""
echo -e "  ${CYAN}7.${NC} Development with Aider:"
echo -e "     ${CYAN}cd /opt/genesis && source venv/bin/activate${NC}"
echo -e "     ${CYAN}aider --model ollama/qwen2.5:7b-instruct-q4_K_M${NC}"
echo ""
echo -e "  ${BOLD}Monitor:${NC}"
echo -e "    ${CYAN}tail -f /var/log/hermes/autonomous.log${NC}"
echo -e "    ${CYAN}tail -f /var/log/hermes/trading_cycle.log${NC}"
echo ""
echo -e "  ${YELLOW}⚠  IC Markets KYC Issues?${NC}"
echo -e "    Try Pepperstone (pepperstone.com) or FP Markets (fpmarkets.com)"
echo -e "    Update live.ini and .env with new broker credentials"
echo ""