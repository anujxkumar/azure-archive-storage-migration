variable "location"            { type = string }
variable "resource_group_name" { type = string }
variable "storage_account_name" {
  type        = string
  description = "3-24 lowercase letters/numbers"
}
variable "containers" {
  type    = list(string)
  default = ["archive-projects"]
}
variable "pe_subnet_id" {
  type        = string
  description = "Subnet for the private endpoint"
}
variable "private_dns_zone_id" {
  type        = string
  description = "Existing privatelink.blob.core.windows.net zone (shared, linked to all VNets)"
}
variable "archive_after_days" {
  type    = number
  default = 90
}
variable "soft_delete_days" {
  type    = number
  default = 30
}
variable "copy_principal_id" {
  type        = string
  description = "Object ID of the identity that runs AzCopy (gets Storage Blob Data Contributor)"
}
variable "recovery_vault_name" {
  type    = string
  default = "rsv-archive-backup"
}
