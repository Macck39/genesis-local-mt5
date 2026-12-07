#!/usr/bin/env python3
"""
Ollama LLM Client — Replaces OpenAI API calls with local Ollama inference.
Supports JSON schema constrained output for structured decisions.
"""
import os
import json
import logging
import asyncio
from typing import Dict, Any, Optional
from pathlib import Path

try:
    import httpx
except ImportError:
    httpx = None

log = logging.getLogger("genesis.llm")


class OllamaClient:
    """Local LLM client using Ollama HTTP API."""

    def __init__(
        self,
        base_url: str = None,
        model: str = None,
        timeout: float = 60.0,
        temperature: float = 0.1,
        num_ctx: int = 8192,
    ):
        self.base_url = base_url or os.getenv("OLLAMA_URL", "http://localhost:11434")
        self.model = model or os.getenv("OLLAMA_MODEL", "qwen2.5:7b-instruct-q4_K_M")
        self.timeout = timeout
        self.temperature = temperature
        self.num_ctx = num_ctx

        if httpx is None:
            log.warning("httpx not installed. Run: pip install httpx")

    def _build_payload(self, prompt: str, schema: Optional[Dict] = None) -> Dict[str, Any]:
        """Build Ollama API payload."""
        payload = {
            "model": self.model,
            "messages": [{"role": "user", "content": prompt}],
            "stream": False,
            "options": {
                "temperature": self.temperature,
                "num_ctx": self.num_ctx,
                "num_predict": 1024,
            },
        }
        if schema:
            payload["format"] = schema
        return payload

    def call(self, prompt: str, schema: Optional[Dict] = None) -> Dict[str, Any]:
        """Synchronous call to Ollama."""
        if httpx is None:
            return {"error": "httpx not installed"}

        try:
            with httpx.Client(timeout=self.timeout) as client:
                r = client.post(
                    f"{self.base_url}/api/chat",
                    json=self._build_payload(prompt, schema),
                )
                r.raise_for_status()
                data = r.json()

            content = data.get("message", {}).get("content", "")
            if schema:
                try:
                    return json.loads(content)
                except json.JSONDecodeError as e:
                    log.error(f"Failed to parse JSON response: {e}\nContent: {content[:200]}")
                    return {"error": f"JSON parse failed: {e}", "raw": content}
            return {"text": content}

        except httpx.TimeoutException:
            log.error(f"Ollama timeout after {self.timeout}s")
            return {"error": "timeout"}
        except httpx.ConnectError:
            log.error(f"Cannot connect to Ollama at {self.base_url}")
            return {"error": "connection_failed"}
        except Exception as e:
            log.error(f"Ollama call failed: {e}")
            return {"error": str(e)}

    async def acall(self, prompt: str, schema: Optional[Dict] = None) -> Dict[str, Any]:
        """Async call to Ollama."""
        if httpx is None:
            return {"error": "httpx not installed"}

        try:
            async with httpx.AsyncClient(timeout=self.timeout) as client:
                r = await client.post(
                    f"{self.base_url}/api/chat",
                    json=self._build_payload(prompt, schema),
                )
                r.raise_for_status()
                data = r.json()

            content = data.get("message", {}).get("content", "")
            if schema:
                try:
                    return json.loads(content)
                except json.JSONDecodeError as e:
                    log.error(f"Failed to parse JSON response: {e}\nContent: {content[:200]}")
                    return {"error": f"JSON parse failed: {e}", "raw": content}
            return {"text": content}

        except httpx.TimeoutException:
            log.error(f"Ollama timeout after {self.timeout}s")
            return {"error": "timeout"}
        except httpx.ConnectError:
            log.error(f"Cannot connect to Ollama at {self.base_url}")
            return {"error": "connection_failed"}
        except Exception as e:
            log.error(f"Ollama call failed: {e}")
            return {"error": str(e)}

    def health_check(self) -> bool:
        """Check if Ollama is reachable and model is loaded."""
        if httpx is None:
            return False
        try:
            with httpx.Client(timeout=5.0) as client:
                r = client.get(f"{self.base_url}/api/tags")
                r.raise_for_status()
                models = r.json().get("models", [])
                return any(m.get("name", "").startswith(self.model.split(":")[0]) for m in models)
        except Exception:
            return False

    def list_models(self) -> list:
        """List available models."""
        if httpx is None:
            return []
        try:
            with httpx.Client(timeout=5.0) as client:
                r = client.get(f"{self.base_url}/api/tags")
                r.raise_for_status()
                return r.json().get("models", [])
        except Exception:
            return []


# JSON Schema for Genesis trading decisions
GENESIS_DECISION_SCHEMA = {
    "type": "object",
    "properties": {
        "action": {"type": "string", "enum": ["trade", "wait"]},
        "reason": {"type": "string"},
        "symbol": {"type": ["string", "null"]},
        "direction": {"type": ["string", "null"], "enum": ["Buy", "Sell", "buy", "sell", None]},
        "stop_loss": {"type": ["number", "null"]},
        "take_profit": {"type": ["number", "null"]},
        "volume": {"type": ["number", "null"]},
        "confidence": {"type": "string", "enum": ["low", "medium", "high"]},
        "signals_aligned": {"type": "array", "items": {"type": "string"}},
    },
    "required": ["action", "reason", "confidence", "signals_aligned"],
    "additionalProperties": False,
}


# Singleton
_client: Optional[OllamaClient] = None


def get_llm_client() -> OllamaClient:
    """Get or create global Ollama client."""
    global _client
    if _client is None:
        _client = OllamaClient()
    return _client


def call_llm(prompt: str, schema: Optional[Dict] = None) -> Dict[str, Any]:
    """Convenience function for sync LLM call."""
    return get_llm_client().call(prompt, schema)


async def acall_llm(prompt: str, schema: Optional[Dict] = None) -> Dict[str, Any]:
    """Convenience function for async LLM call."""
    return await get_llm_client().acall(prompt, schema)