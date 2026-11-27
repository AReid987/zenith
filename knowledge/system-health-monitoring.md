# System Health Monitoring

Zenith maintains continuous health monitoring across the local fleet.

## Health Check Cycle

**Frequency**: Every 5 minutes via cron  
**Output**: Live status report updated to `/var/zenith/status-report.json`  
**Escalation**: Critical issues written to `/var/zenith/escalation.flag`

## Monitoring Dimensions

### 1. Machine-Level Metrics

**CPU Usage**
```bash
# Per-machine CPU check
top -l 1 | grep "CPU usage"

# Alert threshold: > 80% sustained
# Critical threshold: > 95% sustained
```

**Memory Usage**
```bash
# Available RAM
vm_stat | awk '/free/ {print $3 * 4096 / 1024 / 1024 " MB free"}'

# Alert threshold: < 20% available
# Critical threshold: < 10% available
```

**Disk Usage**
```bash
# Per-machine disk check
df -h | grep -E "(Filesystem|/System/Volumes/Data)"

# Alert threshold: > 85% used
# Critical threshold: > 95% used
```

**Load Average**
```bash
uptime | awk -F'load averages:' '{print $2}'

# Alert threshold: > number of cores
# Critical threshold: > 2x number of cores
```

### 2. Docker-Level Metrics

**Daemon Health**
```bash
docker info > /dev/null 2>&1 && echo "healthy" || echo "CRITICAL: Docker daemon down"
```

**Container Counts**
```bash
# Running containers
docker ps -q | wc -l

# Total containers (including stopped)
docker ps -aq | wc -l
```

**Container Health Status**
```bash
# Health check summary
docker ps --format "{{.Names}}\t{{.Status}}" | grep -E "(unhealthy|restarting)"

# Individual container health
for container in $(docker ps --format "{{.Names}}"); do
  status=$(docker inspect --format='{{.State.Health.Status}}' $container 2>/dev/null || echo "none")
  if [ "$status" != "healthy" ] && [ "$status" != "none" ]; then
    echo "$container: $status"
  fi
done
```

**Resource Usage by Container**
```bash
docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.PIDs}}"
```

### 3. Network Health

**Connectivity**
```bash
# External connectivity
ping -c 3 8.8.8.8 > /dev/null 2>&1 && echo "external: OK" || echo "external: FAIL"

# Aigency Core API
curl -s -o /dev/null -w "%{http_code}" https://api.aigency.core/health
```

**Container Network**
```bash
# Container-to-container connectivity
docker network inspect bridge --format '{{range .Containers}}{{.Name}} {{.IPv4Address}}{{println}}{{end}}'
```

### 4. Task Queue Health

**Queue Depth**
```bash
# Fetch from Aigency Core
curl -s https://api.aigency.core/queue/status | jq '{depth: .local_queue_depth, latency: .avg_routing_latency_ms}'
```

**Processing Rate**
```bash
# Tasks completed in last hour
grep "task_completed" /var/log/zenith/agent.log | grep "$(date -v-1H +%Y-%m-%d-%H)" | wc -l
```

## Status Report Template

```json
{
  "timestamp": "2026-02-23T16:45:00Z",
  "machine": "zenith-primary",
  "status": "healthy|degraded|critical",
  "metrics": {
    "cpu_percent": 45.2,
    "memory_available_mb": 8192,
    "disk_usage_percent": 72,
    "load_average_1m": 2.1
  },
  "docker": {
    "daemon_status": "running",
    "containers_running": 4,
    "containers_total": 6,
    "unhealthy_containers": [],
    "resource_usage": [
      {"name": "gptme-code", "cpu": "12%", "memory": "1.2GB"},
      {"name": "gptme-research", "cpu": "8%", "memory": "0.9GB"}
    ]
  },
  "network": {
    "external": true,
    "api_reachable": true,
    "container_network": true
  },
  "queue": {
    "depth": 12,
    "avg_latency_ms": 850,
    "processing_rate_1h": 47
  },
  "issues": [],
  "escalations": []
}
```

## Health Check Automation

### Cron Schedule

```cron
# System health check - every 5 minutes
*/5 * * * * /Users/antonio-reid/Zenith/scripts/health-check.sh

# Fleet status report - every 15 minutes
*/15 * * * * /Users/antonio-reid/Zenith/scripts/fleet-status.sh

# Idle container cleanup - every 10 minutes
*/10 * * * * /Users/antonio-reid/Zenith/scripts/idle-check.sh

# Daily system report - 9 AM daily
0 9 * * * /Users/antonio-reid/Zenith/scripts/daily-report.sh
```

### Health Check Script

