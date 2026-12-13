#!/bin/bash
set -e

echo "🚀 Triggering test run..."

trigger_url=${TRIGGER_URL:?Error: TRIGGER_URL is required}
test_id=${TEST_ID:?Error: TEST_ID is required}
max_wait_minutes=${MAX_WAIT_MINUTES:-10}
client_id=${CLIENT_ID:?Error: CLIENT_ID is required}
client_secret=${CLIENT_SECRET:?Error: CLIENT_SECRET is required}
application_versions_json=${APPLICATION_VERSIONS_JSON:-}
run_on_latest=${RUN_ON_LATEST:-false}
run_type=${RUN_TYPE:?Error: RUN_TYPE is required}

case "$max_wait_minutes" in
  ''|*[!0-9]*)
    echo "⚠️ max-wait-time must be a number between 10-20 minutes. Provided: ${max_wait_minutes}, using default time 10 minutes"
    max_wait_minutes=10
    ;;
esac

if [ "$max_wait_minutes" -lt 10 ] || [ "$max_wait_minutes" -gt 20 ]; then
  echo "⚠️ max-wait-time must be between 10-20 minutes. Provided: ${max_wait_minutes}, using default time 10 minutes"
  max_wait_minutes=10
fi

echo "📋 Run type: $run_type"
echo "📋 Run on latest: $run_on_latest"

# Build payload based on run type
if [ "$run_on_latest" = "true" ]; then
  # When run_on_latest is true, don't include application_versions
  case "$run_type" in
    "folder")
      data_payload=$(jq -n -c \
        '{
          source: "ci-cd",
          run_on_latest: true,
          recursive: true
        }')
      ;;
    "tag")
      data_payload=$(jq -n -c \
        '{
          source: "ci-cd",
          run_on_latest: true
        }')
      ;;
    "test")
      data_payload=$(jq -n -c \
        '{
          source: "ci-cd",
          run_on_latest: true
        }')
      ;;
    *)
      echo "❌ Unknown run type: $run_type. Must be one of: folder, tag, test"
      exit 1
      ;;
  esac
elif [ -n "$application_versions_json" ] && [ "$application_versions_json" != "[]" ]; then
  app_versions=$(echo "$application_versions_json" | jq -c '[.[] | {
    application_id: (."application-id"),
    application_version_ids: [(."version-id")]
  }]')

  case "$run_type" in
    "folder")
      # Folder runs use recursive flag
      data_payload=$(jq -n -c \
        --argjson app_versions "$app_versions" \
        '{
          source: "ci-cd",
          recursive: true,
          application_versions: $app_versions
        }')
      ;;
    "tag")
      # Tag runs don't use recursive flag
      data_payload=$(jq -n -c \
        --argjson app_versions "$app_versions" \
        '{
          source: "ci-cd",
          application_versions: $app_versions
        }')
      ;;
    "test")
      # Test runs use application_version_id (single version)
      version_id=$(echo "$application_versions_json" | jq -r '.[0]."version-id"')
      data_payload=$(jq -n -c \
        --arg version_id "$version_id" \
        '{
          source: "ci-cd",
          application_version_id: $version_id
        }')
      ;;
    *)
      echo "❌ Unknown run type: $run_type. Must be one of: folder, tag, test"
      exit 1
      ;;
  esac
else
  # If no application versions provided and run_on_latest is false
  case "$run_type" in
    "tag")
      echo "❌ application_versions is required for tag runs when run_on_latest is false"
      exit 1
      ;;
    "folder")
      # For folders, allow running without application versions (non-recursive)
      data_payload='{"source": "ci-cd"}'
      ;;
    "test")
      # For tests, allow running without application version (uses test's default)
      data_payload='{"source": "ci-cd"}'
      ;;
    *)
      echo "❌ Unknown run type: $run_type. Must be one of: folder, tag, test"
      exit 1
      ;;
  esac
fi

