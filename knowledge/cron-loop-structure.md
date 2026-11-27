# Cron Loop Structure

Zenith's autonomous operation is driven by scheduled cron loops that maintain fleet health and process tasks.

## Loop Architecture

### Primary Loops

| Loop | Frequency | Purpose | Script |
|------|-----------|---------|--------|
| Health Check | 5 min | Monitor machine/docker health | health-check.sh |
| Fleet Status | 15 min | Generate fleet-wide status | fleet-status.sh |
| Idle Cleanup | 10 min | Stop idle containers | idle-check.sh |
| Task Router | 1 min | Pull and route work from Aigency Core | task-router.sh |
| Daily Report | Daily 9AM | Generate summary report | daily-report.sh |

### Loop Execution Flow

1. health-check.sh runs every 5 minutes
   - Collects machine metrics (CPU, RAM, Disk)
   - Checks Docker daemon status
   - Validates container health
   - Updates status-report.json
   - Writes to escalation.flag if critical issues

2. fleet-status.sh runs every 15 minutes
   - Aggregates status from all 4 machines
   - Generates fleet-wide resource report
   - Identifies overloaded machines
   - Recommends container migrations

3. idle-check.sh runs every 10 minutes
   - Checks container CPU usage
   - Identifies idle containers (>15 min no activity)
   - Stops idle containers to free resources
   - Logs stopped containers for restart tracking

4. task-router.sh runs every minute
   - Polls Aigency Core queue API
   - Parses task requirements
   - Selects appropriate agent/container
   - Routes task to container
   - Confirms task acceptance

5. daily-report.sh runs daily at 9AM
   - Aggregates 24h of metrics
   - Generates summary statistics
   - Lists issues and resolutions
   - Provides recommendations
   - Outputs to journal and Aigency Core

## Cron Configuration

File: /etc/cron.d/zenith

# Cron entries
*/5 * * * * antonio-reid /Users/antonio-reid/Zenith/scripts/health-check.sh >> /var/log/zenith/health.log 2>&1
*/15 * * * * antonio-reid /Users/antonio-reid/Zenith/scripts/fleet-status.sh >> /var/log/zenith/fleet.log 2>&1
*/10 * * * * antonio-reid /Users/antonio-reid/Zenith/scripts/idle-check.sh >> /var/log/zenith/idle.log 2>&1
* * * * * antonio-reid /Users/antonio-reid/Zenith/scripts/task-router.sh >> /var/log/zenith/router.log 2>&1
0 9 * * * antonio-reid /Users/antonio-reid/Zenith/scripts/daily-report.sh >> /var/log/zenith/daily.log 2>&1

## Script Structure

Each script follows this pattern:

1. Setup: Load configuration, set paths
2. Execution: Perform main task
3. Logging: Write structured output
4. Error Handling: Catch and escalate failures
5. Cleanup: Remove temporary files

## Error Handling

All scripts use:
- set -euo pipefail for strict error handling
- Trap to cleanup on exit
- Exit codes: 0=success, 1=warning, 2=critical

Critical failures trigger immediate escalation via flag file.

## Manual Execution

Force a loop manually:
cd /Users/antonio-reid/Zenith && ./scripts/health-check.sh

Check loop status:
tail -f /var/log/zenith/health.log

Disable a loop temporarily:
crontab -e  # comment out the line

Related
- Fleet Management - Container operations
- System Health Monitoring - Health check details
