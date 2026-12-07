#!/usr/bin/env python3
"""
GENESIS Autonomous Strategy Execution Engine — Local MT5 Version
Runs every 5 minutes via cron. Scans all strategies, executes signals, manages risk.
Uses local MT5 terminal via MetaTrader5 Python package (no API2TRADE needed).
"""
import json
import subprocess
import logging
import os
from datetime import datetime, timezone
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor, as_completed
from dotenv import load_dotenv

# Load .env from project root
load_dotenv(Path(__file__).parent.parent / ".env")

# ─── Config ────────────────────────────────────────────────────────────────────
PY        = os.getenv("PYTHON_PATH", "/opt/genesis/venv/bin/python3")
AGENT     = os.getenv("AGENT_PATH", "/opt/genesis")
TOKEN     = os.getenv("TELEGRAM_BOT_TOKEN", "")
CHAT      = os.getenv("TELEGRAM_CHAT_ID", "")
LOG       = Path(os.getenv("LOG_DIR", "/var/log/hermes")) / "autonomous.log"
SNAP      = Path(os.getenv("LOG_DIR", "/var/log/hermes")) / "position_snapshot.json"

MAX_TOTAL_POSITIONS = int(os.getenv("MAX_POSITIONS", "4"))
MAX_PER_STRATEGY    = 1

# Ensure log directory exists
LOG.parent.mkdir(parents=True, exist_ok=True)

logging.basicConfig(
    filename=str(LOG), level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)
log = logging.getLogger("genesis")

# ─── Import Local MT5 Client ──────────────────────────────────────────────────
import sys
sys.path.insert(0, str(Path(__file__).parent.parent / "services"))
from mt5_client import get_mt5_client

mt5 = get_mt5_client()

# ─── Strategies: (name, short, symbols_to_scan) ───────────────────────────────
# Symbols use broker-specific suffix (e.g., "xx" for Exness, "m" for others)
# Configure via SYMBOL_SUFFIX env var
SUFFIX = os.getenv("SYMBOL_SUFFIX", "xx")

STRATEGIES = [
    ("ARES",      "ares",      [f"EURUSD{SUFFIX}", f"GBPUSD{SUFFIX}"]),
    ("APOLLO",    "apollo",    [f"EURUSD{SUFFIX}", f"GBPUSD{SUFFIX}", f"XAUUSD{SUFFIX}"]),
    ("ATHENA",    "athena",    [f"EURUSD{SUFFIX}", f"GBPUSD{SUFFIX}"]),
    ("ARTEMIS",   "artemis",   [f"EURUSD{SUFFIX}", f"GBPUSD{SUFFIX}", f"GBPJPY{SUFFIX}"]),
    ("ZEUS",      "zeus",      [f"EURUSD{SUFFIX}", f"GBPUSD{SUFFIX}", f"XAUUSD{SUFFIX}"]),
]

def tg(msg: str):
    """Send Telegram message (fire-and-forget, never blocks trading)."""
    if not TOKEN or not CHAT:
        return
    try:
        import requests
        requests.post(
            f"https://api.telegram.org/bot{TOKEN}/sendMessage",
            json={"chat_id": CHAT, "text": msg, "parse_mode": "Markdown"},
            timeout=10
        )
    except Exception as e:
        log.warning(f"Telegram failed: {e}")

def run_tool(tool: str, cmd: str, sym: str = "") -> dict:
    """Run a strategy tool as subprocess. Path: strategies/{tool}/{tool}_tool.py"""
    tool_path = f"{AGENT}/strategies/{tool}/{tool}_tool.py"
    args = [PY, tool_path, cmd]
    if sym:
        args.append(sym)
    try:
        r = subprocess.run(args, capture_output=True, text=True, timeout=50,
                           cwd=f"{AGENT}/strategies/{tool}")
        out = r.stdout.strip()
        return json.loads(out) if out else {"error": r.stderr.strip()[:120]}
    except Exception as e:
        return {"error": str(e)[:80]}

def pip_val(sym: str) -> float:
    """Pip value for symbol."""
    if "JPY" in sym:
        return 0.01
    if "XAU" in sym or "XAG" in sym:
        return 0.1
    return 0.0001

