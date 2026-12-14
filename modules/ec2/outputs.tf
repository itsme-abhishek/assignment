locals {
  all_instances = merge(
    aws_instance.regular,
    aws_instance.protected
  )
}

output "instance_ids_by_name" {
  description = "Map of instance name to EC2 instance ID."
  value       = { for name, instance in local.all_instances : name => instance.id }
}

output "private_ips_by_name" {
  description = "Map of instance name to private IP."
  value       = { for name, instance in local.all_instances : name => instance.private_ip }
}
