#!/usr/bin/env bash
# Prints the outputs to screenshot into screenshots/ (pods.png, logs.png, service-test.png).
set -uo pipefail
echo "===== kubectl get pods,svc -o wide ====="; kubectl get pods,svc -o wide
echo; echo "===== generate traffic through the gateway ====="
kubectl run curl-test --rm -i --restart=Never --image=curlimages/curl -- sh -c '
  for p in users products orders; do echo "GET /api/$p"; curl -s http://gateway-service:3003/api/$p; echo; done
  echo "POST /api/orders"; curl -s -X POST -H "Content-Type: application/json" -d "{\"userId\":1,\"productId\":2}" http://gateway-service:3003/api/orders; echo
  echo "GET /api/orders"; curl -s http://gateway-service:3003/api/orders; echo'
echo; echo "===== logs ====="
for d in gateway-service user-service product-service order-service; do echo "--- $d"; kubectl logs deploy/$d --tail=20; done
