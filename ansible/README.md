```markdown
# Linux Ops Sentinel — Ansible Setup & Deployment Guide

This guide walks through configuring your target server IP, credentials, thresholds, and running the Ansible playbook to deploy **hardening**, **telemetry**, and **encrypted offsite backups**.

---

## Prerequisites

- **Control Node (your machine):** Ansible installed (`ansible --version`), SSH key-based access to the target server.
- **Target Node (managed server):** Ubuntu 22.04 / 24.04 / 26.04 with `sudo` privileges and Python 3.

---

## 1. Configure Target Server IP & SSH Details

Copy the example inventory file and edit it with your server's IP address, SSH user, and SSH port:

```bash
cd ansible
cp inventory/hosts.example.ini inventory/hosts.ini
nano inventory/hosts.ini

```

Update the fields in `inventory/hosts.ini`:

```ini
[sentinel_nodes]
ubuntu-vm ansible_host=192.168.1.50 ansible_port=22 ansible_user=ubuntu

```

> **Note:** On a brand-new server, start with `ansible_port=22`. After the `hardening` role runs and moves SSH to your custom port (default `2222`), update `ansible_port=2222` in `inventory/hosts.ini` for all future runs.

---

## 2. Configure Passwords, Tokens & General Settings

Copy the example variables file and add your own settings and secrets:

```bash
cp group_vars/all/vars.example.yml group_vars/all/vars.yml
nano group_vars/all/vars.yml

```

Edit the values in `group_vars/all/vars.yml`:

```yaml
---
# Hardening & System Settings
ssh_port: 2222
server_timezone: Asia/Kolkata

# Telemetry (Telegram Alerts)
telegram_bot_token: "YOUR_TELEGRAM_BOT_TOKEN"
telegram_chat_id: "YOUR_TELEGRAM_CHAT_ID"

# Encrypted Offsite Backup (SFTP)
sftp_host: "sftp.example.com"
sftp_port: 22
sftp_user: "YOUR_SFTP_USERNAME"
sftp_pass: "YOUR_SFTP_PASSWORD"
backup_passphrase: "CHANGE_ME_STRONG_PASSPHRASE"

```

### Encrypt Your Secrets (Recommended)

To keep credentials safe, encrypt `vars.yml` (or move the secret fields into `group_vars/all/vault.yml`) using Ansible Vault:

```bash
ansible-vault encrypt group_vars/all/vars.yml

```

To edit the encrypted file later:

```bash
ansible-vault edit group_vars/all/vars.yml

```

---

## 3. Customize Monitoring Thresholds & Backup Schedule (Optional)

| Setting | File to Edit | What You Can Change |
| --- | --- | --- |
| **Alert Thresholds** | `roles/telemetry/files/thresholds.yaml` | CPU %, RAM %, Disk % limits, monitored services, and listening ports |
| **Backup Schedule** | `roles/backup/tasks/main.yml` | Cron `minute` and `hour` (default: daily at `02:00`) |
| **Backup Paths** | `roles/backup/files/backup.sh` | `BACKUP_DIR` and `APP_DIR` directories included in the archive |

---

## 4. Test Connection & Run the Playbook

From inside the `ansible/` directory:

1. **Test SSH connectivity:**
```bash
ansible sentinel_nodes -m ping

```


*(Expected output: `ubuntu-vm | SUCCESS => {"ping": "pong"}`)*
2. **Check playbook syntax:**
```bash
ansible-playbook site.yml --syntax-check

```


3. **Run the playbook (deploy all 3 roles):**
```bash
# If using Ansible Vault:
ansible-playbook site.yml --ask-vault-pass --diff

# If using plaintext vars.yml (local testing only):
ansible-playbook site.yml --diff

```


4. **Verify idempotency:**
Run the exact same `ansible-playbook` command a second time. `PLAY RECAP` should show `changed=0` and `failed=0`.

---

## 5. Verify Deployment on the Target Server

Run these commands on the target server (or via SSH) to confirm every role is working:

```bash
# 1. Hardening (Firewall & Fail2Ban)
sudo ufw status
sudo fail2ban-client status sshd

# 2. Telemetry (Timer & Manual Health Check)
systemctl list-timers ops-sentinel.timer
sudo systemctl start ops-sentinel.service
sudo journalctl -u ops-sentinel.service -n 20 --no-pager

# 3. Backup (Cron Job & Manual Test Run)
sudo crontab -l
sudo bash -c '/opt/ops-sentinel/backup.sh >> /var/log/ops-sentinel/backup.log 2>&1'
sudo tail -n 20 /var/log/ops-sentinel/backup.log

```

```

If your inventory file is named something other than `inventory/hosts.ini` (for example, `inventory.ini` at the root of `ansible/`), just adjust those two paths in Step 1 before committing.

```
