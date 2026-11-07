#!/usr/bin/env bash
# Déploiement sur kind : cluster elevvo-cluster, Calico, Ingress NGINX, app todo + Postgres
set -euo pipefail
cd "$(dirname "$0")"
CLUSTER=elevvo-cluster
CTX="kind-$CLUSTER"

docker context use default >/dev/null

if ! kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
  echo "=== Création du cluster $CLUSTER ==="
  docker pull kindest/node:v1.31.2
  kind create cluster --name "$CLUSTER" --image kindest/node:v1.31.2 --config kind-config.yaml --wait 0s
fi
kubectl config use-context "$CTX" >/dev/null

echo "=== Calico (NetworkPolicy appliquée) ==="
kubectl apply -f https://raw.githubusercontent.com/projectcalico/calico/v3.28.2/manifests/calico.yaml
kubectl -n kube-system rollout status ds/calico-node --timeout=300s
kubectl wait --for=condition=Ready node --all --timeout=300s

echo "=== Ingress NGINX (variante kind) ==="
kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.11.3/deploy/static/provider/kind/deploy.yaml
kubectl -n ingress-nginx rollout status deploy/ingress-nginx-controller --timeout=300s

echo "=== Chargement des images ==="
# todo-app est local : kind load. Les images publiques sont tirées par le noeud
# (docker save échoue avec le containerd image store de Docker 29).
kind load docker-image todo-app:latest --name "$CLUSTER"
for img in postgres:16-alpine nginx:1.27-alpine busybox:1.36; do
  docker exec "$CLUSTER-control-plane" crictl pull "docker.io/library/$img"
done

echo "=== Manifestes ==="
kubectl apply -f 00-namespace.yaml
if ! kubectl -n elevvo get secret pg-credentials >/dev/null 2>&1; then
  kubectl -n elevvo create secret generic pg-credentials \
    --from-literal=POSTGRES_USER=todo \
    --from-literal=POSTGRES_PASSWORD="$(openssl rand -hex 16)" \
    --from-literal=POSTGRES_DB=todos
fi
kubectl apply -f 10-database.yaml -f 20-backend.yaml -f 30-frontend.yaml
for i in $(seq 1 10); do
  kubectl apply -f 40-ingress.yaml -f 50-networkpolicy.yaml && break
  sleep 6
done
kubectl -n elevvo rollout status deploy/postgres-db --timeout=180s
kubectl -n elevvo rollout status deploy/backend --timeout=180s
kubectl -n elevvo rollout status deploy/frontend --timeout=180s
kubectl -n elevvo get pods,svc,ingress,networkpolicy
