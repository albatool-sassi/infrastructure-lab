variable "subscription_id" {
  type = string
}

variable "resource_group_name" {
  type    = string
  default = "rg-infra-lab"
}

variable "my_ip" {
  type        = string
  description = "Home public IP allowed to SSH to the web VM (no /32)"
}