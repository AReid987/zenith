#!/bin/bash
# Zenith Daily Report Generator
# Runs daily at 9AM via cron

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ZENITH_DIR="$(dirname "$SCRIPT_DIR")"
LOG_FILE="$ZENITH_DIR/logs/daily-report.log"
REPORT_FILE="$ZENITH_DIR/journal/daily-report-$(date +%Y-%m-%d).md"

mkdir -p "$(dirname "$LOG_FILE")" "$(dirname "$REPORT_FILE")"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $1" | tee -a "$LOG_FILE"
}

log "=== Daily Report Generation Started ==="

# Generate report
cat > "$REPORT_FILE" << EOF
# Zenith Daily Report - $(date +%Y-%m-%d)

**Generated**: $(date -u +%Y-%m-%dT%H:%M:%SZ)  
**Machine**: $(hostname)

## Fleet Summary

| Metric | Value |
|--------|-------|
| Uptime | $(uptime | awk '{print $3,$4}' | tr -d ',') |
| Docker Status | $(docker info > /dev/null 2>&1 && echo "Running" || echo "Not Running") |
| Running Containers | $(docker ps -q 2>/dev/null | wc -l | tr -d ' ') |
| Total Containers | $(docker ps -aq 2>/dev/null | wc -l | tr -d ' ') |

## System Resources

| Resource | Usage |
|----------|-------|
| CPU Load | $(uptime | awk -F'load averages:' '{print $2}') |
| Memory | $(vm_stat 2>/dev/null | awk '/free/ {printf "%.1f GB free", $3 * 4096 / 1024 / 1024 / 1024}' || echo "N/A") |
| Disk | $(df -h / | tail -1 | awk '{print $5 " used (" $4 " free)"}') |

## Container Activity (Last 24h)

$(docker ps -a --filter "since=$(date -v-1d +%Y-%m-%d)" --format "- {{.Names}}: {{.Status}}" 2>/dev/null || echo "No recent activity")

## Issues & Escalations

$(if [ -f "$ZENITH_DIR/state/escalation.flag" ] && [ -s "$ZENITH_DIR/state/escalation.flag" ]; then
    echo "Active escalations:"
    cat "$ZENITH_DIR/state/escalation.flag" | tail -10 | sed 's/^/- /'
else
    echo "No active escalations."
fi)

## Notes

- Report generated automatically by Zenith
- For questions, contact Antonio Reid

---
*End of Report*
EOF

log "Report saved to: $REPORT_FILE"

# Clear old escalation flags (keep last 7 days)
find "$ZENITH_DIR/state" -name "escalation.flag" -mtime +7 -delete 2>/dev/null || true

log "=== Daily Report Generation Complete ==="
