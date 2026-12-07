variable "admin_group_object_id" {
  description = "Entra ID group object ID for AKS cluster admins (no default on purpose: set it in terraform.tfvars, which is git-ignored)"
  type        = string
}

variable "location" {
  description = "Azure region"
  type        = string
  default     = "canadacentral"
}

variable "resource_group_name" {
  description = "Resource group for the AKS cluster"
  type        = string
  default     = "rg-k8s"
}
