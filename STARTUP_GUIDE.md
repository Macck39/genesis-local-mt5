# GENESIS Local MT5 + Ollama — Complete Startup Guide

**Version:** 2.0 (ARM64, Zero API Cost)  
**Target:** Ubuntu 24.04 ARM64 VPS (4 vCPU, 24GB RAM)  
**Cost:** $0/month (your VPS + free local LLM + free MT5 demo)

---

## 📋 Prerequisites Checklist

Before starting, ensure you have:

- [ ] **Ubuntu 24.04 ARM64 VPS** (Oracle Always Free, Hetzner CX42, etc.) — 4 vCPU, 24GB RAM
- [ ] **SSH access** as `ubuntu` user with `sudo` privileges
- [ ] **MT5 Demo Account** from your broker (login, password, server name)
- [ ] **Telegram Bot** — Token from @BotFather, Chat ID from @userinfobot
- [ ] **Broker Symbol Suffix** — e.g., `xx` (Exness), `m` (ICMarkets), `` (Pepperstone)

---

## 🚀 Phase 1: VPS Base Setup (Run Once)

```bash
# 1. SSH into your VPS as ubuntu user
ssh ubuntu@YOUR_VPS_IP

# 2. Download and run the VPS setup script
cd /tmp
wget https://raw.githubusercontent.com/YOUR_USERNAME/genesis-local-mt5/main/vps-setup.sh
chmod +x vps-setup.sh
bash vps-setup.sh
```

**What this installs (takes 10-15 minutes):**
- Hangover Wine 11.4 (ARM64-native Wine fork)
- MetaTrader 5 terminal in Wine prefix
- Ollama + `qwen2.5:7b-instruct-q4_K_M` model (4.4GB)
- Python 3.12 + virtual environment
- Xvfb + systemd services for 24/7 headless MT5
- Tailscale for secure remote access

**After script completes:**
```bash
# 3. Edit MT5 credentials
nano ~/.wine/drive_c/windows/temp/live.ini
# Fill in: Login, Password, Server from your broker

# 4. Start MT5 headless
sudo systemctl start mt5-live

# 5. Verify MT5 is running
sudo systemctl status mt5-live
# Should show: Active: active (running)
```

---

## 🤖 Phase 2: Genesis Bot Installation

```bash
# 1. Clone the patched Genesis repo
cd /opt
sudo git clone https://github.com/YOUR_USERNAME/genesis-local-mt5.git genesis
sudo chown -R ubuntu:ubuntu genesis
cd genesis

# 2. Run the install script
bash install.sh
```

**Interactive prompts:**
- Telegram Bot Token
- Telegram Chat ID

**What this configures:**
- Python venv at `/opt/genesis/venv`
- `.env` file with your credentials
- Systemd cron jobs (5-min engine, hourly LLM, daily report)
- CLI shortcuts: `genesis-scan`, `ares`, `apollo`, `athena`, `artemis`, `zeus`
- Log directory `/var/log/hermes`

---

## ⚙️ Phase 3: Configuration Files

### 1. Main Config: `/opt/genesis/.env`

```bash
# Critical settings to verify:
MT5_PATH=/home/ubuntu/.wine/drive_c/Program Files/MetaTrader 5/terminal64.exe
BOT_MAGIC=123456
SYMBOL_SUFFIX=xx          # Match your broker!
BOT_MODE=demo             # Start with demo!

OLLAMA_URL=http://localhost:11434
OLLAMA_MODEL=qwen2.5:7b-instruct-q4_K_M

TELEGRAM_BOT_TOKEN=your_token
TELEGRAM_CHAT_ID=your_chat_id

RISK_PER_TRADE_PCT=0.02
MAX_DAILY_DD_PCT=0.05
MAX_POSITIONS=4
```

### 2. MT5 Login: `~/.wine/drive_c/windows/temp/live.ini`

```ini
[Common]
Login=12345678
Password=your_mt5_password
Server=Exness-MT5Trial6
EnableAlgoTrading=1
EnableDllImports=0
```

### 3. Strategy Configs: `/opt/genesis/configs/`

Each strategy has a YAML config. Key files:
- `ares_config.yaml` — M1 Bollinger + RSI Mean Reversion
- `apollo_config.yaml` — M5 EMA 9/21 Crossover Trend
- `athena_config.yaml` — M5 Multi-TF BB + RSI Ranging
- `artemis_config.yaml` — H1 Ichimoku Kumo Breakout
- `zeus_config.yaml` — M5 ICT Smart Money (Liquidity/FVG/OB)
- `hephaestus_config.yaml` — Grid/Martingale (DISABLED by default)

