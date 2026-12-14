locals {
  regular_instances = {
    for name, config in var.instances : name => config
    if !try(config.prevent_destroy, false)
  }

  protected_instances = {
    for name, config in var.instances : name => config
    if try(config.prevent_destroy, false)
  }
}

# Normal instances share one resource block and are driven by the input map.
resource "aws_instance" "regular" {
  for_each = local.regular_instances

  ami           = each.value.ami_id
  instance_type = each.value.instance_type
  key_name      = each.value.key_name

  root_block_device {
    volume_type = each.value.volume_type
    volume_size = each.value.volume_size
    iops        = try(each.value.volume_iops, null)
    encrypted   = true
  }

  tags = {
    Name        = each.key
    Environment = each.value.environment
    Owner       = each.value.owner
  }
}

# Terraform requires lifecycle arguments to be literal constants. A separate
# resource block is therefore used only for map entries marked prevent_destroy.
resource "aws_instance" "protected" {
  for_each = local.protected_instances

  ami           = each.value.ami_id
  instance_type = each.value.instance_type
  key_name      = each.value.key_name

  root_block_device {
    volume_type = each.value.volume_type
    volume_size = each.value.volume_size
    iops        = try(each.value.volume_iops, null)
    encrypted   = true
  }

  tags = {
    Name        = each.key
    Environment = each.value.environment
    Owner       = each.value.owner
  }

  lifecycle {
    prevent_destroy = true
  }
}
