#!/usr/bin/env bash
# Linux Ops Sentinel - Part B: Install Native Ubuntu Python Telemetry Dependencies
# Usage: sudo ./telemetry/setup.sh

set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
    echo "ERROR: Run this script with sudo or as root." >&2
    exit 1
fi

export DEBIAN_FRONTEND=noninteractive
apt-get -o DPkg::Lock::Timeout=120 update -qq
apt-get -o DPkg::Lock::Timeout=120 install -y -qq \
    python3 \
    python3-psutil \
    python3-yaml \
    python3-requests

mkdir -p /var/log/ops-sentinel
chmod 755 /var/log/ops-sentinel

echo "Telemetry dependencies installed and /var/log/ops-sentinel is ready."
