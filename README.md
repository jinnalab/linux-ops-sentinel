# Linux Ops Sentinel

An idempotent Linux server hardening suite and Python telemetry/network audit CLI built and tested on **Ubuntu 24.04 LTS**.

---

## Repository Structure

```text
linux-ops-sentinel/
├── .github/workflows/
│   └── lint.yml                 # CI pipeline: ShellCheck (Bash) + Ruff (Python)
├── versions/
│   └── v1-manual/
│       ├── harden.sh            # Standalone, idempotent OS hardening script
│       └── README.md            # Version 1 release notes
├── config/
│   └── thresholds.yaml          # Externalized CPU/RAM/Disk, service, and port rules
└── telemetry/
    ├── setup.sh                 # Standalone dependency installer for Part B
    └── health_check.py          # System telemetry, port audit, DNS & TLS checker
