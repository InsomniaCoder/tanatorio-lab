output "node_public_ip" {
  description = "Temporary host address consumed by the inventory renderer."
  value       = aws_instance.node.public_ip
}

output "node_private_ip" {
  value = aws_instance.node.private_ip
}

output "kubernetes_api" {
  value = "https://${aws_instance.node.public_ip}:6443"
}

output "ansible_inventory" {
  description = "Host data only; provisioning remains outside Terraform."
  value = {
    name = "tanatorio-control-1"
    host = aws_instance.node.public_ip
    user = "ubuntu"
  }
}
