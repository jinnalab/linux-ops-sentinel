#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "Usage: $0 <server-ip> <username> [password] [new-ssh-port]" >&2
  exit 1
fi

SERVER_IP="$1"
REMOTE_USER="$2"
SSH_PASS="${3:-}"
NEW_PORT="${4:-2222}"

KEY_PATH="${HOME}/.ssh/id_ops_sentinel"
HARDEN_SCRIPT="./scripts/versions/v1-manual/harden.sh"

# Prompt silently for password if not passed as an argument
if [[ -z "${SSH_PASS}" ]]; then
  read -rsp "Enter SSH/sudo password for ${REMOTE_USER}@${SERVER_IP}: " SSH_PASS
  echo ""
fi

if [[ ! -f "${HARDEN_SCRIPT}" ]]; then
  echo "ERROR: ${HARDEN_SCRIPT} not found. Update HARDEN_SCRIPT path." >&2
  exit 1
fi

# 1. Generate SSH keypair locally if it does not already exist
if [[ ! -f "${KEY_PATH}" ]]; then
  echo "[1/5] Generating ed25519 SSH keypair at ${KEY_PATH}..."
  ssh-keygen -t ed25519 -C "ops-sentinel" -f "${KEY_PATH}" -N ""
else
  echo "[1/5] Using existing SSH keypair at ${KEY_PATH}."
fi

# 2. Push public key to remote ~/.ssh/authorized_keys (creates ~/.ssh with 700/600 perms)
echo "[2/5] Copying public key to ${REMOTE_USER}@${SERVER_IP}..."
SSHPASS="${SSH_PASS}" sshpass -e ssh-copy-id \
  -o StrictHostKeyChecking=accept-new \
  -i "${KEY_PATH}.pub" \
  "${REMOTE_USER}@${SERVER_IP}"

# 3. Copy harden.sh to the server using the new SSH key
echo "[3/5] Uploading ${HARDEN_SCRIPT} to server via SCP..."
scp -i "${KEY_PATH}" -o BatchMode=yes \
  "${HARDEN_SCRIPT}" "${REMOTE_USER}@${SERVER_IP}:/tmp/harden.sh"

# 4. Run harden.sh remotely with sudo
echo "[4/5] Running harden.sh on ${SERVER_IP} (switching SSH to port ${NEW_PORT})..."
printf '%s\n' "${SSH_PASS}" | ssh -i "${KEY_PATH}" -o BatchMode=yes \
  "${REMOTE_USER}@${SERVER_IP}" \
  "chmod +x /tmp/harden.sh && sudo -S /tmp/harden.sh ${NEW_PORT} && rm -f /tmp/harden.sh"

# 5. Retry loop to verify connection on the new SSH port
echo "[5/5] Verifying key-based SSH login on port ${NEW_PORT}..."
MAX_RETRIES=5
for ((i = 1; i <= MAX_RETRIES; i++)); do
  if ssh -i "${KEY_PATH}" -p "${NEW_PORT}" \
    -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new \
    "${REMOTE_USER}@${SERVER_IP}" \
    "echo 'SUCCESS: Connected to \$(hostname) as \$(whoami) on port ${NEW_PORT}'"; then
    exit 0
  fi
  echo "Attempt ${i}/${MAX_RETRIES} failed. Retrying in 3 seconds..."
  sleep 3
done

echo "ERROR: Could not reconnect on port ${NEW_PORT} after ${MAX_RETRIES} attempts." >&2
exit 1