def already_has_position(open_pos: list, strategy_tag: str) -> bool:
    """Check if a strategy already has an open position (by comment tag)."""
    return any(strategy_tag.lower() in str(p.get("comment", "")).lower() for p in open_pos)

def execute_signal(tool: str, sym: str, result: dict, open_pos: list, balance: float) -> bool:
    """Execute a trade signal with risk validation via local MT5."""
    direction = result.get("direction", "")
    sl = result.get("stop_loss")
    tp = result.get("take_profit")
    vol = result.get("volume", 0.1)

    if not all([direction, sl is not None, tp is not None, vol]):
        log.warning(f"{tool}/{sym}: Signal missing fields: {result}")
        return False

    # Risk check: SL distance reasonable?
    tick = mt5.get_symbol_tick(sym)
    if not tick:
        log.warning(f"{tool}/{sym}: Cannot get quote")
        return False

    price = float(tick.get("ask" if direction.lower() == "buy" else "bid", 0))
    if price <= 0:
        log.warning(f"{tool}/{sym}: Invalid price")
        return False

    pip = pip_val(sym)
    sl_pips = abs(price - float(sl)) / pip
    if sl_pips > 150:
        log.warning(f"{tool}/{sym}: SL too wide ({sl_pips:.0f} pips), skipping")
        return False
    if sl_pips < 3:
        log.warning(f"{tool}/{sym}: SL too tight ({sl_pips:.0f} pips), skipping")
        return False

    # Calculate lot size from risk if not provided
    if vol <= 0:
        acc = mt5.get_account_info()
        risk_pct = float(os.getenv("RISK_PER_TRADE_PCT", "0.02"))
        risk_eur = acc.get("balance", 0) * risk_pct
        vol = mt5.calculate_lot_from_risk(sym, price, float(sl), risk_eur)
        if vol <= 0:
            log.warning(f"{tool}/{sym}: Could not calculate volume")
            return False
        log.info(f"{tool}/{sym}: Calculated volume={vol:.2f} from risk €{risk_eur:.2f}")

    # Execute via local MT5
    order = mt5.send_order(
        symbol=sym,
        side=direction.lower(),
        volume=vol,
        price=price,
        sl=float(sl),
        tp=float(tp),
        comment=f"{tool.upper()}-v1"
    )

    ticket = order.get("deal") or order.get("order")
    retcode = order.get("retcode", -1)

    if retcode == 0 or retcode == 10009:  # TRADE_RETCODE_DONE
        rr = result.get("rr_ratio", "?")
        msg = (
            f"🟢 *TRADE OPENED*\n"
            f"Strategy: {tool.upper()}\n"
            f"{sym} {direction} {vol:.2f}lot\n"
            f"Entry: {price:.5f} | SL: {sl} | TP: {tp}\n"
            f"R:R = {rr} | SL = {sl_pips:.0f}pips\n"
            f"Balance: €{balance:,.2f}"
        )
        tg(msg)
        log.info(f"OPENED: {tool}/{sym} {direction} {vol:.2f}lot ticket={ticket} SL={sl} TP={tp}")
        return True
    else:
        err = order.get("retcode_name", str(order))[:100]
        log.error(f"Order failed {tool}/{sym}: retcode={retcode} ({err})")
        tg(f"🔴 *ORDER FAILED* {tool}/{sym}: {err}")
        return False

