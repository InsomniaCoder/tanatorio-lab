#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tf_dir="${repo_root}/infra/aws"
inventory="${repo_root}/ansible/inventory/hosts.yml"

host="$(terraform -chdir="${tf_dir}" output -raw node_public_ip)"

sed "s/REPLACE_WITH_HOST/${host}/g" \
  "${repo_root}/ansible/inventory/example.yml" > "${inventory}"

echo "Wrote ${inventory}"
