# DEPRECATED

This repository is **deprecated** as of 2026-12-20.

Firefly III no longer runs from this repo's Docker Compose stack. It was
migrated to bare-metal on `snoc-beelink` (nginx + php8.5-fpm + host
MariaDB, app at `/var/www/firefly-iii`), and all operational notes now
live in the `batesste-homesetup` repo under `firefly-iii/`.

## What stays here

- **History**: the Docker Compose definition (`batesste-firefly-iii.dc.yml`),
  import configs, CI workflows, and the migration documentation.
- **Rollback reference**: the Docker stack was stopped (not deleted) during
  the cutover; its volumes (`batesste-firefly-iii-db`,
  `batesste-firefly-iii-upload`) are kept for rollback.

## Rollback caveats

- Host MariaDB now owns port 3306 and nginx owns port 1080 — stop both
  before starting the old stack.
- Fix `TZ=Canada/Mountain` → `TZ=America/Edmonton` in `.env` and
  `.importer.env` first: `Canada/Mountain` is not a valid IANA timezone
  and breaks Firefly III 6.7+ with "Unknown or bad timezone" (it was
  baked into the database's `_tz` columns and caused 500s after the
  migration; fixed 2026-12-20).
- Do not trust the S3 backup container's upload (it was failing on a
  stale key); verify backups with `aws s3 ls` against the bucket.