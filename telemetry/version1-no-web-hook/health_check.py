#!/usr/bin/env python3
"""Linux Ops Sentinel - System Telemetry & Network Audit CLI."""

from datetime import datetime, timezone
import json
import os
from pathlib import Path
import socket
import ssl
import subprocess
import sys

import psutil
import requests
import yaml

DEFAULT_CONFIG = Path("config/thresholds.yaml")
LOG_FILE = Path("/var/log/ops-sentinel/health.json")


def load_config(config_path: Path) -> dict:
    with config_path.open("r", encoding="utf-8") as f:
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
    alerts = []
    if cpu > thresholds["cpu_percent"]:
        alerts.append(f"High CPU usage: {cpu}% (limit {thresholds['cpu_percent']}%)")
    if mem > thresholds["memory_percent"]:
        alerts.append(
            f"High Memory usage: {mem}% (limit {thresholds['memory_percent']}%)"
        )
    if disk > thresholds["disk_percent"]:
        alerts.append(f"High Disk usage: {disk}% (limit {thresholds['disk_percent']}%)")

    return metrics, alerts


def check_services(services: list[str]) -> tuple[dict, list[str]]:
    statuses = {}
    alerts = []
    for svc in services:
        result = subprocess.run(
            ["systemctl", "is-active", svc],
            capture_output=True,
            text=True,
            check=False,
        )
        state = result.stdout.strip() or "unknown"
        statuses[svc] = state
        if state != "active":
            alerts.append(f"Service '{svc}' is not active (state: {state})")
    return statuses, alerts


def check_listening_ports(allowed_ports: list[int]) -> tuple[list[int], list[str]]:
    listening = sorted(
        {
            conn.laddr.port
            for conn in psutil.net_connections(kind="inet")
            if conn.status == "LISTEN"
        }
    )
    unauthorized = [p for p in listening if p not in allowed_ports]
    alerts = []
    if unauthorized:
        alerts.append(f"Unauthorized listening ports detected: {unauthorized}")
    return listening, alerts


def check_network(net_cfg: dict) -> tuple[dict, list[str]]:
    alerts = []
    dns_target = net_cfg["dns_target"]
    ssl_target = net_cfg["ssl_target"]
    ssl_min_days = net_cfg["ssl_min_days"]

    # DNS resolution check
    try:
        resolved_ip = socket.gethostbyname(dns_target)
        dns_ok = True
    except socket.gaierror as exc:
        resolved_ip = str(exc)
        dns_ok = False
        alerts.append(f"DNS lookup failed for {dns_target}: {exc}")

    # TLS certificate expiry check
    ssl_days_left = None
    try:
        ctx = ssl.create_default_context()
        with socket.create_connection((ssl_target, 443), timeout=5) as sock:
            with ctx.wrap_socket(sock, server_hostname=ssl_target) as ssock:
                cert = ssock.getpeercert()
        not_after = datetime.strptime(
            cert["notAfter"], "%b %d %H:%M:%S %Y %Z"
        ).replace(tzinfo=timezone.utc)
        ssl_days_left = (not_after - datetime.now(timezone.utc)).days
        if ssl_days_left < ssl_min_days:
            alerts.append(
                f"TLS cert for {ssl_target} expires in {ssl_days_left} days "
                f"(min {ssl_min_days})"
            )
    except Exception as exc:
        alerts.append(f"TLS check failed for {ssl_target}: {exc}")

    return {
        "dns_target": dns_target,
        "dns_ok": dns_ok,
        "resolved_ip": resolved_ip,
        "ssl_target": ssl_target,
        "ssl_days_left": ssl_days_left,
    }, alerts


def send_webhook(webhook_url: str, report: dict) -> None:
    payload = {
        "content": (
            f"**[Ops Sentinel Alert]** Host `{report['hostname']}` reported "
            f"{len(report['alerts'])} issue(s):\n"
            + "\n".join(f"- {a}" for a in report["alerts"])
        )
    }
    try:
        requests.post(webhook_url, json=payload, timeout=5)
    except requests.RequestException as exc:
        print(f"WARNING: Failed to send webhook alert: {exc}", file=sys.stderr)


def main() -> int:
    config_path = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_CONFIG
    cfg = load_config(config_path)

    resources, res_alerts = check_resources(cfg["thresholds"])
    services, svc_alerts = check_services(cfg["critical_services"])
    ports, port_alerts = check_listening_ports(cfg["allowed_ports"])
    network, net_alerts = check_network(cfg["network"])

    alerts = res_alerts + svc_alerts + port_alerts + net_alerts
    report = {
        "timestamp": datetime.now(timezone.utc).isoformat(),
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
        with LOG_FILE.open("a", encoding="utf-8") as f:
            f.write(json.dumps(report) + "\n")

##    webhook_url = os.getenv("WEBHOOK_URL")
##    if alerts and webhook_url:
##        send_webhook(webhook_url, report)

    return 1 if alerts else 0


if __name__ == "__main__":
    sys.exit(main())
