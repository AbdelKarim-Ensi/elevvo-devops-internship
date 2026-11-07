#!/usr/bin/env bash
# AJOUT : rejoue les preuves de la tâche 9 sur elevvo-cluster
set -uo pipefail
cd "$(dirname "$0")"
kubectl config use-context kind-elevvo-cluster >/dev/null
N="kubectl -n elevvo"
step()   { echo; echo "=== $1. $2 ==="; }
expect() { if [ "$2" = "$1" ]; then echo "OK -> exit=$2 ($3)"; else echo "KO -> exit=$2, attendu $1 ($3)"; fi; }

step 1 "Pods, services, NetworkPolicy"
$N get pods -o wide; $N get networkpolicy

step 2 "Requests / limits (cgroups)"
$N describe pod -l app=backend | grep -A2 -E 'Limits|Requests' | head -n 8

step 3 "Application via Ingress (backend -> DB)"
curl -s -o /dev/null -w "frontend /      -> HTTP %{http_code}\n" -H 'Host: elevvo.local' http://localhost/
curl -s -w "\nbackend  /api/health -> HTTP %{http_code}\n" -H 'Host: elevvo.local' http://localhost/api/health
curl -s -X POST -H 'Host: elevvo.local' -H 'Content-Type: application/json' -d '{"title":"zero-trust"}' http://localhost/api/todos; echo
curl -s -H 'Host: elevvo.local' http://localhost/api/todos; echo

step 4 "Pod étiqueté backend vers Postgres (doit PASSER)"
$N delete pod allowed --ignore-not-found >/dev/null 2>&1
$N run allowed --labels app=backend --image=busybox:1.36 --image-pull-policy=Never --restart=Never --rm -i --command -- nc -zv -w3 postgres-db 5432
expect 0 "$?" "backend autorisé"

step 5 "Pod intrus vers Postgres (doit ÉCHOUER, time-out)"
$N delete pod intruder --ignore-not-found >/dev/null 2>&1
$N run intruder --labels app=intruder --image=busybox:1.36 --image-pull-policy=Never --restart=Never --rm -i --command -- nc -zv -w3 postgres-db 5432
expect 1 "$?" "intrus bloqué par la NetworkPolicy"

step 6 "Fuite mémoire : OOMKilled sans toucher le nœud"
$N delete pod oom --ignore-not-found >/dev/null 2>&1
cat <<'YAML' | $N apply -f - >/dev/null
apiVersion: v1
kind: Pod
metadata: { name: oom, namespace: elevvo }
spec:
  restartPolicy: Never
  containers:
    - name: hog
      image: busybox:1.36
      imagePullPolicy: Never
      command: ["sh", "-c", "a=x; while true; do a=\"$a$a\"; done"]
      resources:
        limits: { memory: 32Mi }
YAML
reason=""
for i in $(seq 1 30); do
  reason=$($N get pod oom -o jsonpath='{.status.containerStatuses[0].state.terminated.reason}' 2>/dev/null)
  [ -n "$reason" ] && break; sleep 2
done
echo "raison de l'arrêt : ${reason:-aucune}"
[ "$reason" = "OOMKilled" ]; expect 0 "$?" "conteneur tué, voisins intacts"
kubectl get nodes; $N get pods -l tier=api
$N delete pod oom >/dev/null 2>&1

step 7 "Self-healing : suppression d'un pod backend"
$N delete pod -l app=backend --wait=false >/dev/null
sleep 3; $N get pods -l app=backend
$N rollout status deploy/backend --timeout=120s; expect 0 "$?" "pods recréés"
