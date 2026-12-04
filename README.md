```markdown
# Linux Ops Sentinel

Production-grade Linux server hardening, continuous telemetry/alerting, and encrypted remote backup automation for **Ubuntu 24.04 LTS**.

Built as a modular three-part stack (**Part A → Part B → Part C**) with automated **ShellCheck** and **Ruff** CI linting via GitHub Actions.

---

## Architecture Overview

```text
+-----------------------------------------------------------------------+
|                         Ubuntu 24.04 LTS Host                         |
|                                                                       |
|  [Part A: OS Hardening]         versions/v1-manual/harden.sh          |
|   ├── SSH Port 2222 (00- drop-in, key-only, ssh.socket reload)        |
|   ├── UFW (default deny incoming, rate-limit 2222/tcp)                |
|   ├── Fail2Ban (systemd backend for port 2222)                        |
|   ├── sysctl (SYN cookies, rp_filter, ICMP ping blocked)              |
|   └── unattended-upgrades (automatic security patching)               |
|                                                                       |
|  [Part B: Telemetry & Alerts]   telemetry/health_check.py             |
|   ├── Triggered every 5 min by ops-sentinel.timer                     |
|   ├── Audits CPU/RAM/Disk, services, open ports, DNS & TLS expiry     |
|   ├── Logs JSON to /var/log/ops-sentinel/health.json & journald       |
|   └── Sends HTML alerts via Telegram Bot API                          |
|                                                                       |
|  [Part C: Encrypted Backups]    scripts/backup.sh                     |
|   ├── Triggered daily by ops-backup.timer (Persistent=true)           |
|   ├── Archives /etc & /opt/demo-app -> AES-256 GPG (.tar.gz.gpg)      |
|   ├── Uploads to remote SFTP (port 22) / FTPS (port 21)               |
|   └── Prunes local archives older than 7 days                         |
+-----------------------------------------------------------------------+

```

---

## Repository Structure

```text
linux-ops-sentinel/
├── .gitignore
├── .github/
│   └── workflows/
│       └── lint.yml                  # CI: ShellCheck (Bash) + Ruff (Python)
├── README.md                         # Project overview & end-to-end guide
├── versions/
│   └── v1-manual/
│       └── harden.sh                 # Part A: Idempotent OS hardening script
├── config/
│   └── thresholds.yaml               # Part B: Resource, service, port & DNS/TLS rules
├── telemetry/
│   ├── setup.sh                      # Part B: Installs native Ubuntu Python packages
│   └── health_check.py               # Part B: Telemetry, port audit & Telegram CLI
├── scripts/
│   ├── backup.sh                     # Part C: AES-256 GPG backup & SFTP/FTP upload
│   └── README.md                     # Part C: Detailed backup & restore documentation
└── systemd/
    ├── ops-sentinel.service          # Part B: Oneshot telemetry service
    ├── ops-sentinel.timer            # Part B: 5-minute recurring timer
    ├── ops-backup.service            # Part C: Oneshot encrypted backup service
    └── ops-backup.timer              # Part C: Daily persistent backup timer

```

> **VM-Only Runtime Files (Never Committed to Git):**
> * `/etc/ops-sentinel.env` (`chmod 600`) — Stores Telegram tokens, GPG passphrase, and SFTP/FTP credentials.
> * `/var/log/ops-sentinel/harden.log` — Part A hardening audit log.
> * `/var/log/ops-sentinel/health.json` — Part B persistent JSON Lines telemetry history.
> * `/var/backups/ops-sentinel/` (`chmod 700`) — Part C local encrypted backups (7-day retention).
> 
> 

---

## Prerequisites

1. **Target Server:** Ubuntu 24.04 LTS with `sudo` access.
2. **SSH Key Configured:** Your public key must already be in `~/.ssh/authorized_keys` before running Part A (password login is disabled).
3. **Time Sync:** Ensure the VM clock is synced so `apt` repository checks and TLS validation succeed:
```bash
sudo timedatectl set-timezone Asia/Kolkata
sudo timedatectl set-ntp true