run_url="$trigger_url/$test_id/run"
echo "📡 Calling endpoint: $run_url"
echo "📦 Payload: $data_payload"

export RUN_URL="$run_url" DATA_PAYLOAD="$data_payload" CLIENT_ID="$client_id" CLIENT_SECRET="$client_secret"

# Use Python to make the request; values come from the environment, never
# interpolated into the script text. Capture the exit code so HTTP errors
# reach the handling below instead of aborting under `set -e`.
python_exit_code=0
python3 <<'EOF' || python_exit_code=$?
import os
import sys
import urllib.error
import urllib.request

payload = os.environ['DATA_PAYLOAD']
url = os.environ['RUN_URL']
client_id = os.environ['CLIENT_ID']
client_secret = os.environ['CLIENT_SECRET']

headers = {
    'Content-Type': 'application/json',
    'autonoma-client-id': client_id,
    'autonoma-client-secret': client_secret
}

try:
    req = urllib.request.Request(
        url,
        data=payload.encode('utf-8'),
        headers=headers,
        method='POST'
    )

    with urllib.request.urlopen(req, timeout=60) as response:
        response_body = response.read().decode('utf-8')
        status_code = response.status

        # Write response to file for bash to process
        with open('response_body.json', 'w') as f:
            f.write(response_body)

        # Write status code to file
        with open('/tmp/status_code.txt', 'w') as f:
            f.write(str(status_code))

        sys.exit(0)

except urllib.error.HTTPError as e:
    error_body = e.read().decode('utf-8')

    with open('response_body.json', 'w') as f:
        f.write(error_body)
    with open('/tmp/status_code.txt', 'w') as f:
        f.write(str(e.code))

    sys.exit(1)

except Exception as e:
    print(f"ERROR: {str(e)}")
    sys.exit(1)
EOF

http_code=$(cat /tmp/status_code.txt 2>/dev/null || echo "000")

if [ "$python_exit_code" -eq 0 ] && [ "$http_code" -ge 200 ] && [ "$http_code" -lt 300 ]; then
  echo "✅ Test run triggered successfully (HTTP $http_code)"

  if [ -f response_body.json ]; then
    cat response_body.json
    echo ""

    run_id=$(jq -r '.folderRunID // .folder_run_id // .run_id // empty' response_body.json 2>/dev/null || echo "")

    if [ -n "$run_id" ] && [ "$run_id" != "null" ]; then
      echo "run-id=$run_id" >> "$GITHUB_OUTPUT"
      echo "📋 Run ID: $run_id"

      url=$(jq -r '.url // empty' response_body.json 2>/dev/null || echo "")
      if [ -z "$url" ] || [ "$url" == "null" ]; then
        case "$run_type" in
          "tag")
            url="https://autonoma.app/run/tag/$run_id"
            ;;
          "folder")
            url="https://autonoma.app/run/folder/$run_id"
            ;;
          "test")
            url="https://autonoma.app/run/$run_id"
            ;;
        esac
      fi

      echo "url=$url" >> "$GITHUB_OUTPUT"
      echo "🔗 View results at: $url"

      message=$(jq -r '.message // empty' response_body.json 2>/dev/null || echo "Test run triggered successfully")
      echo "message=$message" >> "$GITHUB_OUTPUT"
    else
      echo "⚠️ Warning: Could not extract run ID from response"
      message=$(jq -r '.message // empty' response_body.json 2>/dev/null || echo "Test run triggered successfully")
      echo "message=$message" >> "$GITHUB_OUTPUT"
    fi
  fi
else
  echo "❌ Failed to trigger test run (HTTP $http_code)"
  if [ -f response_body.json ]; then
    echo "Response body:"
    cat response_body.json
  fi

  echo "message=Failed to trigger test run (HTTP $http_code)" >> "$GITHUB_OUTPUT"
  rm -f response_body.json
  rm -f /tmp/status_code.txt
  exit 1
fi

rm -f response_body.json
rm -f /tmp/status_code.txt
