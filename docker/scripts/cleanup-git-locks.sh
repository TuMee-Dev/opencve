#!/usr/bin/env bash
#
# OpenCVE Git Lock File Cleanup Script
#
# This script removes stale git lock files that can block Airflow DAG runs.
# It should be run when git operations are stuck or as a preventive measure.
#
# Usage:
#   ./cleanup-git-locks.sh [--dry-run] [--max-age MINUTES]
#
# Options:
#   --dry-run       Show what would be deleted without actually deleting
#   --max-age       Only delete lock files older than N minutes (default: 60)
#

set -euo pipefail

# Configuration
CONTAINER_NAME="opencve-airflow-worker-1"
REPO_PATH="/home/airflow/repositories"
DEFAULT_MAX_AGE_MINUTES=60
DRY_RUN=false
MAX_AGE_MINUTES=$DEFAULT_MAX_AGE_MINUTES

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Parse arguments
while [[ $# -gt 0 ]]; do
  case $1 in
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    --max-age)
      MAX_AGE_MINUTES="$2"
      shift 2
      ;;
    -h|--help)
      head -n 15 "$0" | tail -n +2 | sed 's/^# //'
      exit 0
      ;;
    *)
      echo -e "${RED}Error: Unknown option $1${NC}" >&2
      echo "Use --help for usage information"
      exit 1
      ;;
  esac
done

echo "=================================================="
echo "OpenCVE Git Lock File Cleanup"
echo "=================================================="
echo "Container: $CONTAINER_NAME"
echo "Repository path: $REPO_PATH"
echo "Max age: $MAX_AGE_MINUTES minutes"
echo "Dry run: $DRY_RUN"
echo "=================================================="
echo

# Check if container is running
if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
  echo -e "${RED}Error: Container $CONTAINER_NAME is not running${NC}" >&2
  exit 1
fi

# Find git lock files
echo "Searching for git lock files..."
LOCK_FILES=$(docker exec "$CONTAINER_NAME" find "$REPO_PATH" -name "*.lock" -type f 2>/dev/null || true)

if [ -z "$LOCK_FILES" ]; then
  echo -e "${GREEN}No lock files found. System is clean!${NC}"
  exit 0
fi

echo -e "${YELLOW}Found lock files:${NC}"
echo "$LOCK_FILES"
echo

# Process each lock file
DELETED_COUNT=0
SKIPPED_COUNT=0

while IFS= read -r lock_file; do
  # Get file age in minutes
  FILE_AGE=$(docker exec "$CONTAINER_NAME" find "$lock_file" -mmin +$MAX_AGE_MINUTES 2>/dev/null || echo "")

  if [ -n "$FILE_AGE" ]; then
    # File is older than max age
    LAST_MODIFIED=$(docker exec "$CONTAINER_NAME" stat -c '%y' "$lock_file" 2>/dev/null || echo "unknown")

    if [ "$DRY_RUN" = true ]; then
      echo -e "${YELLOW}[DRY RUN] Would delete:${NC} $lock_file (last modified: $LAST_MODIFIED)"
    else
      echo -e "${RED}Deleting:${NC} $lock_file (last modified: $LAST_MODIFIED)"
      docker exec "$CONTAINER_NAME" rm -f "$lock_file"
    fi
    ((DELETED_COUNT++))
  else
    # File is newer than max age
    echo -e "${GREEN}Skipping:${NC} $lock_file (too recent, less than $MAX_AGE_MINUTES minutes old)"
    ((SKIPPED_COUNT++))
  fi
done <<< "$LOCK_FILES"

echo
echo "=================================================="
echo "Summary:"
if [ "$DRY_RUN" = true ]; then
  echo "  Would delete: $DELETED_COUNT lock file(s)"
else
  echo "  Deleted: $DELETED_COUNT lock file(s)"
fi
echo "  Skipped: $SKIPPED_COUNT lock file(s) (too recent)"
echo "=================================================="

if [ "$DRY_RUN" = true ] && [ "$DELETED_COUNT" -gt 0 ]; then
  echo
  echo -e "${YELLOW}This was a dry run. Run without --dry-run to actually delete files.${NC}"
fi

if [ "$DRY_RUN" = false ] && [ "$DELETED_COUNT" -gt 0 ]; then
  echo
  echo -e "${GREEN}Cleanup complete! You may need to unpause the Airflow DAG if it was paused:${NC}"
  echo "  docker exec opencve-airflow-webserver-1 airflow dags unpause opencve"
fi