```bash
#!/bin/bash
# health-check.sh - Core health monitoring

REPORT_FILE="/var/zenith/status-report.json"
ESCALATION_FILE="/var/zenith/escalation.flag"
ISSUES=()

# Check machine health
CPU=$(top -l 1 | grep "CPU usage" | awk '{print $3}' | tr -d '%')
MEMORY=$(vm_stat | awk '/free/ {print int($3 * 4096 / 1024 / 1024)}')
DISK=$(df -h / | tail -1 | awk '{print $5}' | tr -d '%')

if [ "$CPU" -gt 95 ]; then
  ISSUES+=("CRITICAL: CPU usage ${CPU}%")
elif [ "$CPU" -gt 80 ]; then
  ISSUES+=("WARNING: CPU usage ${CPU}%")
fi

if [ "$MEMORY" -lt 1024 ]; then
  ISSUES+=("CRITICAL: Low memory ${MEMORY}MB free")
elif [ "$MEMORY" -lt 2048 ]; then
  ISSUES+=("WARNING: Low memory ${MEMORY}MB free")
fi

if [ "$DISK" -gt 95 ]; then
  ISSUES+=("CRITICAL: Disk usage ${DISK}%")
elif [ "$DISK" -gt 85 ]; then
  ISSUES+=("WARNING: Disk usage ${DISK}%")
fi

# Check Docker health
if ! docker info > /dev/null 2>&1; then
  ISSUES+=("CRITICAL: Docker daemon not running")
fi

# Check for unhealthy containers
UNHEALTHY=$(docker ps --format "{{.Names}}" --filter "health=unhealthy")
if [ -n "$UNHEALTHY" ]; then
  ISSUES+=("WARNING: Unhealthy containers: $UNHEALTHY")
fi

# Check queue depth
QUEUE_DEPTH=$(curl -s https://api.aigency.core/queue/depth 2>/dev/null || echo "0")
if [ "$QUEUE_DEPTH" -gt 100 ]; then
  ISSUES+=("CRITICAL: Queue backlog ${QUEUE_DEPTH} tasks")
elif [ "$QUEUE_DEPTH" -gt 50 ]; then
  ISSUES+=("WARNING: Queue backlog ${QUEUE_DEPTH} tasks")
fi

# Generate report
jq -n \
  --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  --arg host "$(hostname)" \
  --argjson cpu "$CPU" \
  --argjson mem "$MEMORY" \
  --argjson disk "$DISK" \
  --argjson issues "$(printf '%s\n' "${ISSUES[@]}" | jq -R . | jq -s .)" \
  '{
    timestamp: $ts,
    machine: $host,
    status: (if ($issues | length) > 0 then "degraded" else "healthy" end),
    metrics: {cpu_percent: $cpu, memory_available_mb: $mem, disk_usage_percent: $disk},
    issues: $issues
  }' > "$REPORT_FILE"

# Escalate if critical issues found
for issue in "${ISSUES[@]}"; do
  if [[ "$issue" == *"CRITICAL"* ]]; then
    echo "$issue" >> "$ESCALATION_FILE"
  fi
done
```

## Escalation Protocol

### Escalation Triggers

| Severity | Conditions | Action |
|----------|-----------|--------|
| **CRITICAL** | Docker daemon down, RAM < 10%, Disk > 95%, Queue > 100 | Immediate flag file + optional notification |
| **WARNING** | High CPU, low memory, unhealthy containers, queue backlog | Logged, monitored, report in daily summary |
| **INFO** | Routine events, successful recoveries | Logged only |

### Flag File Format

```bash
# /var/zenith/escalation.flag
TIMESTAMP: 2026-02-23T16:45:00Z
MACHINE: zenith-primary
SEVERITY: CRITICAL
ISSUE: Docker daemon not responding
CONTEXT: Attempted restart failed, error: "connection refused"
SUGGESTED_ACTION: Manual intervention required
```

### Weekly Report Template

```markdown
# Weekly Fleet Health Report

**Period**: 2026-02-16 to 2026-02-23  
**Generated**: 2026-02-23 09:00 UTC

## Fleet Summary

| Machine | Uptime | Avg CPU | Avg Mem | Issues | Status |
|---------|--------|---------|---------|--------|--------|
| zenith-primary | 99.9% | 45% | 8.2GB | 2 | Healthy |
| zenith-intel-1 | 99.5% | 38% | 6.1GB | 5 | Healthy |
| zenith-intel-2 | 99.7% | 42% | 5.8GB | 3 | Healthy |
| zenith-intel-3 | 98.2% | 51% | 4.2GB | 12 | Degraded |

## Container Activity

- Total containers created: 47
- Total containers destroyed: 43
- Average container lifetime: 4.2 hours
- Idle containers auto-stopped: 38

## Task Processing

- Tasks routed: 1,247
- Average routing latency: 850ms
- Queue depth (current): 12
- Failed routings: 3 (all recovered)

## Issues & Resolutions

| Date | Issue | Resolution |
|------|-------|------------|
| 2026-02-20 | zenith-intel-3 disk space | Cleaned old snapshots, freed 45GB |
| 2026-02-21 | gptme-code-agent unhealthy | Restarted container, restored from snapshot |

## Escalations

None.

## Recommendations

1. Consider adding disk to zenith-intel-3 (currently 82% full)
2. Review gptme-research-agent resource allocation (peak usage 95%)

---
*Report generated by Zenith v1.0*
```

## Quick Reference Commands

```bash
# Immediate health check
./scripts/health-check.sh && cat /var/zenith/status-report.json | jq .

# Check all machines
for host in zenith-primary zenith-intel-1 zenith-intel-2 zenith-intel-3; do
  ssh $host "cat /var/zenith/status-report.json" | jq -r '"\($host): \(.status)"'
done

# View escalation flags
cat /var/zenith/escalation.flag

# Clear escalation (after resolution)
> /var/zenith/escalation.flag
```

## Related
- [Fleet Management](./fleet-management.md) - Container lifecycle operations
- [Cron Loop Structure](./cron-loop-structure.md) - Scheduled automation details
- [Troubleshooting Guide](./troubleshooting.md) - Common issues and fixes
