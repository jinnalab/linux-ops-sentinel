```markdown
# Linux Ops Sentinel

[![Lint & Validate](https://github.com/jinnalab/linux-ops-sentinel/actions/workflows/lint.yml/badge.svg)](https://github.com/jinnalab/linux-ops-sentinel/actions/workflows/lint.yml)
![Ansible](https://img.shields.io/badge/Ansible-EE0000?style=flat&logo=ansible&logoColor=white)
![Python](https://img.shields.io/badge/Python-3.12-3776AB?style=flat&logo=python&logoColor=white)
![Bash](https://img.shields.io/badge/Bash-4EAA25?style=flat&logo=gnubash&logoColor=white)

**Linux Ops Sentinel** is an infrastructure automation and server operations stack built with **Ansible**, **Python**, and **Bash**. It takes a fresh Ubuntu server from baseline to production-ready with automated OS hardening, real-time telemetry and Telegram alerting, and encrypted offsite SFTP backups—all validated by a CI pipeline.

---

## Core Modules (Ansible Roles)

| Role | What It Automates | Key Tools & Services |
| :--- | :--- | :--- |
| **`hardening`** | Custom SSH port, firewall rules, brute-force protection, kernel network tuning, and unattended security updates | `ufw`, `fail2ban`, `sysctl`, `sshd`, `chrony` |
| **`telemetry`** | Scheduled system & network health checks (CPU, RAM, disk, services, listening ports, DNS, TLS expiry) with JSON logging and instant alerts | Python CLI (`health_check.py`), `systemd` timer, Telegram Bot API |
| **`backup`** | Daily compressed archives of `/etc` and app data, AES-256 symmetric encryption, automated offsite upload, and 7-day local retention | `tar`, `gpg` (AES-256), `sftp`/`sshpass`, `cron` |

---

## Repository Structure

```text
linux-ops-sentinel/
├── .github/workflows/
│   └── lint.yml                 # CI: ShellCheck, Ruff, Ansible syntax & ansible-lint
├── ansible/
│   ├── ansible.cfg
│   ├── site.yml                 # Master playbook applying all 3 roles
│   ├── inventory/
│   │   └── hosts.example.ini    # Sanitized inventory template
│   ├── group_vars/all/
│   │   └── vars.example.yml     # Sanitized variables & secrets template
│   └── roles/
│       ├── hardening/           # SSH, UFW, Fail2Ban, sysctl, timezone
│       ├── telemetry/           # Python health monitor, thresholds.yaml, systemd timer
│       └── backup/              # Encrypted backup.sh, backup.env template, daily cron
├── docs/screenshots/            # Deployment & verification screenshots
└── versions/v1-manual/          # Legacy manual Bash setup scripts (v1)

```

---

## Quick Start

1. **Clone the repository:**
```bash
git clone [https://github.com/jinnalab/linux-ops-sentinel.git](https://github.com/jinnalab/linux-ops-sentinel.git)
cd linux-ops-sentinel/ansible

```


2. **Configure your target server & secrets:**
```bash
cp inventory/hosts.example.ini inventory/hosts.ini
cp group_vars/all/vars.example.yml group_vars/all/vars.yml

```


Edit both files with your server IP, SSH user, Telegram credentials, SFTP details, and backup passphrase. *(Encrypt `vars.yml` with `ansible-vault encrypt group_vars/all/vars.yml` before committing.)*
3. **Run the playbook:**
```bash
ansible-playbook site.yml --ask-vault-pass --diff

```



For step-by-step configuration, verification commands, and threshold customization, see the [Ansible Setup & Deployment Guide](https://www.google.com/search?q=ansible/README.md).

---

## CI/CD & Code Quality

Every push to `main` and `dev/**` automatically runs:

* **ShellCheck** on all `.sh` scripts
* **Ruff** on all Python telemetry code
* **Ansible Syntax Check & `ansible-lint**` across `site.yml` and all roles
* **SonarCloud** static security and code quality analysis

---

## Proof of Work

### Idempotent Ansible Deployment (`changed=0`)

### Telemetry & Telegram Alerting

### Automated Encrypted Backups

```

If you want to add more custom status or tech-stack badges to the top of your README, [Creating Custom Markdown Badges for GitHub](https://www.youtube.com/watch?v=fRILXeWTJYY) walks through building and styling dynamic Shields.io badges step by step.

```
