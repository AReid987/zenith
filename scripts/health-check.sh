#!/bin/bash
# Zenith Health Check Script
# Runs every 5 minutes via cron

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ZENITH_DIR="$(dirname "$SCRIPT_DIR")"
REPORT_FILE="$ZENITH_DIR/state/status-report.json"
ESCALATION_FILE="$ZENITH_DIR/state/escalation.flag"
LOG_FILE="$ZENITH_DIR/logs/health-check.log"
ISSUES=()

# Create directories if needed
mkdir -p "$(dirname "$REPORT_FILE")" "$(dirname "$ESCALATION_FILE")" "$(dirname "$LOG_FILE")"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $1" | tee -a "$LOG_FILE"
}

# Check machine health
check_machine_health() {
    # CPU usage (average over 1 minute)
    CPU=$(top -l 2 | tail -1 | awk '{print $3}' | tr -d '%' || echo "0")
    
    # Memory (available MB)
    MEMORY=$(vm_stat 2>/dev/null | awk '/free/ {print int($3 * 4096 / 1024 / 1024)}' || echo "0")
    
    # Disk usage (%)
    DISK=$(df -h / | tail -1 | awk '{print $5}' | tr -d '%' || echo "0")
    
    # Load average
    LOAD=$(uptime | awk -F'load averages:' '{print $2}' | awk '{print $1}' || echo "0")
    
    log "CPU: ${CPU}%, Memory: ${MEMORY}MB free, Disk: ${DISK}%, Load: $LOAD"
    
    # Check thresholds
    if [[ "$CPU" =~ ^[0-9]+$ ]] && [ "$CPU" -gt 95 ]; then
        ISSUES+=("CRITICAL: CPU usage ${CPU}%")
    elif [[ "$CPU" =~ ^[0-9]+$ ]] && [ "$CPU" -gt 80 ]; then
        ISSUES+=("WARNING: CPU usage ${CPU}%")
    fi
    
    if [[ "$MEMORY" =~ ^[0-9]+$ ]] && [ "$MEMORY" -lt 1024 ]; then
        ISSUES+=("CRITICAL: Low memory ${MEMORY}MB free")
    elif [[ "$MEMORY" =~ ^[0-9]+$ ]] && [ "$MEMORY" -lt 2048 ]; then
        ISSUES+=("WARNING: Low memory ${MEMORY}MB free")
    fi
    
    if [[ "$DISK" =~ ^[0-9]+$ ]] && [ "$DISK" -gt 95 ]; then
        ISSUES+=("CRITICAL: Disk usage ${DISK}%")
    elif [[ "$DISK" =~ ^[0-9]+$ ]] && [ "$DISK" -gt 85 ]; then
        ISSUES+=("WARNING: Disk usage ${DISK}%")
    fi
}

# Check Docker health
check_docker_health() {
    if ! docker info > /dev/null 2>&1; then
        ISSUES+=("CRITICAL: Docker daemon not running")
        return
    fi
    
    # Check for unhealthy containers
    local unhealthy
    unhealthy=$(docker ps --format "{{.Names}}" --filter "health=unhealthy" 2>/dev/null || true)
    if [ -n "$unhealthy" ]; then
        ISSUES+=("WARNING: Unhealthy containers: $unhealthy")
    fi
    
    # Check container count
    local running
    running=$(docker ps -q 2>/dev/null | wc -l | tr -d ' ')
    log "Running containers: $running"
}

# Generate JSON report
generate_report() {
    local timestamp
    timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    
    local status="healthy"
    if printf '%s\n' "${ISSUES[@]}" | grep -q "CRITICAL"; then
        status="critical"
    elif [ ${#ISSUES[@]} -gt 0 ]; then
        status="degraded"
    fi
    
    # Build issues JSON array
    local issues_json="["
    local first=true
    for issue in "${ISSUES[@]}"; do
        if [ "$first" = true ]; then
            first=false
        else
            issues_json+=","
        fi
        issues_json+="\"$issue\""
    done
    issues_json+="]"
    
    cat > "$REPORT_FILE" << EOF
{
    "timestamp": "$timestamp",
    "machine": "$(hostname)",
    "status": "$status",
    "metrics": {
        "cpu_percent": ${CPU:-0},
        "memory_available_mb": ${MEMORY:-0},
        "disk_usage_percent": ${DISK:-0},
        "load_average_1m": ${LOAD:-0}
    },
    "issues": $issues_json
}
EOF
    
    log "Report generated: $status"
}

# Escalate critical issues
escalate_if_needed() {
    for issue in "${ISSUES[@]}"; do
        if [[ "$issue" == *"CRITICAL"* ]]; then
            echo "$(date '+%Y-%m-%d %H:%M:%S') $issue" >> "$ESCALATION_FILE"
            log "ESCALATED: $issue"
        fi
    done
}

# Main execution
main() {
    log "=== Health Check Started ==="
    
    check_machine_health
    check_docker_health
    generate_report
    escalate_if_needed
    
    if [ ${#ISSUES[@]} -eq 0 ]; then
        log "All systems healthy"
    else
        log "Issues found: ${#ISSUES[@]}"
    fi
    
    log "=== Health Check Complete ==="
}

main "$@"
