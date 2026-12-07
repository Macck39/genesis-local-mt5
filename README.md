# GENESIS Local MT5 + Ollama

> **Autonomous Forex Trading System — Zero API Costs, ARM64 Native, Fully Local**

A patched version of [Genesis](https://github.com/api2trade/Genesis-Metatrader-Automatic-AI-Trading-System) that runs **entirely on your own hardware** with:
- **Local MT5** via Hangover Wine 11.4 (no €12/mo API2TRADE bridge)
- **Local LLM** via Ollama (no OpenAI/Anthropic API costs)
- **ARM64 Native** — Runs on Oracle/Hetzner ARM64 VPS (4 vCPU, 24GB RAM)
- **Zero Monthly Cost** — Only your VPS (~€4–8/mo)

---

## 🏗️ Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                    YOUR ARM64 VPS (Ubuntu 24.04)               │
├─────────────────────────────────────────────────────────────────┤
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────────────┐  │
│  │  Hangover    │  │   Ollama     │  │   Genesis Bot        │  │
│  │  Wine 11.4   │  │  qwen2.5:7b  │  │  ┌────────────────┐  │  │
│  │  ┌────────┐  │  │  (local LLM) │  │  │ genesis_       │  │  │
│  │  │ MT5    │  │  └──────────────┘  │  │ autonomous.py  │  │  │
│  │  │ Term.  │  │                    │  │ (5-min cycle)  │  │  │
│  │  └────────┘  │                    │  └────────────────┘  │  │
│  └──────────────┘                    │  ┌────────────────┐  │  │
│         │                             │  │ trading_       │  │  │
│    Xvfb :99                           │  │ cycle.py       │  │  │
│    (virtual display)                  │  │ (hourly LLM)   │  │  │
│         │                             │  └────────────────┘  │  │
│    systemd                            │  ┌────────────────┐  │  │
│    (auto-restart)                     │  │ mt5_client.py  │  │  │
│                                       │  │ (local MT5 API)│  │  │
│                                       │  └────────────────┘  │  │
│                                       └──────────────────────┘  │
│                    ▲                     ▲                       │
│                    │                     │                       │
│         ┌──────────┴──────────┐  ┌──────┴──────┐               │
│         │  Telegram Bot       │  │  Cron Jobs  │               │
│         │  (async alerts)     │  │  (5m/1h/24h)│               │
│         └─────────────────────┘  └─────────────┘               │
└─────────────────────────────────────────────────────────────────┘
```

---

## 🚀 Quick Start

### Prerequisites
- Ubuntu 24.04 ARM64 VPS (4 vCPU, 24GB RAM recommended)
- SSH access as `ubuntu` user with `sudo`
- MT5 Demo Account (login, password, server)
- Telegram Bot Token + Chat ID

### One-Command Install
```bash
# 1. VPS Base Setup (run once)
bash <(curl -fsSL https://raw.githubusercontent.com/YOUR_USERNAME/genesis-local-mt5/main/vps-setup.sh)

# 2. Edit MT5 credentials
nano ~/.wine/drive_c/windows/temp/live.ini

# 3. Start MT5
sudo systemctl start mt5-live

# 4. Install Genesis Bot
cd /opt/genesis && bash install.sh

# 5. Verify
genesis-scan EURUSDxx
tail -f /var/log/hermes/autonomous.log
```

---

## 💰 Cost Comparison

| Component | Original Genesis | This Fork |
|-----------|-----------------|-----------|
| VPS | €15–30/mo (Windows) | **€4–8/mo (Linux ARM64)** |
| MT5 Bridge | €12/mo (API2TRADE) | **$0 (Local Wine)** |
| LLM | $0.20–0.50/day (OpenAI) | **$0 (Local Ollama)** |
| **Total/Month** | **€30–50+** | **€4–8** |

---

## 📊 Strategies (6 Parallel)

| Strategy | Timeframe | Style | Symbols |
|----------|-----------|-------|---------|
| **ARES** | M1 | Bollinger + RSI Mean Reversion | EURUSD, GBPUSD |
| **APOLLO** | M5 | EMA 9/21 Crossover Trend | EURUSD, GBPUSD, XAUUSD |
| **ATHENA** | M5 | Multi-TF BB + RSI Ranging | EURUSD, GBPUSD |
| **ARTEMIS** | H1 | Ichimoku Kumo Breakout | EURUSD, GBPUSD, GBPJPY |
| **ZEUS** | M5 | ICT Smart Money (Liquidity/FVG/OB) | EURUSD, GBPUSD, XAUUSD |
| **HEPHAESTUS** | — | Grid/Martingale | Any (DISABLED by default) |

---

## ⚙️ Configuration

### Main Config: `/opt/genesis/.env`
```bash
# MT5
MT5_PATH=/home/ubuntu/.wine/drive_c/Program Files/MetaTrader 5/terminal64.exe
BOT_MAGIC=123456
SYMBOL_SUFFIX=xx          # Your broker's suffix
BOT_MODE=demo             # demo or live

# LLM (Ollama)
OLLAMA_URL=http://localhost:11434
OLLAMA_MODEL=qwen2.5:7b-instruct-q4_K_M

# Telegram
TELEGRAM_BOT_TOKEN=your_token
TELEGRAM_CHAT_ID=your_chat_id

# Risk
RISK_PER_TRADE_PCT=0.02
MAX_DAILY_DD_PCT=0.05
MAX_POSITIONS=4
```

### MT5 Login: `~/.wine/drive_c/windows/temp/live.ini`
```ini
[Common]
Login=YOUR_MT5_LOGIN
Password=YOUR_MT5_PASSWORD
Server=YOUR_BROKER_SERVER
EnableAlgoTrading=1
EnableDllImports=0
```

---

## 📁 Key Files

| File | Purpose |
|------|---------|
| `vps-setup.sh` | Complete VPS preparation (Wine, MT5, Ollama, systemd) |
| `install.sh` | Genesis bot installation (venv, cron, CLI shortcuts) |
| `STARTUP_GUIDE.md` | Complete step-by-step guide |
| `services/mt5_client.py` | Local MT5 Python client (replaces API2TRADE) |
| `services/llm_client.py` | Ollama client with JSON schema support |
| `core/genesis_autonomous.py` | 5-min strategy execution engine |
| `core/trading_cycle.py` | Hourly LLM macro analysis + execution |
| `configs/*.yaml` | Per-strategy configuration |

---

## 🔧 CLI Shortcuts

```bash
genesis-scan EURUSDxx    # Scan all strategies for symbol
ares analyze EURUSDxx    # Single strategy analysis
apollo analyze GBPUSDxx
athena analyze EURUSDxx
artemis analyze GBPJPYxx
zeus analyze XAUUSDxx
hephaestus tick          # Grid manager tick
```

---

## 📈 Monitoring

```bash
# Live logs
tail -f /var/log/hermes/autonomous.log      # 5-min engine
tail -f /var/log/hermes/trading_cycle.log   # Hourly LLM
tail -f /var/log/hermes/daily_report.log    # Daily summary
tail -f /var/log/hermes/heartbeat.log       # Health checks

# MT5 status
sudo systemctl status mt5-live

# Ollama
ollama list
```

---

## ⚠️ Risk Management (Hard-Coded)

- **Max 2% risk per trade** (configurable)
- **Max 5% daily drawdown** — auto-halt
- **Max 4 concurrent positions**
- **Spread filter** — skip if > 1.5x 20-bar average
- **News blackout** — 15 min before/after high-impact events
- **Session filter** — only trade active sessions
- **Magic number isolation** — only manages own positions

---

## 🛡️ Safety Features

- **Demo mode default** — Must explicitly enable live
- **Account verification** — Pauses on account switch
- **Partial fill detection** — Alerts on volume mismatch
- **Emergency close retry** — 5-min retry loop if MT5 drops
- **Audit trail** — JSONL journal of every trade
- **Async Telegram** — Never blocks execution

---

## 📚 Documentation

- [Complete Startup Guide](STARTUP_GUIDE.md)
- [Original Genesis Repo](https://github.com/api2trade/Genesis-Metatrader-Automatic-AI-Trading-System)
- [Hangover Wine](https://github.com/AndreRH/hangover)
- [Ollama Models](https://ollama.com/library)

---

## 🤝 Contributing

This is a personal fork for zero-cost autonomous trading. The patches are:

1. **`services/mt5_client.py`** — Local MT5 via MetaTrader5 Python package
2. **`services/llm_client.py`** — Ollama local LLM with JSON schema
3. **`core/genesis_autonomous.py`** — Patched for local MT5 client
4. **`core/trading_cycle.py`** — Patched for local MT5 + Ollama
5. **`vps-setup.sh`** — Complete ARM64 VPS automation
6. **`install.sh`** — Genesis bot deployment automation

---

## ⚖️ License

GPL v3 — Same as original Genesis.  
**Trading forex/CFDs carries substantial risk of loss. Past performance does not guarantee future results. Always validate on demo accounts before risking real capital.**