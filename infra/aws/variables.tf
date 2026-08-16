variable "aws_region" {
  description = "AWS region used only by the temporary homelab host."
  type        = string
  default     = "eu-west-1"
}

variable "name" {
  description = "Resource name prefix."
  type        = string
  default     = "tanatorio-lab"
}

variable "vpc_cidr" {
  description = "CIDR for the disposable AWS VPC."
  type        = string
  default     = "10.42.0.0/16"
}

variable "public_subnet_cidr" {
  description = "CIDR for the single public subnet."
  type        = string
  default     = "10.42.1.0/24"
}

variable "admin_cidrs" {
  description = "Trusted public CIDRs allowed to use SSH and the Kubernetes API."
  type        = list(string)

  validation {
    condition     = length(var.admin_cidrs) > 0 && !contains(var.admin_cidrs, "0.0.0.0/0")
    error_message = "Set at least one specific admin CIDR; 0.0.0.0/0 is deliberately rejected."
  }
}
variable "ssh_key_name" {
  description = "Existing EC2 key pair name used by Ansible."
  type        = string
}

variable "instance_type" {
  description = "Sized for RKE2, Puppet Server, Prometheus, Grafana, and Argo CD on one host."
  type        = string
  default     = "t3.xlarge"
}

variable "root_volume_gib" {
  description = "Root disk size; metrics retention consumes most of this."
  type        = number
  default     = 80
}

variable "tags" {
  description = "Tags applied to every AWS resource."
  type        = map(string)
  default = {
    Project   = "tanatorio-lab"
    ManagedBy = "terraform"
    Temporary = "true"
  }
}