**Edit risk per strategy:**
```yaml
# Example: ares_config.yaml
risk_percent: 0.02        # 2% per trade
max_positions: 1          # One position per strategy
symbols: ["EURUSDxx", "GBPUSDxx"]
```

---

## ▶️ Phase 4: Start & Verify

```bash
# 1. Ensure MT5 is running
sudo systemctl start mt5-live
sudo systemctl status mt5-live

# 2. Wait 30 seconds for MT5 to fully initialize
sleep 30

# 3. Test MT5 connection
/opt/genesis/venv/bin/python3 -c "
from services.mt5_client import get_mt5_client
mt5 = get_mt5_client()
acc = mt5.get_account_info()
print(f'Connected: {acc.get(\"login\")} @ {acc.get(\"server\")}')
print(f'Balance: {acc.get(\"balance\")} {acc.get(\"currency\")}')
"

# 4. Test strategy scan
genesis-scan EURUSDxx

# 5. Watch live logs (in separate terminals)
tail -f /var/log/hermes/autonomous.log      # 5-min strategy engine
tail -f /var/log/hermes/trading_cycle.log   # Hourly LLM macro
tail -f /var/log/hermes/heartbeat.log       # Health checks
```

**Expected output from `genesis-scan`:**
```
=== GENESIS FULL SCAN: EURUSDxx ===

--- ARES ---
  Action: wait — Ranging market, no clear signal

--- APOLLO ---
  Action: wait — Trend not established

--- ATHENA ---
  Action: trade | Buy | R:R 2.1

--- ARTEMIS ---
  Action: wait — H1 structure unclear

--- ZEUS ---
  Action: trade | Sell | R:R 1.8
```

---

## 📊 Phase 5: Monitoring & Operations

### Daily Monitoring
```bash
# Check positions
/opt/genesis/venv/bin/python3 -c "
from services.mt5_client import get_mt5_client
mt5 = get_mt5_client()
pos = mt5.get_positions(magic=123456)
for p in pos:
    print(f'{p[\"symbol\"]} {p[\"type\"]} {p[\"volume\"]}lot P&L: {p[\"profit\"]:.2f}')
"

# Check account
/opt/genesis/venv/bin/python3 -c "
from services.mt5_client import get_mt5_client
mt5 = get_mt5_client()
acc = mt5.get_account_info()
print(f'Balance: {acc[\"balance\"]:.2f} | Equity: {acc[\"equity\"]:.2f} | DD: {(1-acc[\"equity\"]/acc[\"balance\"])*100:.1f}%')
"
```

### Weekly Tasks
```bash
# 1. Review performance
cat /var/log/hermes/daily_report.log | tail -20

# 2. Check Ollama model
ollama list

# 3. Update Genesis (if new patches)
cd /opt/genesis && git pull && bash install.sh

# 4. Check disk space
df -h /opt/genesis
df -h /var/log/hermes
```

### MT5 Management
```bash
# Restart MT5 (e.g., after config change)
sudo systemctl restart mt5-live

# Stop MT5 (e.g., for backtest)
sudo systemctl stop mt5-live

# View MT5 logs (via Wine)
tail -f ~/.wine/drive_c/users/ubuntu/Application\ Data/MetaQuotes/Terminal/*/logs/*.log
```

### Cron Job Control
```bash
# View installed cron jobs
crontab -l

# Disable all Genesis cron jobs temporarily
crontab -l | grep -v genesis | crontab -

# Re-enable (re-run install.sh step 9)
cd /opt/genesis && bash -c 'source install.sh 2>&1 | grep -A 20 "Installing cron jobs"'
```

---

## 🔧 Troubleshooting

### MT5 Won't Start
```bash
# Check Xvfb
sudo systemctl status xvfb-mt5

# Check Wine prefix
file ~/.wine/drive_c/windows/system32/kernel32.dll
# Must show: PE32+ executable (DLL) Aarch64

# Recreate prefix if corrupted
rm -rf ~/.wine
DISPLAY=:10.0 WINEPREFIX=/home/ubuntu/.wine WINEARCH=win64 wine wineboot --init
```

