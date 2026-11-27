#!/bin/bash
# Zenith Idle Container Check
# Runs every 10 minutes via cron

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ZENITH_DIR="$(dirname "$SCRIPT_DIR")"
LOG_FILE="$ZENITH_DIR/logs/idle-check.log"
STOPPED_LOG="$ZENITH_DIR/state/stopped-containers.log"

mkdir -p "$(dirname "$LOG_FILE")" "$(dirname "$STOPPED_LOG")"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $1" | tee -a "$LOG_FILE"
}

log "=== Idle Check Started ==="

# Skip if Docker not running
if ! docker info > /dev/null 2>&1; then
    log "Docker not running, skipping"
    exit 0
fi

# Check each running container
docker ps --format "{{.Names}}" | grep "^gptme-" | while read -r container; do
    # Get CPU usage (percent)
    cpu_raw=$(docker stats --no-stream --format "{{.CPUPerc}}" "$container" 2>/dev/null || echo "0%")
    cpu=$(echo "$cpu_raw" | tr -d '%' | cut -d. -f1)
    
    # Check if numeric and < 1%
    if [[ "$cpu" =~ ^[0-9]+$ ]] && [ "$cpu" -lt 1 ]; then
        # Check last log activity (15 minutes)
        recent_logs=$(docker logs --since 15m "$container" 2>&1 | wc -l | tr -d ' ')
        
        if [ "$recent_logs" -eq 0 ]; then
            log "Stopping idle container: $container (CPU: ${cpu}%, no logs for 15m)"
            docker stop "$container" >> "$LOG_FILE" 2>&1
            echo "$(date '+%Y-%m-%d %H:%M:%S') $container" >> "$STOPPED_LOG"
            log "Container $container stopped"
        fi
    fi
done

log "=== Idle Check Complete ==="
