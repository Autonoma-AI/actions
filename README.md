# Autonoma AI GitHub Actions

A collection of GitHub Actions for interacting with the [Autonoma](https://autonoma.app) testing platform. These actions trigger test, folder, or tag runs directly from your CI/CD workflows and can optionally wait for completion.

## Available Actions

- **`test-runner`** — triggers and optionally monitors a single test run.
- **`folder-runner`** — triggers and optionally monitors a folder run.
- **`tag-runner`** — triggers and optionally monitors a tag run.

## Quick Start

### Prerequisites

Set up these repository secrets:

- `AUTONOMA_CLIENT_ID` — your Autonoma client ID
- `AUTONOMA_CLIENT_SECRET` — your Autonoma client secret

### Run a single test

```yaml
name: Run Single Test
on: [push]

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - name: Execute Single Test
        uses: Autonoma-AI/actions/test-runner@v1
        with:
          test-id: "some-id"
          client-id: ${{ secrets.AUTONOMA_CLIENT_ID }}
          client-secret: ${{ secrets.AUTONOMA_CLIENT_SECRET }}
          blocking: "true"
          max-wait-time: "10" # Wait up to 10 minutes
```

### Run folder tests

```yaml
- name: Execute Folder Test
  uses: Autonoma-AI/actions/folder-runner@v1
  with:
    folder-id: "some-id"
    client-id: ${{ secrets.AUTONOMA_CLIENT_ID }}
    client-secret: ${{ secrets.AUTONOMA_CLIENT_SECRET }}
    run-on-latest: "true"
    blocking: "true"
    max-wait-time: "15"
```

### Run tests by tag

```yaml
- name: Execute Tag Test
  uses: Autonoma-AI/actions/tag-runner@v1
  with:
    tag-id: "some-id"
    client-id: ${{ secrets.AUTONOMA_CLIENT_ID }}
    client-secret: ${{ secrets.AUTONOMA_CLIENT_SECRET }}
    application-versions: |
      - application-id: "app-id"
        version-id: "version-id"
    blocking: "true"
```

For production workflows, pin the action to a release tag (`@v1`) or a full commit SHA.

## Inputs

All three actions accept the same inputs (the ID input is named `test-id`, `folder-id`, or `tag-id` respectively):

| Name                   | Description                                                                 | Required | Default |
| ---------------------- | --------------------------------------------------------------------------- | -------- | ------- |
| `test-id` / `folder-id` / `tag-id` | ID of the test, folder, or tag to run                             | ✅       | -       |
| `client-id`            | Your Autonoma client ID                                                      | ✅       | -       |
| `client-secret`        | Your Autonoma client secret                                                  | ✅       | -       |
| `application-versions` | YAML array of `{application-id, version-id}` pairs                           | tag: ✅, others: ❌ | - |
| `run-on-latest`        | Run against the latest application versions instead of specified ones        | ❌       | `false` |
| `blocking`             | Wait for the run to finish (`true`) or return right after triggering (`false`) | ❌    | `false` |
| `max-wait-time`        | Maximum wait in minutes, 10–20 (only applies when `blocking: true`)          | ❌       | `10`    |

`application-versions` example:

```yaml
application-versions: |
  - application-id: "app-1"
    version-id: "ver-1"
  - application-id: "app-2"
    version-id: "ver-2"
```

For single tests only the first pair is used. Tag runs require `application-versions` unless `run-on-latest: "true"`. Folder runs without versions run non-recursively against the folder's defaults.

## Outputs

| Name           | Description                                                              |
| -------------- | ------------------------------------------------------------------------ |
| `run-id`       | ID of the run returned by the API                                        |
| `final-status` | `success`, `failed`, `timeout`, or `error` (only when `blocking: true`)  |
| `url`          | URL to view the run results                                              |
| `message`      | Status message from the API or the action                                |

### Check results

```yaml
- name: Run folder tests
  id: folder-test
  uses: Autonoma-AI/actions/folder-runner@v1
  with:
    folder-id: "some-id"
    client-id: ${{ secrets.AUTONOMA_CLIENT_ID }}
    client-secret: ${{ secrets.AUTONOMA_CLIENT_SECRET }}
    blocking: "true"

- name: Handle Results
  if: always()
  run: |
    echo "Run: ${{ steps.folder-test.outputs.run-id }}"
    echo "Status: ${{ steps.folder-test.outputs.final-status }}"
    echo "URL: ${{ steps.folder-test.outputs.url }}"
    if [ "${{ steps.folder-test.outputs.final-status }}" != "success" ]; then
      exit 1
    fi
```

## API Endpoints

The actions call these Autonoma endpoints:

| Run type | Trigger                              | Status                                    |
| -------- | ------------------------------------ | ----------------------------------------- |
| test     | `POST https://autonoma.app/api/test/{id}/run`   | `GET https://autonoma.app/api/run/{id}/status`        |
| folder   | `POST https://autonoma.app/api/folder/{id}/run` | `GET https://autonoma.app/api/run/folder/{id}/status` |
| tag      | `POST https://autonoma.app/api/tag/{id}/run`    | `GET https://autonoma.app/api/run/tag/{id}/status`    |

Authentication uses custom headers:

```
autonoma-client-id: <your-client-id>
autonoma-client-secret: <your-client-secret>
```

## Status Values

- **Success:** `passed`
- **Failure:** `failed`
- **In progress:** `running`, `pending` (polling continues)

## Timeouts and Limits

- **Polling interval:** 10 seconds
- **Max wait time:** 10–20 minutes (configurable via `max-wait-time`; invalid values fall back to 10)
- **HTTP timeout:** 60 seconds per request

## GitLab / Bitbucket

`scripts/wrapper-run-test.sh` runs the same flow outside GitHub Actions (inside the Docker image built from this repo's `Dockerfile`):

```sh
/autonoma/wrapper-run-test.sh <item_id> <max_wait_minutes> <client_id> <client_secret> <type> [application_versions_yaml] [blocking]
```

`type` is `test` or `folder`. Set `AUTONOMA_SCRIPT_DIR` to point at the scripts directory when running outside the container, and `AUTONOMA_API_BASE` to target a different Autonoma instance (default `https://autonoma.app`).

## Troubleshooting

- **401 Authentication Failed** — verify `AUTONOMA_CLIENT_ID` / `AUTONOMA_CLIENT_SECRET` are set and valid.
- **Timeouts** — increase `max-wait-time` (maximum 20 minutes) and make sure `blocking: "true"`.
- **Unexpected status values** — the action logs the raw API response; check the action logs.
- **Debug logging** — enable with the `ACTIONS_STEP_DEBUG=true` repository secret.

## License

MIT
