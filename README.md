# batesste-firefly-iii

> [!WARNING]
> **This repository is deprecated (2026-12-20).** Firefly III now runs
> bare-metal on `snoc-beelink`; operational notes live in
> `batesste-homesetup/firefly-iii/`. See [DEPRECATED.md](DEPRECATED.md).

A repository for the setup and running of my personal
[Firefly-iii][ref-firefly] personal account tracking.

## Historical installation: Docker Compose (retired 2026-12-20)

The following Docker Compose stack is the current production setup. It
provides Firefly III v6.4.0 + MariaDB 12.2.2 in isolated containers,
with daily S3 backups, and a data-importer for external banks.

### Install / Reinstall

1. **Pre-create the two volumes** (required only if re-installing):
   ```bash
   docker volume create batesste-firefly-iii-upload
   docker volume create batesste-firefly-iii-db
   ```

2. **Start the stack** (pulls latest images, preserves volumes):
   ```bash
   docker compose -f batesste-firefly-iii.dc.yml up -d
   ```
   The compose file is at the repo root. Pulls latest images from
   GitHub Releases (pinned by digest).

3. **Expose** via tailscale (`https://snoc-beelink.fold-leaffish.ts.net:1080`):
   `snoc-beelink` runs nginx reverse proxy and tailscale serve; no extra
   config needed.

### Credentials (firewall)

- `.env` → APP_KEY + DB credentials (0644 in repo for convenience;
  move to `/etc/firefly/` with 0600 before production cutover).
- `.importer.env` → Nordigen/Spectre keys (currently unused).
- AWS credentials → Standard location `~/.aws/credentials` (managed via
  dotfiles repo, not duplicated in this repo).
- `.db.env` → `MYSQL_USER/MYSQL_PASSWORD/MYSQL_DATABASE` (root password
  random; see `.db.env`).
- `.backup.env` → `BACKUP_CRON_EXPRESSION`, retention, bucket name,
  compression (gz, parallelism 0).

### Backups

`offen/docker-volume-backup` daily at 23:00 → S3 `batesste-firefly-iii-backups`,
client-side 90-day pruning, gz (0 threads). See `.backup.env`. The backup
container mounts both the upload volume (`batesste-firefly-iii-upload`) and
the datadir volume (`batesste-firefly-iii-db`) as read-only.

### Importing

Data-importer (`fireflyiii/data-importer` on `127.0.0.1:1081`) configured for
Nordigen/Spectre imports. Evidence: 1 request in 30 days (curl probe), no real
usage. Recommendation: drop at cutover.

### Updating

```bash
docker compose -f batesste-firefly-iii.dc.yml down
docker compose -f batesste-firefly-iii.dc.yml pull
docker compose -d -f batesste-firefly-iii.dc.yml up -d --build
```

## Bare-metal migration

### Target State

| Service | Details |
|---------|---------|
| MariaDB | 12.0 from official MariaDB APT repo, bound 127.0.0.1:3306 |
| PHP 8.5 | From packages.sury.org (ondrej PPA frozen/deprecated) |
| Firefly III | v6.7.22 (latest as of 2026-12-20), PHP 8.5+ required |
| Nginx | Existing, vhost `/etc/nginx/sites-available/firefly-iii` |
| Cron | `firefly-cron.timer` → curl `/api/v1/cron/$STATIC_CRON_TOKEN` |
| Backup | `firefly-backup.timer` daily 23:00 → S3 |
| Tailscale | Already configured: `snoc-beelink.fold-leaffish.ts.net:1080` |

### Version Constraints

