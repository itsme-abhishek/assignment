variable "aws_region" {
  description = "AWS region for the EC2 instances and IAM resources."
  type        = string
  default     = "ap-south-1"
}

variable "account_a_profile" {
  description = "AWS CLI profile authenticated to Account A."
  type        = string
  default     = "account-a"
}

variable "account_b_profile" {
  description = "AWS CLI profile authenticated to Account B."
  type        = string
  default     = "account-b"
}

variable "ec2_instances" {
  description = "All EC2 instances are supplied through this one map."
  type = map(object({
    ami_id          = string
    instance_type   = string
    key_name        = string
    volume_type     = string
    volume_size     = number
    volume_iops     = optional(number)
    environment     = string
    owner           = string
    prevent_destroy = optional(bool, false)
  }))

  validation {
    condition = alltrue([
      for _, instance in var.ec2_instances :
      contains(["gp2", "gp3", "io1", "io2", "sc1", "st1", "standard"], instance.volume_type)
    ])
    error_message = "Each root volume_type must be a supported EBS volume type."
  }

  validation {
    condition = alltrue([
      for _, instance in var.ec2_instances :
      contains(["io1", "io2"], instance.volume_type) ? try(instance.volume_iops > 0, false) : true
    ])
    error_message = "io1 and io2 root volumes must specify volume_iops."
  }
}

variable "ci_ecr_repository_arn" {
  description = "Exact ECR repository ARN that the CI user may push to."
  type        = string
}

variable "ci_ecs_service_arn" {
  description = "Exact ECS service ARN that the CI user may update."
  type        = string
}

variable "ci_task_execution_role_arn" {
  description = "Exact task execution role ARN passed by the CI user to ECS."
  type        = string
}

variable "ci_task_role_arn" {
  description = "Exact application task role ARN passed by the CI user to ECS."
  type        = string
}

variable "ci_artifact_bucket" {
  description = "Exact S3 bucket name from which CI may read build artifacts."
  type        = string
}

variable "rolec_bucket_name" {
  description = "Single S3 bucket that roleC can fully administer."
  type        = string
  default     = "replace-with-rolec-bucket"
}
