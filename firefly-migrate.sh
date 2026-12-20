#!/bin/bash
# Firefly III Bare-Metal Migration Script
# Usage: ./firefly-migrate.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_DIR="${SCRIPT_DIR}/../backups/firefly"

echo "Firefly III Migration to Bare-Metal"
echo "===================================="

# Step 1: Stop containers
echo "Stopping Docker containers..."
cd /home/batesste/Projects/batesste-firefly-iii
docker compose -f batesste-firefly-iii.dc.yml stop

# Step 2: Stop services
echo "Stopping services..."
sudo systemctl stop nginx
sudo systemctl stop php8.5-fpm
sudo systemctl stop mariadb

# Step 3: Create fresh database
echo "Creating fresh database..."
sudo mysql -e "DROP DATABASE IF EXISTS firefly;"
sudo mysql -e "CREATE DATABASE firefly CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"

# Step 4: Restore backup
if [ -f "${BACKUP_DIR}/firefly-backup-2026-03-27.sql.gz" ]; then
    echo "Restoring database from backup..."
    sudo gunzip -c "${BACKUP_DIR}/firefly-backup-2026-03-27.sql.gz" | sudo mysql firefly
else
    echo "ERROR: Backup file not found at ${BACKUP_DIR}/firefly-backup-2026-03-27.sql.gz"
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
