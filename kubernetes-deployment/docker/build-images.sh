#!/usr/bin/env bash
# Build all service images straight into Minikube's container runtime.
# Usage: ./docker/build-images.sh /path/to/Microservices-Task/Microservices
set -euo pipefail
SRC="${1:?Usage: build-images.sh /path/to/Microservices-Task/Microservices}"
DOCKERFILE="$(cd "$(dirname "$0")" && pwd)/Dockerfile"
for svc in user-service product-service order-service gateway-service; do
  echo ">> building ${svc}:1.0.0"
  CTX="$(mktemp -d)"
  cp "${SRC}/${svc}/app.js" "${SRC}/${svc}/package.json" "${CTX}/"
  cp "${DOCKERFILE}" "${CTX}/Dockerfile"
  minikube image build -t "${svc}:1.0.0" "${CTX}"
  rm -rf "${CTX}"
done
echo ">> images now in minikube:"
minikube image ls | grep -E "user-service|product-service|order-service|gateway-service"
