```markdown
# Linux Ops Sentinel — Encrypted Backups (`scripts/`)

Automated, AES-256 encrypted daily backup workflow for Ubuntu 24.04 LTS. Archives `/etc` and `/opt/demo-app`, encrypts with GPG, uploads to remote FTP/SFTP storage, and prunes local archives older than 7 days via `systemd` timers.

---

## Architecture

| Component | Path | Role |
| :--- | :--- | :--- |
| Backup Script | `scripts/backup.sh` | Archives, encrypts (`.tar.gz.gpg`), uploads (FTP/SFTP), and prunes old local backups. |
| Secrets File | `/etc/ops-sentinel.env` | Root-only (`chmod 600`) file holding `BACKUP_PASSPHRASE` and FTP/SFTP credentials. |
| `systemd` Service | `systemd/ops-backup.service` | `Type=oneshot` unit that loads `/etc/ops-sentinel.env` and runs `backup.sh`. |
| `systemd` Timer | `systemd/ops-backup.timer` | Runs daily with `RandomizedDelaySec=15m` and `Persistent=true`. |
| Local Storage | `/var/backups/ops-sentinel/` | Root-only (`chmod 700`) directory storing the last 7 days of `.tar.gz.gpg` archives. |

---

## Step-by-Step Setup

### 1. Install Prerequisites
Ensure `gnupg`, `curl`, and `sshpass` (required for SFTP password uploads) are installed:

```bash
sudo apt-get -o DPkg::Lock::Timeout=120 update -qq
sudo apt-get -o DPkg::Lock::Timeout=120 install -y -qq gnupg curl sshpass

```

### 2. Configure Secrets (`/etc/ops-sentinel.env`)

Add your encryption passphrase and remote storage credentials to `/etc/ops-sentinel.env`. Never commit this file to Git.

```bash
sudo tee -a /etc/ops-sentinel.env > /dev/null <<'EOF'
# GPG Backup Encryption
BACKUP_PASSPHRASE="CHANGE_TO_STRONG_PASSPHRASE"

# SFTP Upload (Port 22)
SFTP_HOST="eu-central-1.sftpcloud.io"
SFTP_PORT="22"
SFTP_USER="YOUR_SFTP_USERNAME"
SFTP_PASS="YOUR_SFTP_PASSWORD"

# Optional: FTP Upload (Port 21)
# FTP_HOST="eu-central-1.sftpcloud.io"
# FTP_PORT="21"
# FTP_USER="YOUR_FTP_USERNAME"
# FTP_PASS="YOUR_FTP_PASSWORD"
EOF

sudo chmod 600 /etc/ops-sentinel.env

```

### 3. Run a Manual Test

Create a sample app file, make the script executable, and run it once to verify archiving, encryption, and upload:

```bash
sudo mkdir -p /opt/demo-app
echo "ops-sentinel-backup-test" | sudo tee /opt/demo-app/sample.txt > /dev/null

chmod +x scripts/backup.sh
sudo ./scripts/backup.sh

```

### 4. Enable the Daily `systemd` Timer

Install the service and timer units so backups run automatically every day and catch up after reboots (`Persistent=true`):

```bash
sudo cp systemd/ops-backup.service systemd/ops-backup.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now ops-backup.timer

```

---

## Verification & Restore Testing

### 1. Check the Timer Schedule

```bash
systemctl list-timers ops-backup.timer

```

### 2. Trigger a `systemd` Run & Inspect Logs

```bash
sudo systemctl start ops-backup.service
journalctl -u ops-backup.service -n 25 --no-pager

```

### 3. Verify Local & Remote SFTP Files Match

```bash
# Local encrypted archive
sudo ls -lh /var/backups/ops-sentinel/

# Remote SFTP listing
sudo bash -c 'source /etc/ops-sentinel.env && SSHPASS="${SFTP_PASS}" sshpass -e sftp -P "${SFTP_PORT:-22}" -o StrictHostKeyChecking=accept-new "${SFTP_USER}@${SFTP_HOST}" <<< "ls -lh"'

```

### 4. Verify Decryption & Archive Integrity (Dry-Run Restore)

Lists the first 20 files inside the encrypted archive without extracting them to disk:

```bash
sudo bash -c 'source /etc/ops-sentinel.env && printf "%s" "${BACKUP_PASSPHRASE}" | gpg --batch --yes --passphrase-fd 0 --decrypt /var/backups/ops-sentinel/*.tar.gz.gpg | tar -tzf - | head -n 20'

```

---

## Troubleshooting

* **`BACKUP_PASSPHRASE is not set`:** Confirm `/etc/ops-sentinel.env` exists, has `chmod 600`, and contains `BACKUP_PASSPHRASE="..."` with no spaces around `=`.
* **`sshpass: command not found`:** Install it via `sudo apt-get install -y sshpass`.
* **SFTP host key prompt hangs:** Ensure `-o StrictHostKeyChecking=accept-new` is present in `scripts/backup.sh`.
* **ShellCheck CI failure:** Run `shellcheck scripts/backup.sh` locally before pushing to `main`.

```

```
