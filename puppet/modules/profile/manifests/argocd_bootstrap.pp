class profile::argocd_bootstrap (
  String[1] $version,
  String[1] $repository,
  String[1] $revision,
  String[1] $path,
) {
  $kubectl = '/var/lib/rancher/rke2/bin/kubectl'
  $kubeconfig = '/etc/rancher/rke2/rke2.yaml'
  $version_marker = "/etc/tanatorio-lab/argocd-${version}"

  file { '/etc/tanatorio-lab':
    ensure => directory,
    owner  => 'root',
    group  => 'root',
    mode   => '0700',
  }

  file { '/etc/tanatorio-lab/root-application.yaml':
    ensure  => file,
    owner   => 'root',
    group   => 'root',
    mode    => '0600',
    content => @("APP"),
      apiVersion: argoproj.io/v1alpha1
      kind: Application
      metadata:
        name: tanatorio-lab
        namespace: argocd
      spec:
        project: default
        source:
          repoURL: '${repository}'
          targetRevision: '${revision}'
          path: '${path}'
        destination:
          server: https://kubernetes.default.svc
          namespace: argocd
        syncPolicy:
          automated:
            prune: true
            selfHeal: true
          syncOptions:
            - CreateNamespace=true
      | APP
    require => File['/etc/tanatorio-lab'],
  }

  exec { 'wait-for-rke2-api':
    command   => "/bin/sh -c 'until ${kubectl} --kubeconfig ${kubeconfig} get --raw=/readyz >/dev/null 2>&1; do sleep 5; done'",
    path      => ['/usr/bin', '/bin'],
    timeout   => 600,
    require   => Service['rke2-server'],
    logoutput => on_failure,
  }

  exec { 'create-argocd-namespace':
    command => "${kubectl} --kubeconfig ${kubeconfig} create namespace argocd",
    unless  => "${kubectl} --kubeconfig ${kubeconfig} get namespace argocd",
    path    => ['/usr/bin', '/bin'],
    require => Exec['wait-for-rke2-api'],
  }

  exec { 'install-argocd':
    command   => "/bin/sh -c '${kubectl} --kubeconfig ${kubeconfig} apply --server-side -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/${version}/manifests/install.yaml && /usr/bin/touch ${version_marker}'",
    creates   => $version_marker,
    path      => ['/usr/bin', '/bin'],
    timeout   => 900,
    logoutput => on_failure,
    require   => [Exec['create-argocd-namespace'], File['/etc/tanatorio-lab']],
  }

  exec { 'apply-tanatorio-root-application':
    command     => "${kubectl} --kubeconfig ${kubeconfig} apply -f /etc/tanatorio-lab/root-application.yaml",
    refreshonly => true,
    path        => ['/usr/bin', '/bin'],
    subscribe   => [File['/etc/tanatorio-lab/root-application.yaml'], Exec['install-argocd']],
  }
}
