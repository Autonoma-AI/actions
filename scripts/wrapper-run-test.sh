#!/bin/bash

echo "🚀 Starting Autonoma test runner for GitLab/Bitbucket..."

# Parse arguments
item_id=$1
max_wait_minutes=$2
client_id=$3
client_secret=$4
type=$5  # "test" or "folder"
application_versions_yaml=$6
blocking=${7:-false}

API_BASE=${AUTONOMA_API_BASE:-https://autonoma.app}
RUN_TEST_URL="$API_BASE/api/test"
RUN_STATUS_URL="$API_BASE/api/run"
RUN_FOLDER_URL="$API_BASE/api/folder"
RUN_FOLDER_STATUS_URL="$API_BASE/api/run/folder"

# Scripts live in /autonoma inside the Docker image; allow overriding for
# local use outside the container.
SCRIPT_DIR=${AUTONOMA_SCRIPT_DIR:-/autonoma}

export GITHUB_OUTPUT
GITHUB_OUTPUT=$(mktemp)

if [ -z "$item_id" ] || [ -z "$max_wait_minutes" ] || [ -z "$client_id" ] || [ -z "$client_secret" ] || [ -z "$type" ]; then
    echo "❌ Usage: $0 <item_id> <max_wait_minutes> <client_id> <client_secret> <type> [application_versions_yaml] [blocking]"
    echo "   type: 'test' or 'folder'"
    echo "   application_versions_yaml: Optional YAML array of application versions"
    echo "   blocking: Optional boolean (default: false)"
    exit 1
fi

if [ "$type" = "test" ]; then
    BASE_URL="$RUN_TEST_URL"
    BASE_POLL_URL="$RUN_STATUS_URL"
elif [ "$type" = "folder" ]; then
    BASE_URL="$RUN_FOLDER_URL"
    BASE_POLL_URL="$RUN_FOLDER_STATUS_URL"
else
    echo "❌ Invalid type: $type. Must be 'test' or 'folder'"
    exit 1
fi

echo "📋 Configuration:"
echo "   Item ID: $item_id"
echo "   Type: $type"
echo "   Max wait: ${max_wait_minutes} minutes"
echo "   Blocking: $blocking"
echo "   API URL: $BASE_URL"

# Convert YAML to JSON if provided
application_versions_json=""
if [ -n "$application_versions_yaml" ]; then
    echo "   Application versions (YAML):"
    echo "$application_versions_yaml" | sed 's/^/      /'

    # Use yq to convert YAML to JSON (if yq is available), otherwise use a simple parser
    if command -v yq &> /dev/null; then
        application_versions_json=$(echo "$application_versions_yaml" | yq -o=json '.')
    else
        # Simple YAML to JSON conversion for the specific format we use
        # Parse lines like:
        # - application-id: 'id1'
        #   version-id: 'ver1'
        # Into: [{"application-id":"id1","version-id":"ver1"}]

        application_versions_json=$(echo "$application_versions_yaml" | awk '
        BEGIN {
            print "["
            first = 1
        }
        /^[[:space:]]*-[[:space:]]*application-id:/ {
            if (!first) print ","
            first = 0
            gsub(/^[[:space:]]*-[[:space:]]*application-id:[[:space:]]*/, "")
            gsub(/[" \047]/, "")  # Remove quotes and spaces
            printf "  {\"application-id\":\"%s\"", $0
        }
        /^[[:space:]]*version-id:/ {
            gsub(/^[[:space:]]*version-id:[[:space:]]*/, "")
            gsub(/[" \047]/, "")
            printf ",\"version-id\":\"%s\"}", $0
        }
        /^[[:space:]]*version:/ && !/version-id/ {
            gsub(/^[[:space:]]*version:[[:space:]]*/, "")
            gsub(/[" \047]/, "")
            printf ",\"version\":\"%s\"}", $0
        }
        END {
            print ""
            print "]"
        }')
    fi

    echo "   Application versions (JSON): $application_versions_json"
fi

echo ""
echo "=== Step 1: Triggering $type run ==="
TRIGGER_URL="$BASE_URL" \
TEST_ID="$item_id" \
MAX_WAIT_MINUTES="$max_wait_minutes" \
CLIENT_ID="$client_id" \
CLIENT_SECRET="$client_secret" \
APPLICATION_VERSIONS_JSON="$application_versions_json" \
RUN_ON_LATEST="false" \
RUN_TYPE="$type" \
    "$SCRIPT_DIR/run-test.sh"

trigger_exit_code=$?

if [ $trigger_exit_code -ne 0 ]; then
    echo "❌ Failed to trigger $type run"
    rm -f "$GITHUB_OUTPUT"
    exit $trigger_exit_code
fi

# Always show the outputs from triggering
if [ -f "$GITHUB_OUTPUT" ]; then
    RUN_ID=$(grep "^run-id=" "$GITHUB_OUTPUT" | cut -d'=' -f2)
    URL=$(grep "^url=" "$GITHUB_OUTPUT" | cut -d'=' -f2)
    MESSAGE=$(grep "^message=" "$GITHUB_OUTPUT" | cut -d'=' -f2)

    if [ -z "$RUN_ID" ] || [ "$RUN_ID" = "null" ]; then
        echo "❌ Failed to extract run ID from trigger response"
        rm -f "$GITHUB_OUTPUT"
        exit 1
    fi

    echo "✅ Retrieved run ID: $RUN_ID"
    echo "🔗 URL: $URL"
    echo "📝 Message: $MESSAGE"
else
    echo "❌ Output file not found"
    exit 1
fi

# Only poll if blocking is true
if [ "$blocking" = "true" ]; then
    echo ""
    echo "=== Step 2: Polling for status ==="
    STATUS_URL="$BASE_POLL_URL" \
    RUN_ID="$RUN_ID" \
    MAX_WAIT_MINUTES="$max_wait_minutes" \
    CLIENT_ID="$client_id" \
    CLIENT_SECRET="$client_secret" \
    RUN_TYPE="$type" \
        "$SCRIPT_DIR/poll-status.sh"

    poll_exit_code=$?
    rm -f "$GITHUB_OUTPUT"
    exit $poll_exit_code
else
    echo ""
    echo "✅ Non-blocking mode: Test triggered successfully, not waiting for completion"
    rm -f "$GITHUB_OUTPUT"
    exit 0
fi
