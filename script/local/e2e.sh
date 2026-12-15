#!/usr/bin/env bash
set -euo pipefail

container=""
finish() {
  local rc=$?
  if [[ -n "${container}" ]]; then
    docker rm -f "${container}" >/dev/null || rc=1
  fi
  if ((rc == 0)); then
    echo "E2E PASS"
  else
    echo "E2E FAIL"
  fi
  exit "${rc}"
}
trap finish EXIT
trap 'exit 1' INT TERM

cd "$(dirname "${BASH_SOURCE[0]}")/../.."
# shellcheck source=test/package_names.sh
source test/package_names.sh
args=()
if [[ -f .env.generated ]]; then
  while IFS='=' read -r key value; do
    case "${key}" in
      DOCKER_HUB_USER) DOCKER_HUB_USER="${DOCKER_HUB_USER:-${value}}" ;;
      BASE_IMAGE|RUNTIME_IMAGE|APT_MIRROR_UBUNTU|APT_MIRROR_DEBIAN|TZ)
        args+=(--build-arg "${key}=${value}") ;;
    esac
  done < .env.generated
else
  args+=(--build-arg BASE_IMAGE=ros:humble-ros-base)
fi
image="${DOCKER_HUB_USER:-local}/${IMAGE_NAME:-${PWD##*/}}:runtime"
docker buildx build --quiet --load --target runtime -t "${image}" \
  --build-arg "TEST_TOOLS_IMAGE=test-tools:$(cat .base/.version)" "${args[@]}" . >/dev/null
container="$(docker create --ipc private -e ROS_DOMAIN_ID=80 -e ROS_LOCALHOST_ONLY=1 \
  -e E2E_EXPECTED_OUTPUT -e "PKG=${PKG}" "${image}" python3 /tmp/e2e.py)"
docker cp example "${container}:/tmp/example"
docker cp script/local/e2e.py "${container}:/tmp/e2e.py"
docker start -a "${container}"
