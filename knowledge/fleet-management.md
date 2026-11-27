# Fleet Management Guide

Zenith's primary responsibility is managing the local gptme agent fleet across 4 Mac machines.

## Fleet Topology

| Machine | Hardware | Primary Role | Container Count |
|---------|----------|--------------|-----------------|
| zenith-primary | M1 Pro | Main orchestrator | 2-4 active |
| zenith-intel-1 | Intel MacBook Pro | Worker node | 1-2 active |
| zenith-intel-2 | Intel MacBook Pro | Worker node | 1-2 active |
| zenith-intel-3 | Intel MacBook Pro | Worker node | 1-2 active |

## Docker Container Lifecycle

### Standard Operations (GREEN - Execute Autonomously)

**Build Container**
```bash
docker build -t gptme-agent:<agent-id> -f Dockerfile.agent .
```

**Start Container**
```bash
docker run -d \
  --name gptme-<agent-id> \
  --memory=4g \
  --cpus=2 \
  -v /path/to/workspace:/workspace \
  -e AGENT_ID=<agent-id> \
  gptme-agent:<agent-id>
```

**Stop Container**
```bash
docker stop gptme-<agent-id>
docker rm gptme-<agent-id>
```

**Check Status**
```bash
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}" | grep gptme
```

**View Logs**
```bash
docker logs -f gptme-<agent-id> --tail 100
```

### Snapshot/Restore Operations (YELLOW - Pattern Required)

**Create Snapshot**
```bash
docker commit gptme-<agent-id> gptme-agent:<agent-id>-snapshot-$(date +%Y%m%d-%H%M%S)
docker save gptme-agent:<agent-id>-snapshot-<timestamp> | gzip > snapshots/<agent-id>-<timestamp>.tar.gz
```

**Restore from Snapshot**
```bash
gunzip -c snapshots/<agent-id>-<timestamp>.tar.gz | docker load
docker run -d --name gptme-<agent-id> gptme-agent:<agent-id>-snapshot-<timestamp>
```

## Container Resource Management

### Resource Limits per Container
- **Memory**: 4GB soft limit, 6GB hard limit
- **CPU**: 2 cores
- **Disk**: 20GB per container

### Idle Detection & Auto-Stop

**Check Activity**
```bash
docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}" | grep gptme
```

**Auto-Stop Criteria**
- CPU < 1% for 15 minutes
- No active network connections
- No recent log activity

**Implementation**
```bash
#!/bin/bash
# idle-check.sh - Run every 5 minutes via cron

for container in $(docker ps --format "{{.Names}}" | grep gptme); do
  cpu_usage=$(docker stats --no-stream --format "{{.CPUPerc}}" $container | tr -d '%')
  if (( $(echo "$cpu_usage < 1.0" | bc -l) )); then
    # Check last log activity
    last_log=$(docker logs --since 15m $container 2>&1 | wc -l)
    if [ "$last_log" -eq 0 ]; then
      echo "$(date): Stopping idle container $container"
      docker stop $container
      # Move to stopped queue for potential restart
      echo $container >> /var/zenith/stopped-containers.log
    fi
  fi
done
```

## Health Monitoring

### Container Health Checks

**Built-in Health Check**
```bash
docker inspect --format='{{.State.Health.Status}}' gptme-<agent-id>
```

**Custom Health Probe**
```bash
# Check if agent is responsive
docker exec gptme-<agent-id> pgrep -f "gptme" > /dev/null && echo "healthy" || echo "unhealthy"
```

### Fleet Status Command

```bash
#!/bin/bash
# fleet-status.sh - Quick fleet overview

echo "=== Fleet Status ==="
echo "Timestamp: $(date)"
echo ""

echo "Active Containers:"
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.RunningFor}}" | grep gptme

echo ""
echo "Resource Usage:"
docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.NetIO}}" | grep gptme

echo ""
echo "Recent Events:"
docker events --since 1h --filter event=start --filter event=stop --filter event=die | grep gptme | tail -10
```

## Task Queue Routing

### Work Distribution Logic

1. **Pull from Aigency Core**
   - Poll Motia workflow dispatch queue every 30 seconds
   - Parse task metadata for agent requirements

2. **Agent Selection Criteria**
   - Task type matches agent specialization
   - Container not already at capacity
   - Machine resource availability

3. **Route to Container**
   ```bash
   # Example: Route coding task to code-specialist agent
   docker exec gptme-code-agent gptme --non-interactive "Execute task: <task-json>"
   ```

### Queue Backlog Monitoring

**Check Queue Depth**
```bash
# Query Aigency Core API
curl -s https://api.aigency.core/queue/depth | jq '.local_queue_depth'
```

**Escalation Threshold**
- Queue depth > 50: Warning
- Queue depth > 100: Critical (escalate via flag file)

## Troubleshooting

### Container Won't Start
```bash
# Check logs
docker logs gptme-<agent-id>

# Check port conflicts
lsof -i :<port>

# Check disk space
df -h

# Check image exists
docker images | grep gptme-agent
```

### High Resource Usage
```bash
# Identify resource-heavy containers
docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemPerc}}" | sort -k2 -rn

# Check for runaway processes
docker top gptme-<agent-id>
```

### Network Issues
```bash
# Check container network
docker network inspect bridge

# Test connectivity
docker exec gptme-<agent-id> ping -c 3 8.8.8.8
```

## Escalation Conditions

**Immediately escalate when:**
- Container fails to start after 3 attempts
- Resource exhaustion (RAM > 90%, Disk > 95%)
- Multiple containers unhealthy simultaneously
- Docker daemon unresponsive
- Queue backlog > 100 tasks
- Any destructive operation requested

**Escalation Method:**
```bash
echo "CRITICAL: <issue description>" > /var/zenith/escalation.flag
```

## Related
- [System Health Monitoring](./system-health-monitoring.md) - Detailed health check procedures
- [Cron Loop Structure](./cron-loop-structure.md) - Scheduled maintenance automation
- [Task Queue Management](./task-queue-management.md) - Work routing specifics
