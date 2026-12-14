variable "instances" {
  description = "Map of named EC2 instance configurations."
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
}
