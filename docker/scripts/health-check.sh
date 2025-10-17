#!/usr/bin/env bash
#
# OpenCVE Health Monitoring Script
#
# This script checks the health status of the OpenCVE system including:
# - Docker containers running status
# - Airflow DAG pause status
# - Git lock files
# - Last successful DAG run
# - PostgreSQL connection and settings
#
# Usage:
#   ./health-check.sh [--json] [--quiet]
#
# Options:
#   --json          Output in JSON format
#   --quiet         Only output errors (exit code 0 = healthy, non-zero = issues)
#   --prometheus    Output in Prometheus format for monitoring integration
#

set -euo pipefail

# Configuration
COMPOSE_PROJECT="opencve"
DAG_NAME="opencve"
MAX_DAG_RUN_AGE_MINUTES=90  # Alert if last run was more than 90 minutes ago

# Output mode
OUTPUT_MODE="text"
QUIET=false

# Health status
HEALTH_STATUS=0  # 0 = healthy, non-zero = issues
ISSUES=()

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Parse arguments
while [[ $# -gt 0 ]]; do
  case $1 in
    --json)
      OUTPUT_MODE="json"
      shift
      ;;
    --prometheus)
      OUTPUT_MODE="prometheus"
      shift
      ;;
    --quiet)
      QUIET=true
      shift
      ;;
    -h|--help)
      head -n 18 "$0" | tail -n +2 | sed 's/^# //'
      exit 0
      ;;
    *)
      echo "Error: Unknown option $1" >&2
      echo "Use --help for usage information"
      exit 1
      ;;
  esac
done

# Helper functions
log_header() {
  if [ "$QUIET" = false ] && [ "$OUTPUT_MODE" = "text" ]; then
    echo -e "${BLUE}=== $1 ===${NC}"
  fi
}

log_ok() {
  if [ "$QUIET" = false ] && [ "$OUTPUT_MODE" = "text" ]; then
    echo -e "${GREEN}✓${NC} $1"
  fi
}

log_warning() {
  if [ "$OUTPUT_MODE" = "text" ]; then
    echo -e "${YELLOW}⚠${NC} $1"
  fi
  ISSUES+=("WARNING: $1")
}

log_error() {
  if [ "$OUTPUT_MODE" = "text" ]; then
    echo -e "${RED}✗${NC} $1"
  fi
  ISSUES+=("ERROR: $1")
  HEALTH_STATUS=1
}

# Check 1: Docker containers
log_header "Docker Containers"

CONTAINERS=(
  "opencve-airflow-scheduler-1"
  "opencve-airflow-worker-1"
  "opencve-airflow-webserver-1"
  "opencve-postgres-1"
  "opencve-redis-1"
  "opencve-webserver-1"
  "opencve-nginx-1"
)

ALL_RUNNING=true
for container in "${CONTAINERS[@]}"; do
  if docker ps --format '{{.Names}}' | grep -q "^${container}$"; then
    HEALTH=$(docker inspect --format='{{.State.Health.Status}}' "$container" 2>/dev/null || echo "no-healthcheck")
    if [ "$HEALTH" = "healthy" ]; then
      log_ok "$container is running and healthy"
    elif [ "$HEALTH" = "no-healthcheck" ]; then
      log_ok "$container is running (no healthcheck configured)"
    else
      log_warning "$container is running but health status is: $HEALTH"
      ALL_RUNNING=false
    fi
  else
    log_error "$container is not running"
    ALL_RUNNING=false
  fi
done

# Check 2: Airflow DAG pause status
log_header "Airflow DAG Status"

DAG_INFO=$(docker exec opencve-airflow-webserver-1 airflow dags list 2>/dev/null | grep "$DAG_NAME" || echo "")

