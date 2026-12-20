#!/bin/bash
# Firefly III Bare-Metal Migration Script
# Usage: ./firefly-migrate.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_DIR="${SCRIPT_DIR}/../backups/firefly"
BACKUP_FILE="${BACKUP_DIR}/firefly-backup-$(date +%Y-%m-%d)-pre-migration.sql.gz"

echo "Firefly III Migration to Bare-Metal"
echo "===================================="

# Step 0: Create fresh backup from Docker container
echo "Creating backup from Docker container..."
mkdir -p "${BACKUP_DIR}"
docker exec batesste-firefly-iii-db sh -c \
  'mariadb-dump -ufirefly -p"$MYSQL_PASSWORD" --single-transaction \
   --routines --triggers firefly' | gzip > "${BACKUP_FILE}"
sha256sum "${BACKUP_FILE}" | tee "${BACKUP_FILE}.sha256"

# Step 1: Stop containers
echo "Stopping Docker containers..."
cd /home/batesste/Projects/batesste-firefly-iii
docker compose -f batesste-firefly-iii.dc.yml stop

# Step 2: Stop services (if already installed)
echo "Stopping services..."
sudo systemctl stop nginx 2>/dev/null || true
sudo systemctl stop php8.5-fpm 2>/dev/null || true
sudo systemctl stop mariadb 2>/dev/null || true

# Step 3: Create fresh database
echo "Creating fresh database..."
sudo mysql -e "DROP DATABASE IF EXISTS firefly;"
sudo mysql -e "CREATE DATABASE firefly CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"

# Step 4: Restore backup
if [ -f "${BACKUP_FILE}" ]; then
    echo "Restoring database from backup..."
    sudo gunzip -c "${BACKUP_FILE}" | sudo mysql firefly
else
    echo "ERROR: Backup file not found at ${BACKUP_FILE}"
    exit 1
fi

# Step 5: Start services
echo "Starting services..."
sudo systemctl start nginx
sudo systemctl start php8.5-fpm
sudo systemctl start mariadb

# Step 6: Verify
echo "Verifying setup..."
curl -s http://127.0.0.1:1080/api/v1/about | jq .

echo "Migration complete!"