```


4. **Clone the Repository:**
```bash
git clone [https://github.com/jinnalab/linux-ops-sentinel.git](https://github.com/jinnalab/linux-ops-sentinel.git)
cd linux-ops-sentinel

```



---

## Step-by-Step Deployment

### Part A: OS Hardening (`versions/v1-manual/harden.sh`)

Locks down SSH, firewall, Fail2Ban, kernel networking, and automatic security updates in one idempotent run.

1. **Run the hardening script (default port `2222`):**
```bash
chmod +x versions/v1-manual/harden.sh
sudo ./versions/v1-manual/harden.sh 2222

```


2. **Verify SSH before closing your current session:**
Open a **new terminal** and confirm key-only login on port `2222`:
```bash
ssh -p 2222 <user>@<server-ip>

```


3. **Review the post-run audit report:**
```bash
sudo cat /var/log/ops-sentinel/harden.log

```



---

### Part B: Telemetry, Port Audit & Telegram Alerting

Monitors CPU, RAM, Disk, critical services (`ssh`, `ufw`, `fail2ban`), unauthorized listening ports, DNS resolution, and TLS certificate expiry every 5 minutes.

1. **Install native Ubuntu Python dependencies (`psutil`, `pyyaml`, `requests`):**
```bash
chmod +x telemetry/setup.sh telemetry/health_check.py
sudo ./telemetry/setup.sh

```


2. **Create the root-only secrets file (`/etc/ops-sentinel.env`):**
```bash
printf 'TELEGRAM_BOT_TOKEN="YOUR_BOTFATHER_TOKEN"\nTELEGRAM_CHAT_ID="YOUR_CHAT_ID"\n' | sudo tee /etc/ops-sentinel.env > /dev/null
sudo chmod 600 /etc/ops-sentinel.env

```


3. **Run a manual health check:**
```bash
sudo python3 telemetry/health_check.py config/thresholds.yaml

```


4. **Install and enable the 5-minute `systemd` timer:**
```bash
sudo cp systemd/ops-sentinel.service systemd/ops-sentinel.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now ops-sentinel.timer

```


5. **Verify the timer and logs:**
```bash
systemctl list-timers ops-sentinel.timer
sudo systemctl start ops-sentinel.service
journalctl -u ops-sentinel.service -n 20 --no-pager

```



---

### Part C: Encrypted Backups & Remote SFTP/FTP Upload

Creates compressed archives of `/etc` and `/opt/demo-app`, encrypts them with AES-256 GPG, uploads them to remote SFTP/FTP storage, and prunes local archives older than 7 days.

1. **Install backup prerequisites (`gnupg`, `curl`, `sshpass`):**
```bash
sudo apt-get -o DPkg::Lock::Timeout=120 update -qq
sudo apt-get -o DPkg::Lock::Timeout=120 install -y -qq gnupg curl sshpass

```


2. **Append backup & SFTP credentials to `/etc/ops-sentinel.env`:**
```bash
sudo tee -a /etc/ops-sentinel.env > /dev/null <<'EOF'
BACKUP_PASSPHRASE="CHANGE_TO_STRONG_PASSPHRASE"
SFTP_HOST="eu-central-1.sftpcloud.io"
SFTP_PORT="22"
SFTP_USER="YOUR_SFTP_USERNAME"
SFTP_PASS="YOUR_SFTP_PASSWORD"
EOF
sudo chmod 600 /etc/ops-sentinel.env

```


3. **Run a manual backup test:**
```bash
sudo mkdir -p /opt/demo-app
echo "ops-sentinel-test" | sudo tee /opt/demo-app/sample.txt > /dev/null
chmod +x scripts/backup.sh
sudo ./scripts/backup.sh

```


4. **Install and enable the daily `systemd` timer:**
```bash
sudo cp systemd/ops-backup.service systemd/ops-backup.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now ops-backup.timer

```


5. **Verify remote upload and dry-run decryption:**
```bash
# Trigger via systemd and check logs
sudo systemctl start ops-backup.service
journalctl -u ops-backup.service -n 25 --no-pager

# Verify remote SFTP file listing
sudo bash -c 'source /etc/ops-sentinel.env && SSHPASS="${SFTP_PASS}" sshpass -e sftp -P "${SFTP_PORT:-22}" -o StrictHostKeyChecking=accept-new "${SFTP_USER}@${SFTP_HOST}" <<< "ls -lh"'

# Dry-run decrypt & inspect archive contents
sudo bash -c 'source /etc/ops-sentinel.env && printf "%s" "${BACKUP_PASSPHRASE}" | gpg --batch --yes --passphrase-fd 0 --decrypt /var/backups/ops-sentinel/*.tar.gz.gpg | tar -tzf - | head -n 20'

```



---

## CI/CD & Code Quality

Every push and pull request to `main` triggers `.github/workflows/lint.yml`:

* **ShellCheck:** Lints `versions/v1-manual/harden.sh`, `telemetry/setup.sh`, and `scripts/backup.sh`.
* **Ruff:** Lints `telemetry/health_check.py` for Python 3 standards and executable permissions.

---

## Quick Troubleshooting

| Issue | Likely Cause | Fix |
| --- | --- | --- |
| SSH still on port `22` after Part A | Ubuntu 24.04 uses `ssh.socket` & `50-cloud-init.conf` | Confirm `00-ops-sentinel.conf` exists and run `sudo systemctl daemon-reload && sudo systemctl restart ssh.socket`. |
| `Unauthorized listening ports: [53]` | `systemd-resolved` stub on `127.0.0.53:53` | Keep `53` in `allowed_ports` inside `config/thresholds.yaml`. |
| `ops-sentinel.service` shows `failed` on alerts | Script exits `1` on `ALERT` | Ensure `SuccessExitStatus=0 1` is set in `ops-sentinel.service`. |
| No Telegram alert received | Missing env vars or uninitialized bot chat | Send `hello` to your bot, verify `/etc/ops-sentinel.env` (`chmod 600`), and test with `curl`. |
| `sshpass: command not found` | Missing SFTP helper package | Run `sudo apt-get install -y sshpass`. |

```

```