- Firefly III v6.5+ requires PHP >= 8.5 (6.4.0 is EOL)
- Ubuntu 24.04: PHP 8.3 only in repos, MariaDB 10.11 (too old for 12.2 dump)
- PHP 8.5: `packages.sury.org/php` (verified: php8.5-fpm 8.5.12/8.5.13 built for noble)
- MariaDB: Ubuntu's 10.11 has missing uca1400 collations; use official MariaDB APT repo
  - Install MariaDB 12.0 from `dlm.mariadb.com` (matches current Docker version 12.2.2)
  - Add repo: `curl -LsS https://r.mariadb.com/downloads/mariadb_repo_setup | sudo bash`
  - Or manually: see [MariaDB download page](https://mariadb.org/download/) for Ubuntu 24.04 (noble)

### Data Integrity

All database data preserved in MariaDB container `batesste-firefly-iii-db` volume
(`batesste-firefly-iii-db`). Migration involves:
1. Backing up the MariaDB container dump (gzip, single-transaction)
2. Upgrading schema via `php artisan firefly-iii:upgrade-database`
3. Running `report-integrity` and `correct-database`

### Cutover (~10 min downtime)

1. Final backup dump → sha256 → S3
2. Stop all Docker containers
3. Stop all services (nginx, php8.5-fpm, mariadb)
4. Host MariaDB → port 3306, create database `firefly`
5. Restore backup dump
6. Start services
7. Run artisan upgrade chain (proven in rehearsal)
8. Verify API and UI access via Tailscale

### Post-Cutover

- Keep docker volumes ~30 days for rollback capability
- Drop Docker compose file (keep in git history)
- Retire importer container
- Move secrets from repo to `/etc/firefly/` (0600)
- Update `firefly-finance` skill if needed (no changes needed - API unchanged)
- Verify SimpleFIN sync and Grafana dashboards work

### Risks & Mitigations

- **6.4→6.7 schema jump breaks**: Full rehearsal on clone; `report-integrity`; dump + S3; docker rollback
- **MariaDB 12.2 dump won't import**: Use MariaDB official repo (11.8+ has uca1400); rehearsal import is gate
- **PHP 8.5 from sury.org**: Standard practice; only alternative is EOL 6.4.0
- **Port conflicts**: Pre-check `ss -tlnp`; docker stopped before host services
- **RAM (3.6 GB available)**: New stack (~400-700 MB) vs Docker overhead (net neutral/better)
- **Downtime**: ~10 min, scheduled away from 06:00 sync and 18:00 report
- **SimpleFIN sync**: Idempotent; missed 06:00 run means one late day

### Rehearsal (Zero Production Impact)

Run on clone or before cutover:
1. Backup Docker database (use `firefly` user, not `root`):
   ```bash
   docker exec batesste-firefly-iii-db sh -c \
     'mariadb-dump -ufirefly -p"$MYSQL_PASSWORD" --single-transaction \
      --routines --triggers firefly' | gzip > /var/backups/firefly/pre-migration.sql.gz
   sha256sum /var/backups/firefly/pre-migration.sql.gz
   ```
2. Install PHP 8.5 + MariaDB 12.0 on host:
   ```bash
   # MariaDB from official repo
   curl -LsS https://r.mariadb.com/downloads/mariadb_repo_setup | sudo bash
   sudo apt update && sudo apt install -y mariadb-server
   
   # PHP 8.5 from sury
   sudo curl -fsSLo /usr/share/keyrings/deb.sury.org-php.gpg https://packages.sury.org/php/apt.gpg
   echo "deb [signed-by=/usr/share/keyrings/deb.sury.org-php.gpg] https://packages.sury.org/php/ $(lsb_release -sc) main" \
     | sudo tee /etc/apt/sources.list.d/php-sury.list
   sudo apt update
   sudo apt install -y php8.5-fpm php8.5-{bcmath,intl,curl,zip,gd,xml,mbstring,mysql}
   ```
3. Install Firefly III v6.7.22 release tarball
4. Rehearse schema upgrade and data integrity check
5. Practice migration script

### Files to Commit (feature branch)

- `README.md` - Updated with bare-metal documentation
- `.importer.env` - Removed/unused (drop during cutover)
- `batesste-firefly-iii.dc.yml` - Updated for digest pinning and health checks
- `nginx/sites-available/firefly-iii` - New vhost config
- `systemd/mariadb.service` - New systemd unit
- `systemd/php8.5-fpm.service` - New systemd unit
- `runbook.md` - Migration runbook
- `/var/www/firefly-iii/firefly-migrate.sh` - Cutover script (not git-tracked)

[ref-firefly]: https://docs.firefly-iii.org/
[ref-importer]: https://docs.firefly-iii.org/how-to/data-importer/installation/docker/
[ref-backup]: https://github.com/offen/docker-volume-backup
[ref-aws-s3]: https://aws.amazon.com/s3/
