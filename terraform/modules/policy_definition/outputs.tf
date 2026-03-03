output "id" {
  description = "The resource ID of the policy definition. Pass this to policy_initiative.member_definitions[*].id."
  value       = azurerm_policy_definition.this.id
}

output "name" {
  description = "The name of the policy definition."
  value       = azurerm_policy_definition.this.name
}

# Convenience object so initiative callers can use a single module reference instead of
# referencing .id and .name individually.
output "definition" {
  description = "Object containing the id and name of the policy definition, for use in member_definitions."
  value = {
    id   = azurerm_policy_definition.this.id
    name = azurerm_policy_definition.this.name
  }
}
