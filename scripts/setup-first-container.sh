#!/bin/bash
# Zenith First Container Setup
# Builds and starts the first gptme-docker-computer container

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ZENITH_DIR="$(dirname "$SCRIPT_DIR")"
LOG_FILE="$ZENITH_DIR/logs/setup-container.log"

mkdir -p "$(dirname "$LOG_FILE")" "$ZENITH_DIR/workspace" "$ZENITH_DIR/logs"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $1" | tee -a "$LOG_FILE"
}

log "=== First Container Setup Started ==="

# Check Docker is running
if ! docker info > /dev/null 2>&1; then
    log "ERROR: Docker is not running. Please start Docker first."
    exit 1
fi

log "Docker is running"

# Build the container
log "Building zenith-primary container..."
cd "$ZENITH_DIR"
docker-compose build zenith-primary 2>&1 | tee -a "$LOG_FILE"

log "Container build complete"

# Start the container
log "Starting zenith-primary container..."
docker-compose up -d zenith-primary 2>&1 | tee -a "$LOG_FILE"

# Wait for container to be healthy
log "Waiting for container to be healthy..."
sleep 5

# Check container status
if docker ps | grep -q "gptme-zenith-primary"; then
    log "SUCCESS: Container is running"
    docker ps | grep "gptme-zenith-primary" | tee -a "$LOG_FILE"
else
    log "ERROR: Container failed to start"
    docker logs gptme-zenith-primary 2>&1 | tail -20 | tee -a "$LOG_FILE"
    exit 1
fi

# Create state directory structure
mkdir -p "$ZENITH_DIR/state" "$ZENITH_DIR/logs"

log "=== First Container Setup Complete ==="
log "Container: gptme-zenith-primary"
log "Status: Running"
log ""
log "Useful commands:"
log "  docker ps                    # Check container status"
log "  docker logs gptme-zenith-primary  # View container logs"
log "  docker exec -it gptme-zenith-primary bash  # Enter container"
log "  ./scripts/health-check.sh    # Run health check"
