output "storage_account_id"   { value = azurerm_storage_account.archive.id }
output "blob_endpoint"        { value = azurerm_storage_account.archive.primary_blob_endpoint }
output "private_endpoint_ip"  { value = azurerm_private_endpoint.blob.private_service_connection[0].private_ip_address }
output "backup_policy_id"     { value = azurerm_backup_policy_vm.long_term.id }
