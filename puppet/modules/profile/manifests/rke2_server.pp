class profile::rke2_server (
  String[1] $version,
) {
  $tls_san = $facts['rke2_tls_san'] ? {
    Undef   => $facts['networking']['ip'],
    default => $facts['rke2_tls_san'],
  }

  package { ['curl', 'ca-certificates']:
    ensure => installed,
  }

  file { '/etc/rancher':
    ensure => directory,
    owner  => 'root',
    group  => 'root',
    mode   => '0755',
  }

  file { '/etc/rancher/rke2':
    ensure  => directory,
    owner   => 'root',
    group   => 'root',
    mode    => '0700',
    require => File['/etc/rancher'],
  }

  file { '/etc/rancher/rke2/config.yaml':
    ensure  => file,
    owner   => 'root',
    group   => 'root',
    mode    => '0600',
    content => @("CONFIG"),
      write-kubeconfig-mode: "0600"
      tls-san:
        - "${tls_san}"
      cni: canal
      etcd-expose-metrics: true
      secrets-encryption: true
      | CONFIG
    require => File['/etc/rancher/rke2'],
    notify  => Service['rke2-server'],
  }

  exec { 'install-rke2-server':
    command     => "/bin/sh -c '/usr/bin/curl -sfL https://get.rke2.io | INSTALL_RKE2_TYPE=server INSTALL_RKE2_VERSION=${version} /bin/sh -'",
    unless      => "/bin/sh -c '/usr/local/bin/rke2 --version 2>/dev/null | /usr/bin/grep -F -- ${version}'",
    path        => ['/usr/bin', '/bin', '/usr/local/bin'],
    timeout     => 900,
    logoutput   => on_failure,
    require     => [Package['curl'], File['/etc/rancher/rke2/config.yaml']],
    notify      => Service['rke2-server'],
  }

  service { 'rke2-server':
    ensure     => running,
    enable     => true,
    hasrestart => true,
    require    => Exec['install-rke2-server'],
  }

  file { '/root/.kube':
    ensure  => directory,
    owner   => 'root',
    group   => 'root',
    mode    => '0700',
    require => Service['rke2-server'],
  }

  file { '/root/.kube/config':
    ensure  => link,
    target  => '/etc/rancher/rke2/rke2.yaml',
    owner   => 'root',
    require => File['/root/.kube'],
  }
}
