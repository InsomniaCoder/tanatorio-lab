#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: $0 /path/to/github-deploy-key" >&2
  exit 2
fi

key_file="$1"
: "${KUBECONFIG:?Set KUBECONFIG to the RKE2 kubeconfig first}"

kubectl -n argocd create secret generic repo-tanatorio-lab \
  --from-literal=type=git \
  --from-literal=url=git@github.com:InsomniaCoder/tanatorio-lab.git \
  --from-file=sshPrivateKey="${key_file}" \
  --dry-run=client -o yaml \
  | kubectl label --local -f - argocd.argoproj.io/secret-type=repository -o yaml \
  | kubectl apply -f -

echo "Argo CD repository credential configured without writing the key into Git."