if [ -n "$DAG_INFO" ]; then
  DAG_PAUSED=$(echo "$DAG_INFO" | awk '{print $NF}')
  if [ "$DAG_PAUSED" = "False" ]; then
    log_ok "DAG '$DAG_NAME' is active (not paused)"
  elif [ "$DAG_PAUSED" = "True" ]; then
    log_error "DAG '$DAG_NAME' is PAUSED - no updates will run!"
  else
    log_warning "DAG pause status unclear: $DAG_INFO"
  fi
else
  log_warning "Could not find DAG '$DAG_NAME'"
  DAG_PAUSED="unknown"
fi

# Check 3: Git lock files
log_header "Git Lock Files"

LOCK_FILES=$(docker exec opencve-airflow-worker-1 find /home/airflow/repositories -name "*.lock" -type f 2>/dev/null || true)

if [ -z "$LOCK_FILES" ]; then
  log_ok "No git lock files found"
else
  LOCK_COUNT=$(echo "$LOCK_FILES" | wc -l)
  log_warning "Found $LOCK_COUNT git lock file(s) - may block updates"
  if [ "$OUTPUT_MODE" = "text" ] && [ "$QUIET" = false ]; then
    echo "$LOCK_FILES" | sed 's/^/    /'
  fi
fi

# Check 4: Last successful DAG run
log_header "Last Successful DAG Run"

LAST_RUN=$(docker exec opencve-airflow-webserver-1 airflow dags list-runs -d "$DAG_NAME" --state success --output table 2>/dev/null | sed -n '3p' || echo "")

if [ -n "$LAST_RUN" ] && [ "$LAST_RUN" != "dag_id"* ]; then
  LAST_RUN_TIME=$(echo "$LAST_RUN" | awk '{print $4}')
  LAST_RUN_END=$(echo "$LAST_RUN" | awk '{print $6}')

  # Calculate age of last run
  if LAST_RUN_EPOCH=$(date -d "$LAST_RUN_END" +%s 2>/dev/null); then
    NOW_EPOCH=$(date +%s)
    AGE_MINUTES=$(( (NOW_EPOCH - LAST_RUN_EPOCH) / 60 ))

    if [ "$AGE_MINUTES" -lt "$MAX_DAG_RUN_AGE_MINUTES" ]; then
      log_ok "Last successful run was $AGE_MINUTES minutes ago (execution: $LAST_RUN_TIME)"
    else
      log_warning "Last successful run was $AGE_MINUTES minutes ago (execution: $LAST_RUN_TIME) - expected < $MAX_DAG_RUN_AGE_MINUTES minutes"
    fi
  else
    log_warning "Could not parse last run time: $LAST_RUN_END"
    AGE_MINUTES=0
  fi
else
  log_error "Could not find any successful DAG runs"
  AGE_MINUTES=0
fi

# Check 5: PostgreSQL connection and settings
log_header "PostgreSQL Database"

if docker exec opencve-postgres-1 pg_isready -U opencve >/dev/null 2>&1; then
  log_ok "PostgreSQL is accepting connections"

  # Check idle timeout setting
  TIMEOUT=$(docker exec opencve-postgres-1 psql -U opencve -d opencve -t -c "SHOW idle_in_transaction_session_timeout;" 2>/dev/null | tr -d ' ' || echo "unknown")

  if [ "$TIMEOUT" = "1min" ] || [ "$TIMEOUT" = "60s" ]; then
    log_ok "idle_in_transaction_session_timeout is set to $TIMEOUT"
  else
    log_warning "idle_in_transaction_session_timeout is $TIMEOUT (expected 1min/60s)"
  fi
else
  log_error "PostgreSQL is not accepting connections"
fi

# Check 6: Recent CVE count
log_header "Database Activity"

CVE_COUNT=$(docker exec opencve-postgres-1 psql -U opencve -d opencve -t -c "SELECT COUNT(*) FROM opencve_cves WHERE created_at > NOW() - INTERVAL '24 hours';" 2>/dev/null | tr -d ' ' || echo "0")

if [ "$CVE_COUNT" -gt 0 ]; then
  log_ok "Found $CVE_COUNT CVE(s) imported in the last 24 hours"
