#!/bin/bash

echo "⏳ Starting status polling..."

status_url=${STATUS_URL:?Error: STATUS_URL is required}
test_id=${RUN_ID:?Error: RUN_ID is required}
max_wait_minutes=${MAX_WAIT_MINUTES:-10}
client_id=${CLIENT_ID:?Error: CLIENT_ID is required}
client_secret=${CLIENT_SECRET:?Error: CLIENT_SECRET is required}

case "$max_wait_minutes" in
  ''|*[!0-9]*)
    echo "⚠️ max-wait-time must be a number. Provided: ${max_wait_minutes}, using default time 10 minutes"
    max_wait_minutes=10
    ;;
esac

max_wait=$((max_wait_minutes * 60))
poll_interval=10
start_time=$(date +%s)

final_status_url="${status_url}/${test_id}/status"

echo "🔍 Polling URL: $final_status_url"
echo "⏰ Max wait time: ${max_wait_minutes} minutes"

while true; do
  current_time=$(date +%s)
  elapsed=$((current_time - start_time))
  elapsed_minutes=$((elapsed / 60))

  if [ "$elapsed" -ge "$max_wait" ]; then
    echo "message=⏰ Timeout reached after ${elapsed_minutes} minutes" >> "$GITHUB_OUTPUT"
    echo "final-status=timeout" >> "$GITHUB_OUTPUT"
    exit 1
  fi

  echo "📡 Checking status... (${elapsed_minutes}m elapsed)"

  response=$(curl -s -w "%{http_code}" \
    -H "autonoma-client-id: $client_id" \
    -H "autonoma-client-secret: $client_secret" \
    -H "Content-Type: application/json" \
    --connect-timeout 60 \
    --max-time 60 \
    "$final_status_url" \
    -o status_response.json)

  http_code="${response: -3}"

  if [ "$http_code" -ge 200 ] && [ "$http_code" -lt 300 ]; then
    if [ -f status_response.json ]; then
      status=$(jq -r '.status // empty' status_response.json 2>/dev/null || echo "")
      url=$(jq -r '.url // empty' status_response.json 2>/dev/null || echo "")

      echo "📊 Current status: $status"

      case "$status" in
        "passed")
          echo "message=✅ Tests completed successfully!" >> "$GITHUB_OUTPUT"
          echo "final-status=success" >> "$GITHUB_OUTPUT"
          echo "url=$url" >> "$GITHUB_OUTPUT"
          rm -f status_response.json
          exit 0
          ;;
        "failed")
          echo "message=❌ Tests failed!" >> "$GITHUB_OUTPUT"
          echo "Response details:"
          cat status_response.json
          echo "final-status=failed" >> "$GITHUB_OUTPUT"
          echo "url=$url" >> "$GITHUB_OUTPUT"
          rm -f status_response.json
          exit 1
          ;;
        "running"|"pending")
          echo "⏳ Tests still running, waiting 10s before next poll..."
          ;;
        "")
          echo "⚠️ No status field found in response"
          cat status_response.json
          ;;
        *)
          echo "📋 Status: $status (continuing to poll)"
          ;;
      esac
    else
      echo "⚠️ Empty response body"
    fi
  elif [ "$http_code" = "404" ]; then
    echo "❌ Run not found"
    echo "message=❌ Run not found" >> "$GITHUB_OUTPUT"
    echo "final-status=error" >> "$GITHUB_OUTPUT"
    rm -f status_response.json
    exit 1
  else
    echo "❌ Status check failed (HTTP $http_code)"
    if [ -f status_response.json ]; then
      echo "Response body:"
      cat status_response.json
    fi
    echo "message=❌ Status check failed (HTTP $http_code)" >> "$GITHUB_OUTPUT"
    echo "final-status=error" >> "$GITHUB_OUTPUT"
    rm -f status_response.json
    exit 1
  fi

  rm -f status_response.json

  sleep "$poll_interval"
done
