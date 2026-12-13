# Docker image for GitLab / Bitbucket runners

The `Dockerfile` in this repository packages the runner scripts for CI systems
other than GitHub Actions.

## Build locally

```sh
docker build --platform linux/amd64 -t autonoma-runner:local .
```

## Use

Run the wrapper inside the container (scripts live in `/autonoma`):

```sh
docker run --rm autonoma-runner:local \
  /autonoma/wrapper-run-test.sh <item_id> <max_wait_minutes> <client_id> <client_secret> <type> [application_versions_yaml] [blocking]
```

If you publish the image to your own registry, tag and push it under your own
namespace:

```sh
docker tag autonoma-runner:local <your-registry>/<your-namespace>/autonoma-runner:<tag>
docker push <your-registry>/<your-namespace>/autonoma-runner:<tag>
```