elif [ "$CVE_COUNT" = "0" ]; then
  log_warning "No CVEs imported in the last 24 hours"
else
  log_error "Could not query database for recent CVEs"
fi

# Output results
echo

if [ "$OUTPUT_MODE" = "json" ]; then
  # JSON output
  ISSUES_JSON=$(printf '%s\n' "${ISSUES[@]}" | jq -R . | jq -s .)
  cat <<EOF
{
  "status": $([ $HEALTH_STATUS -eq 0 ] && echo '"healthy"' || echo '"unhealthy"'),
  "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "checks": {
    "containers_running": $([ "$ALL_RUNNING" = true ] && echo "true" || echo "false"),
    "dag_active": $([ "$DAG_PAUSED" = "False" ] && echo "true" || echo "false"),
    "git_lock_files": $([ -z "$LOCK_FILES" ] && echo "0" || echo "$LOCK_COUNT"),
    "last_run_age_minutes": ${AGE_MINUTES:-null},
    "recent_cves_count": ${CVE_COUNT:-0}
  },
  "issues": $ISSUES_JSON
}
EOF
elif [ "$OUTPUT_MODE" = "prometheus" ]; then
  # Prometheus metrics output
  echo "# HELP opencve_health_status Overall health status (0=healthy, 1=unhealthy)"
  echo "# TYPE opencve_health_status gauge"
  echo "opencve_health_status $HEALTH_STATUS"
  echo
  echo "# HELP opencve_containers_running Number of expected containers running"
  echo "# TYPE opencve_containers_running gauge"
  RUNNING_COUNT=$(docker ps --filter "name=opencve-" --format '{{.Names}}' | wc -l)
  echo "opencve_containers_running $RUNNING_COUNT"
  echo
  echo "# HELP opencve_dag_paused DAG pause status (0=active, 1=paused)"
  echo "# TYPE opencve_dag_paused gauge"
  echo "opencve_dag_paused $([ "$DAG_PAUSED" = "True" ] && echo "1" || echo "0")"
  echo
  echo "# HELP opencve_git_lock_files Number of git lock files found"
  echo "# TYPE opencve_git_lock_files gauge"
  echo "opencve_git_lock_files $([ -z "$LOCK_FILES" ] && echo "0" || echo "$LOCK_COUNT")"
  echo
  echo "# HELP opencve_last_run_age_minutes Age of last successful DAG run in minutes"
  echo "# TYPE opencve_last_run_age_minutes gauge"
  echo "opencve_last_run_age_minutes ${AGE_MINUTES:-0}"
  echo
  echo "# HELP opencve_recent_cves_count CVEs imported in last 24 hours"
  echo "# TYPE opencve_recent_cves_count gauge"
  echo "opencve_recent_cves_count ${CVE_COUNT:-0}"
else
  # Text summary
  if [ $HEALTH_STATUS -eq 0 ]; then
    echo -e "${GREEN}=== SYSTEM HEALTHY ===${NC}"
    if [ "$QUIET" = false ]; then
      echo "All checks passed successfully."
    fi
  else
    echo -e "${RED}=== SYSTEM UNHEALTHY ===${NC}"
    echo "Found ${#ISSUES[@]} issue(s):"
    for issue in "${ISSUES[@]}"; do
      echo "  - $issue"
    done
    echo
    echo "Recommended actions:"
    if [ "$DAG_PAUSED" = "True" ]; then
      echo "  1. Unpause the DAG: docker exec opencve-airflow-webserver-1 airflow dags unpause opencve"
    fi
    if [ -n "$LOCK_FILES" ]; then
      echo "  2. Clean git lock files: /root/opencve/docker/scripts/cleanup-git-locks.sh"
    fi
    if [ "$ALL_RUNNING" = false ]; then
      echo "  3. Restart containers: cd /root/opencve/docker && docker compose restart"
    fi
  fi
fi

exit $HEALTH_STATUS
