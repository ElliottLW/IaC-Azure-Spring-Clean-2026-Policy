output "id" {
  description = "The resource ID of the policy assignment."
  value       = azurerm_management_group_policy_assignment.this.id
}

output "name" {
  description = "The name of the policy assignment."
  value       = azurerm_management_group_policy_assignment.this.name
}

output "identity_principal_id" {
  description = "The principal ID of the system-assigned managed identity (null when identity_type = 'None')."
  value       = var.identity_type != "None" ? azurerm_management_group_policy_assignment.this.identity[0].principal_id : null
}
