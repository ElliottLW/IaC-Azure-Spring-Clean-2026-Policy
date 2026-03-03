output "id" {
  description = "The resource ID of the policy set definition (initiative). Pass this to policy_assignment.definition_id."
  value       = azurerm_policy_set_definition.this.id
}

output "name" {
  description = "The name of the policy set definition."
  value       = azurerm_policy_set_definition.this.name
}
