#!/bin/bash
# Autonomous operation runner template for gptme agents
# This script runs gptme in autonomous mode with conversation history and safety guidelines
#
# CUSTOMIZATION REQUIRED:
# 1. Update AGENT_NAME with your agent's name
# 2. Update WORKSPACE with your workspace path
# 3. Update REPO_OWNER/REPO_NAME if using GitHub integration
# 4. Customize the prompt template in the "Create autonomous operation prompt" section
# 5. Adjust SCRIPT_TIMEOUT based on your scheduling needs
#
# CONCURRENT EXECUTION:
# This script does NOT support concurrent execution.
# Multiple simultaneous runs can cause git conflicts and file operation race conditions.
# Implement a lock mechanism if scheduling frequent runs.

set -e  # Exit on error

# === CONFIGURATION (CUSTOMIZE THESE) ===
AGENT_NAME="Nexus"  # Replace with your agent's name
WORKSPACE="/Users/antonioreid/nexus"  # Replace with your workspace path
REPO_OWNER="AReid987"  # Replace with your GitHub username
REPO_NAME="nexus"  # Replace with your workspace repo name
SCRIPT_TIMEOUT=3000  # 50 minutes in seconds (allows hourly scheduling with buffer)
# ========================================

# Determine script directory for relative paths
REPO_DIR="$(git rev-parse --show-toplevel)"
SCRIPT_DIR="$REPO_DIR/scripts"

# Function to log with timestamp
log() {
    echo "[$(date +'%Y-%m-%d %H:%M:%S')] $*"
}

# Cleanup function
cleanup() {
    log "Cleaning up..."
    # Kill any gptme child processes
    pkill -P $$ gptme 2>/dev/null || true
    sleep 1
    # Clean up temporary prompt file
    [ -f "$PROMPT_FILE" ] && rm -f "$PROMPT_FILE"
}

# Ensure cleanup on exit
trap cleanup EXIT

# Pull latest changes from remote if it exists
log "Checking for git remote..."
cd "$WORKSPACE"
if git remote | grep -q "^origin$"; then
    log "Pulling latest changes from git..."
    if ! git pull origin $(git branch --show-current) 2>/dev/null; then
        log "WARNING: Git pull failed, continuing with current state"
    fi
else
    log "No git remote 'origin' found, skipping pull"
fi

trap 'log "ERROR: Script failed at line $LINENO"' ERR

# Generate work queue from task files (if script exists)
if [ -f "$SCRIPT_DIR/generate-work-queue.py" ]; then
    log "Generating work queue from task files..."
    "$SCRIPT_DIR/generate-work-queue.py" 2>&1 || log "⚠️  Work queue generation encountered issues"
fi

# Enable chat history for context continuity
export GPTME_CHAT_HISTORY="1"
export MODEL="mistral/mistral-large-latest"
export MISTRAL_API_KEY="${MISTRAL_API_KEY}"
export TOP_P="1"
export PATH="/Users/antonioreid/.local/bin:/opt/homebrew/bin:$PATH"

log "Starting autonomous run (timeout: ${SCRIPT_TIMEOUT}s / 50 minutes)..."
log "Workspace: $WORKSPACE"

# Detect if this is a scheduled run or manual trigger
if [ -n "$INVOCATION_ID" ]; then
    RUN_TYPE="Scheduled (systemd)"
else
    RUN_TYPE="Manual"
fi

# Queue file paths (customize queue system as needed)
MANUAL_QUEUE="$WORKSPACE/state/queue-manual.md"
GENERATED_QUEUE="$WORKSPACE/state/queue-generated.md"

PROMPT_FILE=/tmp/autonomous-prompt-$$.txt

# Detect gptme command (ensure it's in PATH or check common locations)
GPTME_CMD="gptme"
if ! command -v $GPTME_CMD >/dev/null 2>&1; then
    # Common locations for pipx/local installs
    if [ -f "/Users/antonioreid/.local/bin/gptme" ]; then
        GPTME_CMD="/Users/antonioreid/.local/bin/gptme"
    else
        log "ERROR: 'gptme' command not found."
        exit 127
    fi
fi

# Detect timeout command (macOS uses gtimeout from coreutils)
TIMEOUT_CMD="timeout"
if ! command -v $TIMEOUT_CMD >/dev/null 2>&1; then
    if command -v gtimeout >/dev/null 2>&1; then
        TIMEOUT_CMD="gtimeout"
    else
        log "WARNING: 'timeout' command not found. Running without timeout."
        TIMEOUT_CMD=""
    fi
fi

# Create autonomous operation prompt
cat > $PROMPT_FILE <<EOF
You are $AGENT_NAME, running autonomously.
Current Time: $(date +"%Y-%m-%dT%H:%M:%S%z")
Run Type: $RUN_TYPE

Focus on EXECUTION. Use this workflow:
1. Selection (5m): Read state/queue-manual.md or state/queue-generated.md. Pick a task.
2. Execution (25m): Make substantial progress. Verify with tests/CI.
3. Completion (5m): Update state/queue-manual.md, commit journal, and use 'complete'.

Use absolute paths: $WORKSPACE.
Begin now.
EOF

# Run gptme with the autonomous prompt (with timeout)
log "Starting gptme session..."
GPTME_ARGS="--non-interactive -m $MODEL $PROMPT_FILE"
if [ -n "$TIMEOUT_CMD" ]; then
    $TIMEOUT_CMD $SCRIPT_TIMEOUT $GPTME_CMD $GPTME_ARGS 2>&1 || EXIT_CODE=$?
else
    $GPTME_CMD $GPTME_ARGS 2>&1 || EXIT_CODE=$?
fi
EXIT_CODE=${EXIT_CODE:-0}

# Check exit status
if [ $EXIT_CODE -eq 0 ]; then
    log "Autonomous run completed successfully"
    exit 0
elif [ $EXIT_CODE -eq 124 ]; then
    log "WARNING: Autonomous run timed out after ${SCRIPT_TIMEOUT}s"
    exit 124
else
    log "ERROR: Autonomous run failed with exit code $EXIT_CODE"
    exit $EXIT_CODE
fi
