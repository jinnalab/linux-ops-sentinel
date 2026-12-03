#!/usr/bin/env bash
# Linux Ops Sentinel - Part A: Idempotent OS Hardening Script (Ubuntu 24.04 LTS)
# Usage: sudo ./harden.sh [SSH_PORT]

set -euo pipefail

SSH_PORT="${1:-2222}"
LOG_DIR="/var/log/ops-sentinel"
LOG_FILE="${LOG_DIR}/harden.log"
SSHD_DROPIN="/etc/ssh/sshd_config.d/00-ops-sentinel.conf"
F2B_JAIL="/etc/fail2ban/jail.d/sshd.local"
SYSCTL_CONF="/etc/sysctl.d/99-ops-sentinel.conf"

# --- Pre-flight Checks ---
if [[ "${EUID}" -ne 0 ]]; then
    echo "ERROR: Run this script with sudo or as root." >&2
    exit 1
fi

if ! [[ "${SSH_PORT}" =~ ^[0-9]+$ ]] || (( SSH_PORT < 1 || SSH_PORT > 65535 )); then
    echo "ERROR: Invalid SSH port '${SSH_PORT}'. Must be between 1 and 65535." >&2
    exit 1
fi

mkdir -p "${LOG_DIR}"
exec > >(tee -a "${LOG_FILE}") 2>&1

log() {
    printf '[%s] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*"
}

log "=== Starting Linux Ops Sentinel Hardening (Target SSH Port: ${SSH_PORT}) ==="

# --- 1. Package Installation (with dpkg lock timeout) ---
log "Updating apt cache and installing ufw, fail2ban, and unattended-upgrades..."
export DEBIAN_FRONTEND=noninteractive
apt-get -o DPkg::Lock::Timeout=120 update -qq
apt-get -o DPkg::Lock::Timeout=120 install -y -qq ufw fail2ban unattended-upgrades

# --- 2. SSH Hardening (00- drop-in overrides 50-cloud-init.conf) ---
log "Writing SSH hardening drop-in to ${SSHD_DROPIN}..."
cat <<EOF > "${SSHD_DROPIN}"
# Managed by Linux Ops Sentinel
Port ${SSH_PORT}
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
MaxAuthTries 3
X11Forwarding no
AllowAgentForwarding no
ClientAliveInterval 300
ClientAliveCountMax 2
EOF
chmod 644 "${SSHD_DROPIN}"

log "Validating SSH configuration syntax..."
sshd -t

# --- 3. Host Firewall (UFW) - Open New Port Before Restarting SSH ---
log "Configuring UFW rules..."
ufw default deny incoming
ufw default allow outgoing
ufw limit "${SSH_PORT}/tcp" comment "Ops Sentinel SSH rate-limit"

if [[ "${SSH_PORT}" -ne 22 ]]; then
    ufw delete allow 22/tcp >/dev/null 2>&1 || true
    ufw delete limit 22/tcp >/dev/null 2>&1 || true
fi

ufw --force enable

# --- 4. Apply SSH Changes (Ubuntu 24.04 ssh.socket support) ---
log "Reloading SSH daemon..."
systemctl daemon-reload
if systemctl is-active --quiet ssh.socket; then
    systemctl restart ssh.socket
else
    systemctl restart ssh
fi

# --- 5. Fail2Ban Configuration (systemd backend) ---
log "Configuring Fail2Ban SSH jail at ${F2B_JAIL}..."
cat <<EOF > "${F2B_JAIL}"
[sshd]
enabled = true
port = ${SSH_PORT}
backend = systemd
maxretry = 5
findtime = 10m
bantime = 1h
EOF

systemctl enable --now fail2ban
systemctl restart fail2ban

# --- 6. Kernel Network Hardening (sysctl) ---
log "Applying sysctl kernel hardening to ${SYSCTL_CONF}..."
cat <<'EOF' > "${SYSCTL_CONF}"
# Managed by Linux Ops Sentinel
# SYN flood protection & strict reverse path filtering
net.ipv4.tcp_syncookies = 1
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1

# Disable ICMP redirects and source routing
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
net.ipv4.conf.all.accept_source_route = 0
net.ipv6.conf.all.accept_source_route = 0

# Block IPv4 and IPv6 ICMP ping requests
net.ipv4.icmp_echo_ignore_all = 1
net.ipv6.icmp.echo_ignore_all = 1
EOF

sysctl --system >/dev/null

# --- 7. Automatic Security Updates ---
log "Enabling unattended-upgrades..."
systemctl enable --now unattended-upgrades

# --- 8. Post-Run Verification Report ---
log "=== Post-Run Verification Report ==="

echo "--- Effective SSH Settings ---"
sshd -T | grep -E '^(port|permitrootlogin|passwordauthentication|pubkeyauthentication|maxauthtries|x11forwarding) ' || echo "WARNING: Could not read sshd -T output"

echo "--- Listening SSH Socket ---"
ss -tulpn | grep ":${SSH_PORT} " || echo "WARNING: No process listening on port ${SSH_PORT}"

echo "--- UFW Status ---"
ufw status numbered || true

echo "--- Fail2Ban SSH Jail ---"
fail2ban-client status sshd || echo "WARNING: Fail2Ban sshd jail not active"

echo "--- Key Sysctl Values ---"
sysctl net.ipv4.tcp_syncookies net.ipv4.icmp_echo_ignore_all net.ipv6.icmp.echo_ignore_all || true

echo "--- Service States ---"
for svc in ssh ufw fail2ban unattended-upgrades; do
    printf '%-22s: %s\n' "${svc}" "$(systemctl is-active "${svc}" || true)"
done

log "=== Hardening Complete. Verify SSH login on port ${SSH_PORT} in a new terminal before closing this session. ==="
