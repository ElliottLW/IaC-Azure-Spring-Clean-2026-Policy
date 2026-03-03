resource "azurerm_management_group_policy_assignment" "this" {
  name                 = var.name
  display_name         = var.display_name
  description          = var.description
  policy_definition_id = var.definition_id
  management_group_id  = var.scope
  enforce              = var.enforce
  not_scopes           = var.not_scopes

  # Wrap each caller-supplied value in the { value = ... } envelope required by the Azure Policy REST API.
  # This handles both string scalars and array values transparently via jsonencode().
  parameters = length(var.parameters) > 0 ? jsonencode({
    for k, v in var.parameters : k => { value = v }
  }) : null

  # Location is required by the provider when an identity block is attached.
  location = var.identity_type != "None" ? var.location : null

  dynamic "identity" {
    for_each = var.identity_type != "None" ? [1] : []
    content {
      type = var.identity_type
    }
  }

  dynamic "non_compliance_message" {
    for_each = var.non_compliance_message != null ? [var.non_compliance_message] : []
    content {
      content = non_compliance_message.value
    }
  }
}

# ──────────────────────────────────────────────────────────────────────────────
# Role assignments for the managed identity (DeployIfNotExists / Modify only).
# ──────────────────────────────────────────────────────────────────────────────
# The principal_id comes from the assignment's system-assigned identity.
# Roles are granted at the same scope as the assignment so the policy remediation
# task can deploy resources anywhere within that management group subtree.
resource "azurerm_role_assignment" "policy_identity" {
  for_each = var.identity_type != "None" ? toset(var.role_definition_ids) : toset([])

  scope              = var.scope
  role_definition_id = each.value
  principal_id       = azurerm_management_group_policy_assignment.this.identity[0].principal_id
}
