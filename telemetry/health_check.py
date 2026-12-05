#!/usr/bin/env python3
"""Linux Ops Sentinel - Part B: System Telemetry, Port Audit, DNS/TLS & Telegram Alerts."""

from __future__ import annotations

import json
import os
import socket
import ssl
import subprocess
import sys
from datetime import UTC, datetime
from pathlib import Path

import psutil
import requests
import yaml
from pathlib import Path
import yaml

ALLOWED_CONFIG_DIRS = (
    Path(__file__).resolve().parent.parent,  # repo root (e.g. linux-ops-sentinel/)
    Path("/etc/ops-sentinel"),
)

DEFAULT_CONFIG = Path("/home/testvm/config/thresholds.yaml")
LOG_FILE = Path("/var/log/ops-sentinel/health.json")
ENV_FILE = Path("/etc/ops-sentinel.env")


def load_env_file(env_path: Path) -> None:
    """Load KEY=VALUE pairs from /etc/ops-sentinel.env if not already in the environment."""
    if not env_path.exists():
        return
    for raw_line in env_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        os.environ.setdefault(key.strip(), value.strip().strip('"').strip("'"))


def load_config(config_path: str) -> dict:
    resolved = Path(config_path).resolve()
    if not any(resolved.is_relative_to(base.resolve()) for base in ALLOWED_CONFIG_DIRS):
        raise ValueError(f"Config path outside allowed directories: {resolved}")
    if not resolved.is_file():
        raise FileNotFoundError(f"Config file not found: {resolved}")
    with resolved.open("r", encoding="utf-8") as f:
        return yaml.safe_load(f)


def check_resources(thresholds: dict) -> tuple[dict, list[str]]:
    cpu = psutil.cpu_percent(interval=1)
    mem = psutil.virtual_memory().percent
    disk = psutil.disk_usage("/").percent

    metrics = {
        "cpu_percent": cpu,
        "memory_percent": mem,
        "disk_percent": disk,
    }
    alerts: list[str] = []

    if cpu > thresholds["cpu_percent"]:
        alerts.append(f"High CPU usage: {cpu}% (limit {thresholds['cpu_percent']}%)")
    if mem > thresholds["memory_percent"]:
        alerts.append(f"High memory usage: {mem}% (limit {thresholds['memory_percent']}%)")
    if disk > thresholds["disk_percent"]:
        alerts.append(f"High disk usage: {disk}% (limit {thresholds['disk_percent']}%)")

    return metrics, alerts


def check_services(services: list[str]) -> tuple[dict[str, str], list[str]]:
    states: dict[str, str] = {}
    alerts: list[str] = []

    for svc in services:
        result = subprocess.run(
            ["systemctl", "is-active", svc],
            capture_output=True,
            text=True,
            check=False,
        )
        state = result.stdout.strip() or "unknown"
        states[svc] = state
        if state != "active":
            alerts.append(f"Critical service '{svc}' is {state}")

    return states, alerts


def check_listening_ports(allowed_ports: list[int]) -> tuple[list[int], list[str]]:
    listening = sorted(
        {
            conn.laddr.port
            for conn in psutil.net_connections(kind="inet")
            if conn.status == psutil.CONN_LISTEN and conn.laddr
        }
    )
    allowed_set = set(allowed_ports)
    unauthorized = [p for p in listening if p not in allowed_set]

    alerts: list[str] = []
    if unauthorized:
        alerts.append(f"Unauthorized listening ports detected: {unauthorized}")

    return listening, alerts


def check_network(net_cfg: dict) -> tuple[dict, list[str]]:
    dns_target = net_cfg["dns_target"]
    ssl_target = net_cfg["ssl_target"]
    ssl_min_days = net_cfg["ssl_min_days"]

    result: dict = {
        "dns_target": dns_target,
        "dns_ok": False,
        "resolved_ip": None,
        "ssl_target": ssl_target,
        "ssl_days_left": None,
    }
    alerts: list[str] = []

    try:
        resolved_ip = socket.gethostbyname(dns_target)
        result["dns_ok"] = True
        result["resolved_ip"] = resolved_ip
    except socket.gaierror as exc:
        alerts.append(f"DNS resolution failed for {dns_target}: {exc}")

    try:
        ctx = ssl.create_default_context()
        with (
            socket.create_connection((ssl_target, 443), timeout=5) as sock,
            ctx.wrap_socket(sock, server_hostname=ssl_target) as ssock,
        ):
            cert = ssock.getpeercert()
        not_after = cert["notAfter"]
        expiry = datetime.strptime(not_after, "%b %d %H:%M:%S %Y %Z").replace(
            tzinfo=UTC
        )
        days_left = (expiry - datetime.now(UTC)).days
        result["ssl_days_left"] = days_left
        if days_left < ssl_min_days:
            alerts.append(
                f"TLS certificate for {ssl_target} expires in {days_left} days "
                f"(minimum {ssl_min_days})"
            )
    except Exception as exc:  # noqa: BLE001
        alerts.append(f"TLS check failed for {ssl_target}: {exc}")

    return result, alerts


def send_telegram(bot_token: str, chat_id: str, report: dict) -> None:
    url = f"https://api.telegram.org/bot{bot_token}/sendMessage"
    lines = "\n".join(f"• {a}" for a in report["alerts"])
    payload = {
        "chat_id": chat_id,
        "text": (
            f"<b>[Ops Sentinel Alert]</b>\n"
            f"Host: <code>{report['hostname']}</code>\n"
            f"Issues ({len(report['alerts'])}):\n{lines}"
        ),
        "parse_mode": "HTML",
    }
    try:
        resp = requests.post(url, json=payload, timeout=5)
        resp.raise_for_status()
    except requests.RequestException as exc:
        print(f"WARNING: Failed to send Telegram alert: {exc}", file=sys.stderr)


def main() -> int:
    load_env_file(ENV_FILE)
    config_path = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_CONFIG
    cfg = load_config(config_path)

    resources, res_alerts = check_resources(cfg["thresholds"])
    services, svc_alerts = check_services(cfg["critical_services"])
    ports, port_alerts = check_listening_ports(cfg["allowed_ports"])
    network, net_alerts = check_network(cfg["network"])

    alerts = res_alerts + svc_alerts + port_alerts + net_alerts
    report = {
        "timestamp": datetime.now(UTC).isoformat(),
        "hostname": socket.gethostname(),
        "status": "ALERT" if alerts else "OK",
        "resources": resources,
        "services": services,
        "listening_ports": ports,
        "network": network,
        "alerts": alerts,
    }

    print(json.dumps(report, indent=2))

    if LOG_FILE.parent.exists():
        with LOG_FILE.open("a", encoding="utf-8") as fh:
            fh.write(json.dumps(report) + "\n")

    bot_token = os.getenv("TELEGRAM_BOT_TOKEN")
    chat_id = os.getenv("TELEGRAM_CHAT_ID")
    if alerts and bot_token and chat_id:
        send_telegram(bot_token, chat_id, report)

    return 1 if alerts else 0


if __name__ == "__main__":
    sys.exit(main())
