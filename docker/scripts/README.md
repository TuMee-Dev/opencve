# OpenCVE Maintenance Scripts

This directory contains utility scripts for monitoring and maintaining the OpenCVE deployment.

## Scripts

### health-check.sh

Comprehensive health monitoring script that checks the status of all OpenCVE components.

**Usage:**
```bash
./health-check.sh [--json] [--quiet] [--prometheus]
```

**Options:**
- `--json` - Output results in JSON format
- `--quiet` - Only output errors (exit code 0 = healthy, non-zero = issues)
- `--prometheus` - Output metrics in Prometheus format for monitoring integration

**What it checks:**
1. Docker container status (running and healthy)
2. Airflow DAG pause status
3. Git lock files in repositories
4. Last successful DAG run age
5. PostgreSQL connection and timeout settings
6. Recent CVE import activity (last 24 hours)

**Examples:**
```bash
# Standard health check
./health-check.sh

# JSON output for automation
./health-check.sh --json

# Use in monitoring systems
if ! ./health-check.sh --quiet; then
  echo "OpenCVE is unhealthy!"
  exit 1
fi

# Prometheus metrics endpoint
./health-check.sh --prometheus > /var/lib/node_exporter/textfile_collector/opencve.prom
```

**Exit codes:**
- 0: All checks passed, system is healthy
- Non-zero: One or more issues detected

### cleanup-git-locks.sh

Emergency cleanup script for removing stale git lock files that can block Airflow DAG runs.

**Usage:**
```bash
./cleanup-git-locks.sh [--dry-run] [--max-age MINUTES]
```

**Options:**
- `--dry-run` - Show what would be deleted without actually deleting
- `--max-age MINUTES` - Only delete lock files older than N minutes (default: 60)

**What it does:**
1. Searches for `*.lock` files in the Airflow repositories directory
2. Checks file age and only removes files older than the specified threshold
3. Provides detailed output of what was deleted or skipped
4. Reminds you to unpause the DAG if needed

**Examples:**
```bash
# Preview what would be cleaned up
./cleanup-git-locks.sh --dry-run

# Clean up lock files older than 30 minutes
./cleanup-git-locks.sh --max-age 30

# Clean up lock files older than 1 hour (default)
./cleanup-git-locks.sh
```

**When to use:**
- When git operations are stuck or timing out
- After manually stopping Airflow workers during git operations
- As a preventive measure if you suspect lock file issues

## Automation Recommendations

### Cron Job for Health Monitoring

Add to crontab to monitor OpenCVE every 5 minutes:

```bash
*/5 * * * * /root/opencve/docker/scripts/health-check.sh --quiet || echo "OpenCVE health check failed at $(date)" | mail -s "OpenCVE Alert" admin@example.com
```

### SystemD Service for Monitoring

Create `/etc/systemd/system/opencve-healthcheck.timer`:

```ini
[Unit]
Description=OpenCVE Health Check Timer

[Timer]
OnBootSec=5min
OnUnitActiveSec=5min

[Install]
WantedBy=timers.target
```

Create `/etc/systemd/system/opencve-healthcheck.service`:

```ini
[Unit]
Description=OpenCVE Health Check
After=docker.service

[Service]
Type=oneshot
ExecStart=/root/opencve/docker/scripts/health-check.sh --quiet
StandardOutput=journal
StandardError=journal
```

Enable and start:
```bash
systemctl daemon-reload
systemctl enable opencve-healthcheck.timer
systemctl start opencve-healthcheck.timer
```

### Prometheus Integration

If using Prometheus for monitoring, you can expose the health metrics:

1. Create a cron job to update metrics:
```bash
*/1 * * * * /root/opencve/docker/scripts/health-check.sh --prometheus > /var/lib/node_exporter/textfile_collector/opencve.prom
```

2. Metrics exposed:
   - `opencve_health_status` - Overall health (0=healthy, 1=unhealthy)
   - `opencve_containers_running` - Number of containers running
   - `opencve_dag_paused` - DAG pause status (0=active, 1=paused)
   - `opencve_git_lock_files` - Number of git lock files found
   - `opencve_last_run_age_minutes` - Age of last successful run
   - `opencve_recent_cves_count` - CVEs imported in last 24 hours

3. Example Prometheus alerts:
```yaml
groups:
  - name: opencve
    interval: 1m
    rules:
      - alert: OpenCVEUnhealthy
        expr: opencve_health_status > 0
        for: 5m
        annotations:
          summary: "OpenCVE system is unhealthy"

      - alert: OpenCVEDAGPaused
        expr: opencve_dag_paused > 0
        for: 5m
        annotations:
          summary: "OpenCVE Airflow DAG is paused"

      - alert: OpenCVENoRecentImports
        expr: opencve_recent_cves_count == 0
        for: 6h
        annotations:
          summary: "No CVEs imported in last 24 hours"
```

## Troubleshooting

### Common Issues

**Issue: DAG is paused**
```bash
# Unpause the DAG
docker exec opencve-airflow-webserver-1 airflow dags unpause opencve
```

**Issue: Git lock files blocking updates**
```bash
# Clean up stale lock files
./cleanup-git-locks.sh

# Then unpause the DAG if needed
docker exec opencve-airflow-webserver-1 airflow dags unpause opencve
```

**Issue: Containers not running after reboot**
```bash
# Check if containers are set to auto-restart
docker ps -a --filter name=opencve

# Start all OpenCVE containers
cd /root/opencve/docker
docker compose up -d
```

**Issue: PostgreSQL timeout issues**
```bash
# Verify timeout is set correctly
docker exec opencve-postgres-1 psql -U opencve -d opencve -c "SHOW idle_in_transaction_session_timeout;"

# Should show: 1min or 60s
```

## Support

For more information about OpenCVE, see:
- Official documentation: https://docs.opencve.io/
- GitHub repository: https://github.com/opencve/opencve

For issues specific to this deployment, check the logs:
```bash
# Scheduler logs
docker logs opencve-airflow-scheduler-1 --tail 100

# Worker logs
docker logs opencve-airflow-worker-1 --tail 100

# Database logs
docker logs opencve-postgres-1 --tail 100
```
