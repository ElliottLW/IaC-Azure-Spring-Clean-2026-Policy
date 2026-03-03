resource "azurerm_policy_set_definition" "this" {
  name         = var.name
  policy_type  = "Custom"
  display_name = var.display_name
  description  = var.description

  metadata = jsonencode({
    category = var.metadata.category
    version  = var.metadata.version
  })

  # Initiative-level parameters (e.g. allowedLocations, taggingEffect).
  # Callers build this with jsonencode() – see variables.tf for the expected shape.
  parameters = var.parameters

  management_group_id = var.management_group_id

  dynamic "policy_definition_reference" {
    for_each = var.member_definitions

    content {
      policy_definition_id = policy_definition_reference.value.id
      reference_id         = policy_definition_reference.value.reference_id

      # Wrap each parameter value in the { value = "..." } envelope that Azure Policy expects.
      # If a definition requires no parameters, omit parameter_values entirely.
      parameter_values = length(policy_definition_reference.value.parameters) > 0 ? jsonencode({
        for k, v in policy_definition_reference.value.parameters : k => { value = v }
      }) : null
    }
  }
}
