# Tanatorio Lab

A production-shaped, single-machine homelab. AWS supplies a **temporary machine only**; Ansible bootstraps Puppet; Puppet owns the host and RKE2; Argo CD owns everything inside Kubernetes.

## Architecture

```text
temporary now                         portable configuration
┌────────────────────┐   SSH         ┌──────────────────────────────┐
│ Terraform          │──────────────▶│ Ansible (bootstrap only)     │
│ VPC + EC2          │               │ installs Puppet + r10k       │
└────────────────────┘               └──────────────┬───────────────┘
                                                    │ catalog over 8140
                                      ┌─────────────▼────────────────┐
                                      │ Puppet                       │
                                      │ RKE2 + embedded etcd + Argo │
                                      └─────────────┬────────────────┘
                                                    │ watches Git
                                      ┌─────────────▼────────────────┐
                                      │ Argo CD                      │
                                      │ OTel + Prometheus + Grafana │
                                      └──────────────────────────────┘
```

The EC2 instance intentionally receives no Kubernetes configuration through Terraform or cloud-init. When the mini PC arrives, replace `ansible/inventory/hosts.yml` with its address and run the same Ansible/Puppet path.

## Why embedded etcd

RKE2 already separates the API server, scheduler, controller manager, and embedded etcd into distinct processes/static pods. Running another external etcd on the same physical machine does not improve availability: a host or disk failure still loses both, while network and certificate management become more complex.

The meaningful production-like next step is three RKE2 server machines using embedded etcd quorum. The Puppet `profile::rke2_server` class is the seam for that change. If work parity specifically requires an external datastore later, it can be introduced there without changing Terraform or any Argo application.

## Prerequisites

- Terraform 1.7+
- Ansible Core 2.15+
- an existing EC2 SSH key pair and its local private key
- AWS credentials for the target account
- `kubectl` locally for access after bootstrap
- a GitHub deploy key if the repository is private

The default `t3.xlarge` (4 vCPUs and 16 GiB RAM) and 80 GiB disk are deliberate: Puppet Server, RKE2, Argo CD, Prometheus, and Grafana share one node, so the additional memory leaves useful headroom for metrics and application workloads.

## 1. Create the temporary AWS host

```bash
cp infra/aws/terraform.tfvars.example infra/aws/terraform.tfvars
# Set your real key-pair name and a specific public /32 in terraform.tfvars.
terraform -chdir=infra/aws init
terraform -chdir=infra/aws plan -out=homelab.tfplan
terraform -chdir=infra/aws apply homelab.tfplan
```

Only SSH and the Kubernetes API are reachable, both restricted by `admin_cidrs`. Grafana and Argo CD stay private and are accessed with `kubectl port-forward`.

## 2. Bootstrap Puppet and RKE2

```bash
make inventory
# Add ansible_ssh_private_key_file to ansible/inventory/hosts.yml,
# or pass --private-key /path/to/key to this command:
ansible-playbook -i ansible/inventory/hosts.yml ansible/bootstrap.yml \
  --private-key /path/to/key
```

The first play installs a real Puppet Server and r10k. r10k deploys the remote `main` branch as Puppet's `main` environment and keeps it current with a systemd timer. The second play enrolls the same machine as a Puppet agent and requests a catalog over the Puppet HTTPS API. Co-location is temporary; the server and agent roles are separate inventory groups so a future Puppet Server can move elsewhere.

Commit and push the control-repo changes before bootstrapping: r10k reads GitHub, not the local Ansible checkout. The agent reconciles every 30 minutes. See [Puppet and r10k](docs/puppet-and-r10k.md) for the decision, deployment flow, private-repository setup, and operational commands.

## 3. Fetch kubeconfig

```bash
host=$(terraform -chdir=infra/aws output -raw node_public_ip)
ssh ubuntu@"$host" 'sudo cat /etc/rancher/rke2/rke2.yaml' > kubeconfig
chmod 600 kubeconfig
sed -i.bak "s/127.0.0.1/$host/" kubeconfig
export KUBECONFIG="$PWD/kubeconfig"
kubectl get nodes
```

`kubeconfig` is ignored by Git. The AWS address is included as an RKE2 TLS SAN by an external fact passed from the inventory.

## 4. Let Argo CD read this repository

The root Application uses the requested SSH URL. For a private repository, add the public half of a read-only deploy key in GitHub, then configure its private half without committing it:

```bash
KUBECONFIG="$PWD/kubeconfig" ./scripts/configure-argocd-repo.sh /path/to/deploy-key
kubectl -n argocd get applications
```

If the repository is public and SSH is not important, change `profile::argocd_bootstrap::repository` in `puppet/data/common.yaml` to `https://github.com/InsomniaCoder/tanatorio-lab.git` and rerun the playbook; no credential is then needed.

## 5. Open Grafana and verify targets

```bash
kubectl -n monitoring get secret kube-prometheus-stack-grafana \
  -o jsonpath='{.data.admin-password}' | base64 -d; echo
kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80
```

Open <http://localhost:3000>. The stack ships Kubernetes API server and etcd dashboards/rules. RKE2 exposes etcd metrics on port 2381, and the chart selects the RKE2 static etcd pod. The OpenTelemetry Collector runs as a DaemonSet, gathers host and kubelet metrics, exposes them in Prometheus format on port 8889, and is selected by Prometheus across namespaces.

Useful checks:

```bash
kubectl -n argocd get applications
kubectl -n monitoring get servicemonitors
kubectl -n monitoring port-forward svc/kube-prometheus-stack-prometheus 9090:9090
```

In Prometheus, inspect **Status → Targets** for `apiserver`, `kube-etcd`, and `opentelemetry-collector`.

## Migration to the mini PC

1. Give the mini PC Ubuntu 24.04 and stable networking/DNS.
2. Put it in both inventory groups and set `ansible_host` to its LAN address.
3. Set `puppet_server_address` and `puppet_server_name` appropriately. It may remain co-located or point to a separate Puppet Server.
4. Run the bootstrap playbook.
5. Restore application data if persistence has been added.
6. Destroy only `infra/aws`; nothing under `puppet/` or `gitops/` depends on AWS resources.

The initial observability stack is intentionally ephemeral. Before storing important dashboards or long retention, add a storage class and persistent volume claims appropriate to the mini PC's disk.
