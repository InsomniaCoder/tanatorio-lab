node default {
  include profile::rke2_server
  include profile::argocd_bootstrap

  Class['profile::rke2_server'] -> Class['profile::argocd_bootstrap']
}