def scan_and_execute():
    now = datetime.now(timezone.utc)
    log.info(f"=== Autonomous cycle {now.strftime('%Y-%m-%d %H:%M')} UTC ===")

    # Account state via local MT5
    acc = mt5.get_account_info()
    if not acc:
        log.error("Failed to get account info from MT5")
        tg("🚨 *GENESIS*: MT5 account info failed")
        return

    balance = float(acc.get("balance", 0))
    equity  = float(acc.get("equity", 0))
    open_pos = mt5.get_positions(magic=int(os.getenv("BOT_MAGIC", "123456")))
    n_open = len(open_pos)

    log.info(f"Balance=€{balance:.2f} Equity=€{equity:.2f} OpenPositions={n_open}")

    if n_open >= MAX_TOTAL_POSITIONS:
        log.info(f"Max positions reached ({n_open}/{MAX_TOTAL_POSITIONS}). Skipping scans.")
        return

    # Position snapshot for trade-monitor (detect closes)
    curr_snap = {str(p.get("ticket")): p for p in open_pos}
    prev_snap = {}
    if SNAP.exists():
        try:
            prev_snap = json.loads(SNAP.read_text())
        except Exception:
            pass

    # Detect closed positions and notify
    for ticket, p in prev_snap.items():
        if ticket not in curr_snap:
            # Try to get P&L from history
            import time
            from datetime import timedelta
            to_ts = int(time.time())
            from_ts = to_ts - 86400  # last 24h
            hist = mt5.get_history_deals(from_ts, to_ts)
            pnl = None
            if isinstance(hist, list):
                for h in reversed(hist):
                    if str(h.get("ticket")) == ticket:
                        pnl = float(h.get("profit", 0))
                        break
            icon = "🟢" if (pnl or 0) >= 0 else "🔴"
            tg(f"{icon} *TRADE CLOSED*\n"
               f"{p.get('symbol')} {p.get('type','').upper()} "
               f"{p.get('volume')}lot [{p.get('comment')}]\n"
               f"Result: €{pnl:+.2f}" if pnl is not None else "Result: see MT5")
            log.info(f"CLOSED: ticket={ticket} {p.get('symbol')} pnl={pnl}")

    SNAP.parent.mkdir(parents=True, exist_ok=True)
    SNAP.write_text(json.dumps(curr_snap))

    # Slots available
    slots = MAX_TOTAL_POSITIONS - n_open
    log.info(f"Available slots: {slots}")

    # Parallel scans
    scan_tasks = []
    for strat_name, tool, symbols in STRATEGIES:
        if already_has_position(open_pos, strat_name):
            log.info(f"{strat_name}: position already open, skipping scan")
            continue
        for sym in symbols:
            scan_tasks.append((strat_name, tool, sym))

    if not scan_tasks:
        log.info("No scan tasks — all strategies have open positions")
        return

    results = {}
    with ThreadPoolExecutor(max_workers=8) as ex:
        futures = {ex.submit(run_tool, tool, "analyze", sym): (strat, sym)
                   for strat, tool, sym in scan_tasks}
        for fut in as_completed(futures, timeout=60):
            strat, sym = futures[fut]
            try:
                r = fut.result(timeout=1)
                key = f"{strat}/{sym}"
                results[key] = r
                action = r.get("action", "?")
                reason = r.get("reason", "")[:70]
                log.info(f"  {key}: {action} | {reason}")
            except Exception as e:
                log.warning(f"  Scan error: {e}")

    # Find signals
    signals = [(k, v) for k, v in results.items() if v.get("action") == "trade"]
    log.info(f"Signals found: {len(signals)}")

    # Execute best signals (up to available slots)
    executed = 0
    for key, result in signals:
        if executed >= slots:
            break
        strat_name, sym = key.split("/", 1)
        tool = strat_name.lower()

        # Double-check position not opened by another signal in this cycle
        if already_has_position(open_pos, strat_name):
            continue

        log.info(f"Executing: {key} {result.get('direction')}")
        success = execute_signal(tool, sym, result, open_pos, balance)
        if success:
            executed += 1
            # Refresh positions so next iteration sees the new position
            open_pos = mt5.get_positions(magic=int(os.getenv("BOT_MAGIC", "123456")))

    if executed == 0 and not signals:
        log.info("No signals this cycle — all strategies waiting")

    # Run Hephaestus grid tick
    heph_r = run_tool("hephaestus", "tick")
    log.info(f"Hephaestus tick: {str(heph_r)[:80]}")

    log.info(f"=== Cycle complete. Executed {executed} trade(s) ===")

if __name__ == "__main__":
    try:
        scan_and_execute()
    except Exception as e:
        log.error(f"CRASH: {e}", exc_info=True)
        tg(f"🚨 *GENESIS AUTONOMOUS CRASH*: {str(e)[:200]}")