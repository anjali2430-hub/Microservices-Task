# Microservices on Kubernetes (Minikube)

Deployment of the four Node.js microservices from
[mohanDevOps-arch/Microservices-Task](https://github.com/mohanDevOps-arch/Microservices-Task) on a local Minikube cluster.

| Service          | Port | Service type | In-cluster DNS name                   | Endpoints                              |
|------------------|------|--------------|---------------------------------------|----------------------------------------|
| user-service     | 3000 | ClusterIP    | `http://user-service:3000`            | `/health`, `/users`                    |
| product-service  | 3001 | ClusterIP    | `http://product-service:3001`         | `/health`, `/products`                 |
| order-service    | 3002 | ClusterIP    | `http://order-service:3002`           | `/health`, `GET/POST /orders`          |
| gateway-service  | 3003 | NodePort (30003) | `http://gateway-service:3003`     | `/health`, `/api/users`, `/api/products`, `GET/POST /api/orders` |

```
            ┌──────────────────────── Minikube cluster ────────────────────────┐
 client ──► │ Ingress (nginx)  ──/──────────────► gateway-service :3003        │
   or       │   microservices.local                 │  (NodePort 30003)        │
 NodePort   │   /api/users ───────────┐             │ axios via cluster DNS    │
            │   /api/products ──────┐ │   ┌─────────┼──────────┬───────────┐   │
            │   /api/orders ──────┐ │ └──►│ user-service :3000 (ClusterIP) │   │
            │                     │ └────►│ product-service :3001          │   │
            │                     └──────►│ order-service :3002            │   │
            └──────────────────────────────────────────────────────────────────┘
```

## Repository layout

```
submission/
├── deployments/          # one Deployment per service
├── services/             # one Service per service (3× ClusterIP, gateway NodePort)
├── ingress/ingress.yaml  # bonus: NGINX ingress, host microservices.local
├── docker/               # Dockerfile + build script (source repo ships no Dockerfiles)
├── capture-evidence.sh   # prints everything needed for the screenshots
├── screenshots/
└── README.md
```

## Design decisions

- **Images.** The source repo has no Dockerfiles and no published images, so `docker/Dockerfile`
  (node:18-alpine, production deps only, runs as non-root `node` user) is used to build
  `user-service:1.0.0`, `product-service:1.0.0`, `order-service:1.0.0` and `gateway-service:1.0.0`
  directly into Minikube. A fixed tag + `imagePullPolicy: IfNotPresent` means Kubernetes uses
  the local image and never tries to pull it from Docker Hub.
- **Resources.** Every container requests `50m` CPU / `64Mi` and is limited to `250m` / `128Mi`.
- **Environment variables.** `PORT`, `NODE_ENV`, `SERVICE_NAME`, plus `POD_NAME`/`POD_IP` from the
  Downward API. The gateway also gets `USER_SERVICE_URL`, `PRODUCT_SERVICE_URL`, `ORDER_SERVICE_URL`.
  *Note:* the provided `app.js` files hard-code their ports and upstream URLs, so these values
  document and mirror the configuration rather than change it.
- **Probes.** Every service exposes `GET /health`; it is used for both readiness
  (5 s delay, every 5 s) and liveness (15 s delay, every 10 s) via the named port `http`.
- **Labels / selectors.** `app: <service>` is the selector shared by Deployment, Pod template and
  Service; `tier` and `part-of: microservices-demo` are added for grouping
  (`kubectl get all -l part-of=microservices-demo`).
- **Service discovery.** The gateway calls `http://user-service:3000`, `http://product-service:3001`,
  `http://order-service:3002`. The Service objects use **exactly** these names, so CoreDNS
  resolves them to the ClusterIPs. Backends are `ClusterIP` (internal only).
- **Gateway proxy handling.** The gateway proxies to the backends with axios, which obeys
  `HTTP_PROXY`/`HTTPS_PROXY`. `NO_PROXY`/`no_proxy` list the service names and `.svc.cluster.local`,
  so in-cluster calls never go through a corporate proxy, even if one is set on the node or pod.
  The gateway Service is `NodePort` so it can be reached from the host; it still has a ClusterIP.

---

## 1. Minikube setup

Prerequisites: Docker (or another Minikube driver), `minikube`, `kubectl`, `git`.

```bash
# start a single-node cluster
minikube start --driver=docker --cpus=2 --memory=4096
minikube status
kubectl get nodes          # STATUS should be Ready

# (bonus) ingress controller
minikube addons enable ingress
kubectl get pods -n ingress-nginx      # wait for ingress-nginx-controller to be Running
```

## 2. Build the images inside Minikube

From this repository (the app source is in `../Microservices`):

```bash
git clone https://github.com/anjali2430-hub/Microservices-Task.git
cd Microservices-Task/kubernetes-deployment
./docker/build-images.sh ../Microservices
```

Same thing by hand:

```bash
eval $(minikube docker-env)              # point docker CLI at Minikube's runtime
for s in user-service product-service order-service gateway-service; do
  docker build -t $s:1.0.0 -f docker/Dockerfile ../Microservices-Task/Microservices/$s
done
minikube image ls | grep service
```

## 3. Deploy with `kubectl apply -f`

```bash
kubectl apply -f services/        # Services first, so DNS names exist before pods start
kubectl apply -f deployments/
kubectl apply -f ingress/         # optional (bonus)

kubectl rollout status deploy/user-service
kubectl rollout status deploy/product-service
kubectl rollout status deploy/order-service
kubectl rollout status deploy/gateway-service

kubectl get pods -o wide          # all 4 pods 1/1 Running   -> screenshots/pods.png
kubectl get svc,endpoints         # each Service has a pod IP endpoint
```

## 4. Testing service communication

### a) Inside the cluster, using service names (proves DNS discovery)

```bash
kubectl run curl-test --rm -it --restart=Never --image=curlimages/curl -- sh
# inside the pod:
curl http://user-service:3000/users
curl http://product-service:3001/products
curl http://order-service:3002/orders
curl http://gateway-service:3003/api/users
curl http://gateway-service:3003/api/products
curl -X POST -H 'Content-Type: application/json' \
     -d '{"userId":1,"productId":2}' http://gateway-service:3003/api/orders
curl http://gateway-service:3003/api/orders
curl http://user-service.default.svc.cluster.local:3000/health     # FQDN also works
exit
```

Gateway → backend from inside the gateway pod itself (node is available in the image):

```bash
kubectl exec deploy/gateway-service -- node -e \
 "require('http').get('http://user-service:3000/users',r=>r.pipe(process.stdout))"
```

### b) `kubectl port-forward`

```bash
kubectl port-forward svc/gateway-service 3003:3003      # terminal 1
curl http://localhost:3003/health                        # terminal 2
curl http://localhost:3003/api/users
curl http://localhost:3003/api/products
curl -X POST -H 'Content-Type: application/json' -d '{"userId":1,"productId":2}' \
     http://localhost:3003/api/orders
curl http://localhost:3003/api/orders                    # -> screenshots/service-test.png

kubectl port-forward svc/user-service 3000:3000          # any backend can be forwarded the same way
```

### c) NodePort

```bash
minikube service gateway-service --url      # e.g. http://192.168.49.2:30003
curl $(minikube service gateway-service --url)/api/users
```

### d) Logs

```bash
kubectl logs deploy/gateway-service      # "Gateway service running on port 3003"
kubectl logs deploy/user-service
kubectl logs -l part-of=microservices-demo --prefix --tail=20
```

The provided apps only log their startup line (no request logging), so the clearest log
evidence of communication is the output of the curl test pod:

```bash
kubectl run curl-test --restart=Never --image=curlimages/curl -- \
  sh -c 'curl -s http://gateway-service:3003/api/users; echo; curl -s http://gateway-service:3003/api/products'
kubectl logs curl-test        # -> screenshots/logs.png (together with the deployment logs)
kubectl delete pod curl-test
```

`./capture-evidence.sh` runs all of the above in one go.

Expected responses:

```
GET  /api/users     [{"id":1,"name":"John Doe"},{"id":2,"name":"Jane Smith"}]
GET  /api/products  [{"id":1,"name":"Laptop","price":999},{"id":2,"name":"Phone","price":699}]
POST /api/orders    {"id":1,"userId":1,"productId":2,"timestamp":"..."}
GET  /api/orders    [{"id":1,"userId":1,"productId":2,"timestamp":"..."}]
```

## 5. Bonus – Ingress

`ingress/ingress.yaml` has two Ingress objects for host `microservices.local`:

| Path              | Backend              | Rewritten to |
|-------------------|----------------------|--------------|
| `/api/users`      | user-service:3000    | `/users`     |
| `/api/products`   | product-service:3001 | `/products`  |
| `/api/orders`     | order-service:3002   | `/orders`    |
| `/`               | gateway-service:3003 | unchanged    |

The backends serve `/users` etc. without the `/api` prefix, so the API Ingress uses
`rewrite-target: /$1$2` with regex paths. The `/` rule is in a separate Ingress so the rewrite
does not affect it (more specific regex paths win over `/`).

```bash
kubectl apply -f ingress/
kubectl get ingress                       # ADDRESS = minikube ip
echo "$(minikube ip) microservices.local" | sudo tee -a /etc/hosts

curl http://microservices.local/api/users       # served directly by user-service
curl http://microservices.local/api/products
curl http://microservices.local/api/orders
curl http://microservices.local/health          # gateway
# without editing /etc/hosts:
curl --resolve microservices.local:80:$(minikube ip) http://microservices.local/api/users
```

With the Docker driver on macOS/Windows the Minikube IP is not routable: run `minikube tunnel`
in a separate terminal and use `127.0.0.1 microservices.local` in the hosts file.

## 6. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `ErrImagePull` / `ImagePullBackOff` | Image wasn't built inside Minikube. Re-run `eval $(minikube docker-env)` in the **same shell** before `docker build`, or use `minikube image build`. Check with `minikube image ls`. Do not use the `:latest` tag (it forces `Always` pull). |
| Pod `Running` but `0/1` READY | Readiness probe failing. `kubectl describe pod <pod>` → Events. Check the app is listening on the containerPort: `kubectl logs <pod>`. |
| `CrashLoopBackOff` | `kubectl logs <pod> --previous`. Usually missing `node_modules` (rebuild image) or OOMKilled (`kubectl describe pod` → raise memory limit). |
| Gateway returns `{"error":"Error fetching users"}` | Gateway can't reach a backend. `kubectl get endpoints user-service` must list a pod IP; Service name must be exactly `user-service`; selector label must match the pod label (`kubectl get pods --show-labels`). |
| DNS lookups fail | `kubectl get pods -n kube-system -l k8s-app=kube-dns`; test with `kubectl run -it --rm dns --image=busybox:1.36 --restart=Never -- nslookup user-service`. |
| Gateway calls going through a proxy | Make sure `NO_PROXY` contains the service names (already set in the gateway deployment). |
| `port-forward` "address already in use" | Use another local port: `kubectl port-forward svc/gateway-service 8080:3003`. |
| Ingress returns 404 | Wrong Host header – use `microservices.local`, check `/etc/hosts`, `kubectl get ingress`, and controller logs: `kubectl logs -n ingress-nginx deploy/ingress-nginx-controller`. |
| Ingress has no ADDRESS | Addon not ready: `minikube addons enable ingress`, wait for controller pod; on Docker Desktop use `minikube tunnel`. |
| Orders disappear | order-service keeps orders in memory; a pod restart clears them (expected with this demo app). |

Clean up:

```bash
kubectl delete -f ingress/ -f deployments/ -f services/
minikube stop     # or: minikube delete
```

## 7. Screenshots

| File | Content |
|---|---|
| `screenshots/pods.png` | `kubectl get pods -o wide` – all four pods `1/1 Running` |
| `screenshots/logs.png` | `kubectl logs` of the deployments + curl-test pod output showing gateway → backend responses |
| `screenshots/service-test.png` | `kubectl port-forward svc/gateway-service 3003:3003` + `/api/users`, `/api/products`, `/api/orders` through the gateway |
| `screenshots/ingress.png` | Bonus: `kubectl get ingress` + requests routed by host `microservices.local` (via `minikube tunnel` and via port-forward to the ingress controller) |
