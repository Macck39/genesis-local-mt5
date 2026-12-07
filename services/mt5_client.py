#!/usr/bin/env python3
"""
Local MT5 Client — Replaces API2TRADE REST calls with direct MetaTrader5 Python package.
Works on Linux ARM64 via Hangover Wine + MT5 terminal.
"""
import os
import logging
from pathlib import Path
from typing import Dict, List, Optional, Any

log = logging.getLogger("genesis.mt5")


class LocalMT5Client:
    """Direct MT5 terminal communication via MetaTrader5 Python package."""

    def __init__(self):
        self.initialized = False
        self.mt5_path = os.getenv("MT5_PATH")
        self.magic = int(os.getenv("BOT_MAGIC", "123456"))

        # Import here so module loads even without MT5 installed
        try:
            import MetaTrader5 as mt5
            self.mt5 = mt5
        except ImportError:
            self.mt5 = None
            log.warning("MetaTrader5 package not installed. Run: pip install MetaTrader5")

    def initialize(self) -> bool:
        """Initialize connection to MT5 terminal."""
        if self.initialized:
            return True

        if self.mt5 is None:
            log.error("MetaTrader5 package not available")
            return False

        if not self.mt5_path:
            log.error("MT5_PATH not set in environment")
            return False

        # Initialize with explicit path to terminal64.exe
        if not self.mt5.initialize(path=self.mt5_path):
            err = self.mt5.last_error()
            log.error(f"MT5 initialize failed: {err}")
            return False

        # Verify we're connected to an account
        account = self.mt5.account_info()
        if account is None:
            log.error("MT5 initialized but no account logged in")
            return False

        log.info(f"MT5 connected: login={account.login}, server={account.server}, balance={account.balance}")
        self.initialized = True
        return True

    def _ensure_init(self) -> bool:
        """Ensure MT5 is initialized, attempt re-init if needed."""
        if not self.initialized:
            return self.initialize()
        # Quick health check
        try:
            if self.mt5.account_info() is None:
                self.initialized = False
                return self.initialize()
        except Exception:
            self.initialized = False
            return self.initialize()
        return True

    # ─── Account & Info ──────────────────────────────────────────────────────

    def get_account_info(self) -> Dict[str, Any]:
        """Get account summary (balance, equity, margin, etc.)."""
        if not self._ensure_init():
            return {}

        info = self.mt5.account_info()
        if info is None:
            log.error(f"account_info failed: {self.mt5.last_error()}")
            return {}

        return {
            "login": info.login,
            "balance": float(info.balance),
            "equity": float(info.equity),
            "margin": float(info.margin),
            "margin_free": float(info.margin_free),
            "margin_level": float(info.margin_level) if info.margin_level > 0 else 0.0,
            "profit": float(info.profit),
            "currency": info.currency,
            "leverage": info.leverage,
            "server": info.server,
            "name": info.name,
        }

    def get_symbol_info(self, symbol: str) -> Optional[Dict[str, Any]]:
        """Get symbol specification (digits, point, spread, etc.)."""
        if not self._ensure_init():
            return None

        info = self.mt5.symbol_info(symbol)
        if info is None:
            return None

        return {
            "name": info.name,
            "digits": info.digits,
            "point": info.point,
            "spread": info.spread,
            "trade_mode": info.trade_mode,
            "min_lot": info.volume_min,
            "max_lot": info.volume_max,
            "lot_step": info.volume_step,
            "swap_long": info.swap_long,
            "swap_short": info.swap_short,
        }

    def get_symbol_tick(self, symbol: str) -> Optional[Dict[str, Any]]:
        """Get current bid/ask tick."""
        if not self._ensure_init():
            return None

        tick = self.mt5.symbol_info_tick(symbol)
        if tick is None:
            return None

        return {
            "symbol": symbol,
            "bid": float(tick.bid),
            "ask": float(tick.ask),
            "last": float(tick.last),
            "volume": tick.volume,
            "time": tick.time,
            "time_msc": tick.time_msc,
        }

    def get_rates(self, symbol: str, timeframe: str, count: int) -> List[Dict[str, Any]]:
        """Get historical rates (candles)."""
        if not self._ensure_init():
            return []

        tf_map = {
            "M1": self.mt5.TIMEFRAME_M1,
            "M5": self.mt5.TIMEFRAME_M5,
            "M15": self.mt5.TIMEFRAME_M15,
            "M30": self.mt5.TIMEFRAME_M30,
            "H1": self.mt5.TIMEFRAME_H1,
            "H4": self.mt5.TIMEFRAME_H4,
            "D1": self.mt5.TIMEFRAME_D1,
            "W1": self.mt5.TIMEFRAME_W1,
            "MN1": self.mt5.TIMEFRAME_MN1,
        }

        mtf = tf_map.get(timeframe.upper())
        if mtf is None:
            log.error(f"Unknown timeframe: {timeframe}")
            return []

        rates = self.mt5.copy_rates_from_pos(symbol, mtf, 0, count)
        if rates is None or len(rates) == 0:
            log.warning(f"No rates for {symbol} {timeframe} count={count}: {self.mt5.last_error()}")
            return []

        # Convert numpy structured array to list of dicts
        result = []
        for r in rates:
            result.append({
                "time": int(r[0]),
                "open": float(r[1]),
                "high": float(r[2]),
                "low": float(r[3]),
                "close": float(r[4]),
                "tick_volume": int(r[5]),
                "spread": int(r[6]),
                "real_volume": int(r[7]),
            })
        return result

    # ─── Positions & Orders ──────────────────────────────────────────────────

    def get_positions(self, magic: Optional[int] = None) -> List[Dict[str, Any]]:
        """Get open positions, optionally filtered by magic number."""
        if not self._ensure_init():
            return []

        positions = self.mt5.positions_get()
        if positions is None:
            return []

        result = []
        for p in positions:
            if magic is not None and p.magic != magic:
                continue
            result.append({
                "ticket": p.ticket,
                "symbol": p.symbol,
                "type": "buy" if p.type == self.mt5.POSITION_TYPE_BUY else "sell",
                "volume": float(p.volume),
                "price_open": float(p.price_open),
                "sl": float(p.sl) if p.sl > 0 else 0.0,
                "tp": float(p.tp) if p.tp > 0 else 0.0,
                "price_current": float(p.price_current),
                "profit": float(p.profit),
                "swap": float(p.swap),
                "commission": float(p.commission),
                "magic": p.magic,
                "comment": p.comment,
                "time": p.time,
                "time_msc": p.time_msc,
            })
        return result

    def get_orders(self, magic: Optional[int] = None) -> List[Dict[str, Any]]:
        """Get pending orders."""
        if not self._ensure_init():
            return []

        orders = self.mt5.orders_get()
        if orders is None:
            return []

        result = []
        for o in orders:
            if magic is not None and o.magic != magic:
                continue
            result.append({
                "ticket": o.ticket,
                "symbol": o.symbol,
                "type": self._order_type_str(o.type),
                "volume": float(o.volume_initial),
                "price_open": float(o.price_open),
                "sl": float(o.sl) if o.sl > 0 else 0.0,
                "tp": float(o.tp) if o.tp > 0 else 0.0,
                "magic": o.magic,
                "comment": o.comment,
                "time_setup": o.time_setup,
            })
        return result

    def get_history_deals(self, from_date: int, to_date: int) -> List[Dict[str, Any]]:
        """Get deal history for date range (unix timestamps)."""
        if not self._ensure_init():
            return []

        deals = self.mt5.history_deals_get(from_date, to_date)
        if deals is None:
            return []

        result = []
        for d in deals:
            result.append({
                "ticket": d.ticket,
                "order": d.order,
                "symbol": d.symbol,
                "type": "buy" if d.type == self.mt5.DEAL_TYPE_BUY else "sell",
                "volume": float(d.volume),
                "price": float(d.price),
                "profit": float(d.profit),
                "swap": float(d.swap),
                "commission": float(d.commission),
                "magic": d.magic,
                "comment": d.comment,
                "time": d.time,
            })
        return result

    # ─── Order Execution ─────────────────────────────────────────────────────

    def send_order(
        self,
        symbol: str,
        side: str,          # "buy" or "sell"
        volume: float,
        price: float,
        sl: float,
        tp: float,
        comment: str = "GENESIS",
        deviation: int = 10,
        filling: int = None,
    ) -> Dict[str, Any]:
        """
        Send a market order with SL/TP attached.
        Returns dict with retcode, ticket, deal, volume, price, comment.
        """
        if not self._ensure_init():
            return {"retcode": -1, "error": "MT5 not initialized"}

        # Symbol validation
        sym_info = self.mt5.symbol_info(symbol)
        if sym_info is None:
            return {"retcode": -1, "error": f"Symbol {symbol} not found"}

        if not sym_info.visible:
            # Try to add to Market Watch
            if not self.mt5.symbol_select(symbol, True):
                return {"retcode": -1, "error": f"Cannot select {symbol} in Market Watch"}

        # Normalize volume to broker step
        volume = self._normalize_volume(symbol, volume)
        if volume < sym_info.volume_min:
            return {"retcode": -1, "error": f"Volume {volume} below minimum {sym_info.volume_min}"}

        # Determine order type
        order_type = self.mt5.ORDER_TYPE_BUY if side.lower() == "buy" else self.mt5.ORDER_TYPE_SELL

        # Filling mode
        if filling is None:
            # Try FOK first, fallback to IOC, then RETURN
            for fill_mode in [self.mt5.ORDER_FILLING_FOK, self.mt5.ORDER_FILLING_IOC, self.mt5.ORDER_FILLING_RETURN]:
                request = self._build_request(symbol, order_type, volume, price, sl, tp, comment, deviation, fill_mode)
                result = self.mt5.order_send(request)
                if result.retcode == self.mt5.TRADE_RETCODE_DONE:
                    break
                elif result.retcode in (self.mt5.TRADE_RETCODE_REJECT, self.mt5.TRADE_RETCODE_INVALID_FILL):
                    continue
                else:
                    break
        else:
            request = self._build_request(symbol, order_type, volume, price, sl, tp, comment, deviation, filling)
            result = self.mt5.order_send(request)

        return self._parse_order_result(result)

    def _build_request(self, symbol, order_type, volume, price, sl, tp, comment, deviation, filling):
        return {
            "action": self.mt5.TRADE_ACTION_DEAL,
            "symbol": symbol,
            "volume": volume,
            "type": order_type,
            "price": price,
            "sl": sl,
            "tp": tp,
            "deviation": deviation,
            "magic": self.magic,
            "comment": comment,
            "type_filling": filling,
            "type_time": self.mt5.ORDER_TIME_GTC,
        }

    def _parse_order_result(self, result) -> Dict[str, Any]:
        """Parse MT5 order result into standard dict."""
        if result is None:
            return {"retcode": -1, "error": "order_send returned None"}

        return {
            "retcode": result.retcode,
            "retcode_name": self._retcode_name(result.retcode),
            "deal": result.deal,
            "order": result.order,
            "volume": float(result.volume) if result.volume else 0.0,
            "price": float(result.price) if result.price else 0.0,
            "bid": float(result.bid) if result.bid else 0.0,
            "ask": float(result.ask) if result.ask else 0.0,
            "comment": result.comment,
            "request_id": result.request_id,
        }

    def close_position(self, ticket: int, volume: Optional[float] = None) -> Dict[str, Any]:
        """Close an open position by ticket."""
        if not self._ensure_init():
            return {"retcode": -1, "error": "MT5 not initialized"}

        positions = self.mt5.positions_get(ticket=ticket)
        if positions is None or len(positions) == 0:
            return {"retcode": -1, "error": f"Position {ticket} not found"}

        pos = positions[0]
        close_volume = volume if volume is not None else pos.volume

        # Determine opposite order type
        close_type = self.mt5.ORDER_TYPE_SELL if pos.type == self.mt5.POSITION_TYPE_BUY else self.mt5.ORDER_TYPE_BUY
        close_price = self.mt5.symbol_info_tick(pos.symbol).bid if close_type == self.mt5.ORDER_TYPE_SELL else self.mt5.symbol_info_tick(pos.symbol).ask

        request = {
            "action": self.mt5.TRADE_ACTION_DEAL,
            "symbol": pos.symbol,
            "volume": close_volume,
            "type": close_type,
            "position": ticket,
            "price": close_price,
            "deviation": 10,
            "magic": self.magic,
            "comment": f"Close {pos.comment}",
            "type_filling": self.mt5.ORDER_FILLING_FOK,
        }

        result = self.mt5.order_send(request)
        return self._parse_order_result(result)

    def modify_position(self, ticket: int, sl: Optional[float] = None, tp: Optional[float] = None) -> Dict[str, Any]:
        """Modify SL/TP of an open position."""
        if not self._ensure_init():
            return {"retcode": -1, "error": "MT5 not initialized"}

        positions = self.mt5.positions_get(ticket=ticket)
        if positions is None or len(positions) == 0:
            return {"retcode": -1, "error": f"Position {ticket} not found"}

        pos = positions[0]
        new_sl = sl if sl is not None else pos.sl
        new_tp = tp if tp is not None else pos.tp

        request = {
            "action": self.mt5.TRADE_ACTION_SLTP,
            "symbol": pos.symbol,
            "position": ticket,
            "sl": new_sl,
            "tp": new_tp,
            "magic": self.magic,
        }

        result = self.mt5.order_send(request)
        return self._parse_order_result(result)

    # ─── Helpers ─────────────────────────────────────────────────────────────

    def _normalize_volume(self, symbol: str, volume: float) -> float:
        """Round volume to broker's volume step."""
        info = self.mt5.symbol_info(symbol)
        if info is None:
            return round(volume, 2)

        step = info.volume_step
        if step <= 0:
            return round(volume, 2)

        # Round down to nearest step
        normalized = round(volume / step) * step
        # Clamp to min/max
        normalized = max(info.volume_min, min(info.volume_max, normalized))
        return round(normalized, 2)

    def _order_type_str(self, otype: int) -> str:
        mapping = {
            self.mt5.ORDER_TYPE_BUY: "buy",
            self.mt5.ORDER_TYPE_SELL: "sell",
            self.mt5.ORDER_TYPE_BUY_LIMIT: "buy_limit",
            self.mt5.ORDER_TYPE_SELL_LIMIT: "sell_limit",
            self.mt5.ORDER_TYPE_BUY_STOP: "buy_stop",
            self.mt5.ORDER_TYPE_SELL_STOP: "sell_stop",
            self.mt5.ORDER_TYPE_BUY_STOP_LIMIT: "buy_stop_limit",
            self.mt5.ORDER_TYPE_SELL_STOP_LIMIT: "sell_stop_limit",
        }
        return mapping.get(otype, "unknown")

    def _retcode_name(self, code: int) -> str:
        """Convert MT5 retcode to readable name."""
        # Common codes
        names = {
            0: "DONE",
            1: "REQUOTE",
            2: "REJECT",
            3: "CANCEL",
            4: "PLACED",
            5: "DONE_PARTIAL",
            6: "ERROR",
            7: "TIMEOUT",
            8: "INVALID",
            9: "INVALID_VOLUME",
            10: "INVALID_PRICE",
            11: "INVALID_STOPS",
            12: "TRADE_DISABLED",
            13: "MARKET_CLOSED",
            14: "NO_MONEY",
            15: "PRICE_CHANGED",
            16: "PRICE_OFF",
            17: "INVALID_EXPIRATION",
            18: "ORDER_CHANGED",
            19: "TOO_MANY_REQUESTS",
            20: "NO_CHANGES",
            10004: "REQUOTE",
            10006: "REJECT",
            10007: "CANCEL",
            10008: "PLACED",
            10009: "DONE",
            10010: "DONE_PARTIAL",
            10011: "ERROR",
            10012: "TIMEOUT",
            10013: "INVALID",
            10014: "INVALID_VOLUME",
            10015: "INVALID_PRICE",
            10016: "INVALID_STOPS",
            10017: "TRADE_DISABLED",
            10018: "MARKET_CLOSED",
            10019: "NO_MONEY",
            10020: "PRICE_CHANGED",
            10021: "PRICE_OFF",
            10022: "INVALID_EXPIRATION",
            10023: "ORDER_CHANGED",
            10024: "TOO_MANY_REQUESTS",
            10025: "NO_CHANGES",
        }
        return names.get(code, f"CODE_{code}")

    def calculate_lot_from_risk(
        self,
        symbol: str,
        entry_price: float,
        sl_price: float,
        risk_eur: float,
        account_currency: str = "EUR"
    ) -> float:
        """Calculate position size from risk amount in account currency."""
        if not self._ensure_init():
            return 0.0

        # Use MT5's built-in profit calculation
        # For BUY: profit = (tp - entry) * volume * contract_size
        # For SELL: profit = (entry - tp) * volume * contract_size
        # We want: risk_eur = |entry - sl| * volume * contract_size * tick_value

        # Get tick value in account currency
        info = self.mt5.symbol_info(symbol)
        if info is None:
            return 0.0

        # Distance in points
        point = info.point
        if point == 0:
            return 0.0

        sl_distance_points = abs(entry_price - sl_price) / point

        # Calculate profit per lot for this SL distance
        # order_calc_profit returns profit in account currency for 1 lot
        profit_per_lot = self.mt5.order_calc_profit(
            self.mt5.ORDER_TYPE_BUY,  # direction doesn't matter for distance calc
            symbol,
            1.0,  # 1 lot
            entry_price,
            sl_price
        )

        if profit_per_lot is None or profit_per_lot == 0:
            # Fallback: manual calculation
            tick_value = info.trade_tick_value
            tick_size = info.trade_tick_size
            if tick_value > 0 and tick_size > 0:
                profit_per_lot = sl_distance_points * tick_value / tick_size
            else:
                return 0.0

        # Risk amount is positive, profit_per_lot for SL will be negative
        risk_per_lot = abs(profit_per_lot)
        if risk_per_lot <= 0:
            return 0.0

        volume = risk_eur / risk_per_lot
        return self._normalize_volume(symbol, volume)


# Singleton instance
_client: Optional[LocalMT5Client] = None


def get_mt5_client() -> LocalMT5Client:
    """Get or create the global MT5 client instance."""
    global _client
    if _client is None:
        _client = LocalMT5Client()
    return _client