### "MT5 not initialized" Errors
```bash
# Verify MT5_PATH in .env
grep MT5_PATH /opt/genesis/.env

# Test MT5 manually
DISPLAY=:99 WINEPREFIX=/home/ubuntu/.wine wine "/home/ubuntu/.wine/drive_c/Program Files/MetaTrader 5/terminal64.exe" /portable
```

### Ollama Model Issues
```bash
# Check Ollama status
systemctl status ollama

# List models
ollama list

# Pull different model
ollama pull llama3.1:8b-instruct-q4_K_M

# Update .env with new model
sed -i 's/OLLAMA_MODEL=.*/OLLAMA_MODEL=llama3.1:8b-instruct-q4_K_M/' /opt/genesis/.env
```

### Telegram Not Working
```bash
# Test bot token
curl "https://api.telegram.org/bot<YOUR_TOKEN>/getMe"

# Test chat ID
curl "https://api.telegram.org/bot<YOUR_TOKEN>/getUpdates"

# Check .env
grep TELEGRAM /opt/genesis/.env
```

### High Memory Usage
```bash
# Check memory
free -h

# Limit Ollama context (edit .env)
OLLAMA_NUM_CTX=4096  # Reduce from 8192

# Restart cron jobs to pick up new env
crontab -l | crontab -
```

---

## 📈 Going Live Checklist

**Only after 4+ weeks demo with 200+ trades:**

- [ ] Win rate > 45% (if RR > 1.5) or > 55% (if RR ~1:1)
- [ ] Profit factor > 1.3
- [ ] Max drawdown < 8%
- [ ] Avg slippage < 0.5 pips
- [ ] No "missed fill" errors
- [ ] Telegram alerts arriving reliably
- [ ] Log rotation working (check `/var/log/hermes` size)

**To switch to live:**
```bash
# 1. Edit .env
sed -i 's/BOT_MODE=demo/BOT_MODE=live/' /opt/genesis/.env

# 2. Update live.ini with LIVE account credentials
nano ~/.wine/drive_c/windows/temp/live.ini

# 3. Restart MT5 with new account
sudo systemctl restart mt5-live

# 4. Verify account type
/opt/genesis/venv/bin/python3 -c "
from services.mt5_client import get_mt5_client
mt5 = get_mt5_client()
acc = mt5.get_account_info()
print(f'Account: {acc[\"login\"]} | Trade Mode: {acc[\"trade_mode\"]}')
"
```

---

## 📁 File Locations Summary

| Component | Path |
|-----------|------|
| Genesis Root | `/opt/genesis` |
| Python Venv | `/opt/genesis/venv` |
| Config (.env) | `/opt/genesis/.env` |
| Strategy Configs | `/opt/genesis/configs/` |
| Logs | `/var/log/hermes/` |
| MT5 Wine Prefix | `~/.wine` |
| MT5 Terminal | `~/.wine/drive_c/Program Files/MetaTrader 5/terminal64.exe` |
| MT5 live.ini | `~/.wine/drive_c/windows/temp/live.ini` |
| Ollama Models | `~/.ollama/models/` |
| Systemd Services | `/etc/systemd/system/xvfb-mt5.service`, `/etc/systemd/system/mt5-live.service` |
| Cron Jobs | `crontab -l` |

---

## 🆘 Emergency Procedures

### MT5 Frozen / Not Responding
```bash
sudo systemctl stop mt5-live
sleep 5
sudo systemctl start mt5-live
```

### VPS Reboot Recovery
```bash
# All services auto-start on boot via systemd
# Verify after reboot:
sudo systemctl status xvfb-mt5 mt5-live
crontab -l | grep genesis
```

### Account Blowup Protection
```bash
# Hard kill switch — stops all trading
crontab -l | grep -v genesis | crontab -
sudo systemctl stop mt5-live
# Manually close positions in MT5 if needed
```

---

## 📞 Support Resources

- **Genesis Original Repo:** https://github.com/api2trade/Genesis-Metatrader-Automatic-AI-Trading-System
- **Hangover Wine:** https://github.com/AndreRH/hangover
- **Ollama Models:** https://ollama.com/library
- **MT5 Python Docs:** https://www.mql5.com/en/docs/integration/python
- **API2TRADE (original bridge):** https://app.api2trade.com

---

*This guide covers the patched Genesis version with local MT5 + Ollama. Zero external API costs. Full autonomy on your hardware.*