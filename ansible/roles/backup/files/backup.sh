#!/usr/bin/env bash
# Linux Ops Sentinel - Part C: Encrypted Backup, FTP/SFTP Upload & 7-Day Retention
# Usage: sudo ./scripts/backup.sh

set -euo pipefail

BACKUP_DIR="/var/backups/ops-sentinel"
APP_DIR="/opt/demo-app"
ENV_FILE="/etc/ops-sentinel/backup.env"
TIMESTAMP="$(date -u '+%Y%m%dT%H%M%SZ')"
HOSTNAME_SHORT="$(hostname -s)"
ARCHIVE_NAME="${HOSTNAME_SHORT}-backup-${TIMESTAMP}.tar.gz"
ARCHIVE_PATH="${BACKUP_DIR}/${ARCHIVE_NAME}"
ENCRYPTED_PATH="${ARCHIVE_PATH}.gpg"
readonly LOG_TS_FMT='+%Y-%m-%dT%H:%M:%SZ'

if [[ "${EUID}" -ne 0 ]]; then
    echo "ERROR: Run this script with sudo or as root." >&2
    exit 1
fi

# Load secrets if not already injected by systemd EnvironmentFile
if [[ -z "${BACKUP_PASSPHRASE:-}" && -f "${ENV_FILE}" ]]; then
    # shellcheck disable=SC1090
    source "${ENV_FILE}"
fi

if [[ -z "${BACKUP_PASSPHRASE:-}" ]]; then
    echo "ERROR: BACKUP_PASSPHRASE is not set in environment or ${ENV_FILE}." >&2
    exit 1
fi

mkdir -p "${BACKUP_DIR}" "${APP_DIR}"
chmod 700 "${BACKUP_DIR}"

# 1. Create compressed archive
echo "[$(date -u "${LOG_TS_FMT}")] Creating archive ${ARCHIVE_PATH}..."
tar -czf "${ARCHIVE_PATH}" /etc "${APP_DIR}" 2>/dev/null || true

# 2. Encrypt with GPG (AES-256) and delete plaintext tarball
echo "[$(date -u "${LOG_TS_FMT}")] Encrypting archive to ${ENCRYPTED_PATH}..."
printf '%s' "${BACKUP_PASSPHRASE}" | gpg \
    --batch \
    --yes \
    --passphrase-fd 0 \
    --symmetric \
    --cipher-algo AES256 \
    --output "${ENCRYPTED_PATH}" \
    "${ARCHIVE_PATH}"

rm -f "${ARCHIVE_PATH}"
chmod 600 "${ENCRYPTED_PATH}"

REMOTE_NAME="$(basename "${ENCRYPTED_PATH}")"



# 3b. Upload encrypted archive to SFTP backup server (if configured)
if [[ -n "${SFTP_HOST:-}" && -n "${SFTP_USER:-}" && -n "${SFTP_PASS:-}" ]]; then
    SFTP_PORT="${SFTP_PORT:-22}"
    echo "[$(date -u "${LOG_TS_FMT}")] Uploading ${REMOTE_NAME} to sftp://${SFTP_HOST}:${SFTP_PORT}..."
    SSHPASS="${SFTP_PASS}" sshpass -e sftp \
        -P "${SFTP_PORT}" \
        -o BatchMode=no \
        -o StrictHostKeyChecking=accept-new \
        "${SFTP_USER}@${SFTP_HOST}" <<EOF
put "${ENCRYPTED_PATH}" "${REMOTE_NAME}"
bye
EOF
    echo "[$(date -u "${LOG_TS_FMT}")] SFTP upload complete."
fi

# 4. Prune local encrypted backups older than 7 days
echo "[$(date -u "${LOG_TS_FMT}")] Pruning local backups older than 7 days..."
find "${BACKUP_DIR}" -maxdepth 1 -type f -name "*.tar.gz.gpg" -mtime +7 -delete

echo "[$(date -u "${LOG_TS_FMT}")] Backup complete: ${ENCRYPTED_PATH}"
