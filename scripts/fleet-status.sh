#!/bin/bash
# Zenith Fleet Status Script
# Runs every 15 minutes via cron

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ZENITH_DIR="$(dirname "$SCRIPT_DIR")"
LOG_FILE="$ZENITH_DIR/logs/fleet-status.log"

mkdir -p "$(dirname "$LOG_FILE")"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $1" | tee -a "$LOG_FILE"
}

log "=== Fleet Status Check ==="
log "Timestamp: $(date)"

# Local machine status only (other 3 machines not ready yet)
log "Machine: $(hostname)"

# Docker status
if docker info > /dev/null 2>&1; then
    log "Docker: Running"
    
    # Active containers
    local containers
    containers=$(docker ps --format "{{.Names}}\t{{.Status}}\t{{.RunningFor}}" 2>/dev/null || echo "None")
    log "Active containers:"
    echo "$containers" | while read -r line; do
        log "  $line"
    done
    
    # Resource usage
    log "Resource usage:"
    docker stats --no-stream --format "  {{.Name}}: CPU={{.CPUPerc}}, MEM={{.MemUsage}}" 2>/dev/null | grep -v "^  $:" || log "  No active containers"
else
    log "Docker: NOT RUNNING"
fi

# Check for escalation flags
ESCALATION_FILE="$ZENITH_DIR/state/escalation.flag"
if [ -f "$ESCALATION_FILE" ] && [ -s "$ESCALATION_FILE" ]; then
    log "WARNING: Active escalation flags:"
    tail -5 "$ESCALATION_FILE" | while read -r line; do
        log "  $line"
    done
fi

log "=== Fleet Status Complete ==="
