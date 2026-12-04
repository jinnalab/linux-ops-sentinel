# Linux Ops Sentinel

An idempotent Linux server hardening suite and Python telemetry/network audit CLI built and tested on **Ubuntu 24.04 LTS**.

---

## Repository Structure
```text
linux-ops-sentinel/
├── .gitignore
├── .github/
│   └── workflows/
│       └── lint.yml
├── versions/
│   └── v1-manual/
│       └── harden.sh
├── config/
│   └── thresholds.yaml
├── telemetry/
│   ├── setup.sh
│   └── health_check.py
└── systemd/
    ├── ops-sentinel.service
    └── ops-sentinel.timer
