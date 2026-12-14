output "instance_ids_by_name" {
  description = "EC2 instance name to instance ID."
  value       = module.ec2_instances.instance_ids_by_name
}

output "private_ips_by_name" {
  description = "EC2 instance name to private IP."
  value       = module.ec2_instances.private_ips_by_name
}

output "role_arns" {
  description = "IAM role ARNs created for the cross-account exercise."
  value = {
    roleA = aws_iam_role.roleA.arn
    roleB = aws_iam_role.roleB.arn
    roleC = aws_iam_role.roleC.arn
  }
}
