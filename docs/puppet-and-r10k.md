# Puppet and r10k in Tanatorio Lab

## Decision

We use Puppet in server/agent mode and use r10k to deploy the Puppet control repository onto Puppet Server.

For the initial single-machine lab, Puppet Server and Puppet Agent are co-located on the RKE2 node. This is intentionally production-shaped rather than highly available: the agent still requests a compiled catalog over Puppet's HTTPS API, but losing the machine also loses Puppet Server. When another always-on management machine becomes available, Puppet Server can move there without changing the RKE2 profile or the GitOps layer.

We do not run Puppet Server inside the Kubernetes cluster. Puppet is responsible for creating and repairing RKE2, so making it depend on that cluster would introduce a circular dependency.

## What r10k does

r10k is a code deployment tool for Puppet. It sits between Git and Puppet Server:

```text
Git branch                         Puppet environment
    main  ─── r10k deploy ───▶  /etc/puppetlabs/code/environments/main
                                      │
                                      ├── environment.conf
                                      ├── hiera.yaml
                                      ├── Puppetfile
                                      └── puppet/
                                          ├── manifests
                                          ├── modules
                                          └── data
```

r10k:

- discovers branches in the configured control repository;
- maps Git branches to Puppet environments;
- clones or updates the selected environment;
- installs version-pinned modules declared in `Puppetfile`;
- makes that code available for Puppet Server to compile.

r10k does **not** compile catalogs, contact agents, or apply configuration. Puppet Server compiles catalogs and Puppet Agent applies them. A successful Git push is also not a deployment by itself: r10k must run after the push.

## Reconciliation flow

Our current flow has two independent pull loops:

```text
┌──────────────┐     every 5m      ┌─────────────────┐
│ GitHub main  │◀──────────────────│ r10k timer      │
└──────────────┘                   └────────┬────────┘
                                          │ deploys code
                                 ┌────────▼─────────┐
                                 │ Puppet Server    │
                                 │ environment main │
                                 └────────▲─────────┘
                                          │ catalog request every 30m
                                 ┌────────┴─────────┐
                                 │ Puppet Agent     │
                                 │ RKE2 node        │
                                 └──────────────────┘
```

The Ansible bootstrap performs the initial r10k deployment before enrolling the agent. It also installs:

- `r10k-deploy.service`, a one-shot deployment unit;
- `r10k-deploy.timer`, which runs approximately every five minutes with up to one minute of randomized delay;
- Puppet Agent's normal 30-minute reconciliation service.

The worst-case automatic propagation time is therefore roughly 36 minutes: up to six minutes before r10k deploys, then up to 30 minutes before the agent asks for a new catalog. For an immediate rollout, run both stages manually.

```bash
sudo systemctl start r10k-deploy.service
sudo /opt/puppetlabs/bin/puppet agent --test
```

Puppet Server is configured with `environment_timeout = 0`. This avoids serving cached environment code after r10k has deployed a new revision. The small performance cost is appropriate for one node; a larger installation should use explicit environment-cache flushing instead.

## Why `main` is the Puppet environment

r10k maps branch names to Puppet environment names. This repository uses `main`, so agents request the `main` environment. We are treating it as the production environment for this homelab.

Future branches can be deployed as separate environments for testing, but a node will not use one merely because it exists. Its requested/classified environment must be changed deliberately.

```bash
sudo /opt/puppetlabs/puppet/bin/r10k \
  -c /etc/puppetlabs/r10k/r10k.yaml \
  deploy environment feature_branch --puppetfile
```

## Monorepo layout

This repository contains infrastructure, Puppet, and Kubernetes GitOps code. r10k therefore checks out the whole repository for each deployed Puppet environment. Root-level control-repo files point Puppet at the relevant subdirectory:

- `environment.conf` selects `puppet/manifests` and `puppet/modules`;
- `hiera.yaml` selects `puppet/data`;
- `Puppetfile` installs third-party modules into root-level `modules`;
- the local `profile` module remains under `puppet/modules`.

This avoids splitting the project prematurely. If the Puppet code grows or needs different access controls, extract these files and the `puppet/` directory into a dedicated control repository; only `puppet_control_repo_url` needs to change.

## Public and private repository access

The example inventory uses the HTTPS URL, which needs no credential while the GitHub repository is public.

For a private repository, use the SSH URL and configure two local files in the ignored `ansible/inventory/hosts.yml`:

```yaml
puppet_control_repo_url: git@github.com:InsomniaCoder/tanatorio-lab.git
r10k_ssh_private_key_file: /secure/path/tanatorio-r10k
r10k_ssh_known_hosts_file: /secure/path/github-known-hosts
```

The private key should be a read-only GitHub deploy key without a passphrase. Ansible copies it to `/etc/puppetlabs/r10k/ssh/control-repo` with mode `0600`. Supply a `known_hosts` file whose GitHub fingerprints you have verified independently; the bootstrap deliberately does not trust the output of an unauthenticated `ssh-keyscan` automatically.

The r10k deploy key and Argo CD deploy key should be different credentials. They have similar read-only access but belong to different reconcilers and should be independently replaceable.

## Working with Puppet modules

Third-party modules must be declared and pinned in `Puppetfile`. Do not install modules directly into a live environment with `puppet module install`; r10k owns deployed environment contents and can replace unmanaged files.

For example:

```ruby
mod 'puppetlabs/stdlib', '9.7.0'
```

The locally developed `profile` module is part of this control repository and is not listed in `Puppetfile`.

## Operations and troubleshooting

Inspect deployment and agent state with:

```bash
systemctl status r10k-deploy.timer
journalctl -u r10k-deploy.service
sudo /opt/puppetlabs/puppet/bin/r10k \
  -c /etc/puppetlabs/r10k/r10k.yaml \
  deploy display -p
sudo /opt/puppetlabs/bin/puppet agent --test --noop
```

If a bad Puppet change reaches `main`, revert it in Git and run the r10k service followed by an agent run. r10k deploys code but does not roll back resources that Puppet no longer manages; destructive or stateful changes still need explicit rollback logic.

The next production-like improvement would be CI validation before merge: Puppet parser validation, `puppet-lint`, and rspec-puppet tests. CI-triggered r10k deployment can later replace the polling timer when there is a secure route from CI to the Puppet Server.
