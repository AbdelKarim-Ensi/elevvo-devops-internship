# Task 9 : Kubernetes Orchestration & Zero-Trust Networking

Application todo (Node.js + Postgres) déployée sur un cluster **kind** nommé
`elevvo-cluster`, avec Calico pour que la NetworkPolicy soit réellement appliquée.

## Architecture

```
Ingress NGINX (localhost:80, Host: elevvo.local)
   ├── /      -> frontend (nginx, 2 replicas)
   └── /api/  -> backend (todo-app, 2 replicas, port 3000)
                    └── postgres-db (5432)  <- NetworkPolicy : backend uniquement
```

## Décisions clés

| Décision | Choix | Pourquoi |
|---|---|---|
| Cluster | kind `elevvo-cluster` | Tourne dans Docker, nom de cluster configurable |
| CNI | Calico (CNI par défaut désactivé) | Sans CNI compatible, la NetworkPolicy est ignorée |
| Base | Postgres 16 | Le backend de la tâche 5 utilise `pg` |
| Isolation | requests/limits sur chaque conteneur | Une fuite mémoire tue le conteneur, pas le nœud |
| Zero trust | NetworkPolicy `postgres-allow-backend-only` | Seuls les pods `app=backend` joignent 5432 |
| Bonus | probes liveness + readiness | Trafic routé seulement vers des pods prêts |
| Secrets | généré à l'exécution (`openssl rand`) | Aucun mot de passe dans le dépôt |

## Commandes

```bash
./deploy.sh   # cluster, Calico, Ingress, images, manifestes
./demo.sh     # rejoue toutes les preuves
kind delete cluster --name elevvo-cluster   # nettoyage
```

## Résultats observés

| Preuve | Résultat |
|---|---|
| Déploiement | postgres-db, backend, frontend : rolled out, 5 pods 1/1 Running |
| Requests/limits backend | 50m/64Mi demandés, 250m/128Mi plafonnés |
| Backend -> Postgres via Ingress | POST puis GET `/api/todos` renvoient l'élément créé |
| Pod `app=backend` -> Postgres | `open` (autorisé) |
| Pod intrus -> Postgres | `Connection timed out` (bloqué) |
| Fuite mémoire (pod 32Mi) | `OOMKilled`, nœud Ready, backends intacts |
| Self-healing | pods backend supprimés puis recréés, rollout réussi |

## Problèmes rencontrés

- **Minikube vs kind** : le déploiement initial visait Minikube et Mongo ; remplacé par kind et Postgres (le backend de la tâche 5 utilise `pg`).
- **`kind load` échouait** (`content digest not found`) : Docker 29 utilise le containerd image store, `docker save` produit des archives incomplètes. Contournement : les images publiques sont tirées directement par le nœud avec `crictl pull`.
- **DNS ponctuel du nœud** lors d'un `crictl pull` : simple relance.
- **Heredoc corrompu** au collage d'un long script : fichier réécrit en plusieurs blocs, vérifié avec `bash -n`.

## Fichiers

`00-namespace.yaml`, `10-database.yaml`, `20-backend.yaml`, `30-frontend.yaml`,
`40-ingress.yaml`, `50-networkpolicy.yaml`, `kind-config.yaml`, `deploy.sh`,
`demo.sh`, `linkedin_post.md`
