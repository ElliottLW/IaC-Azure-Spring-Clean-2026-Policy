locals {
  # Parse the policy JSON file once so we can extract policyRule and parameters separately.
  # Expected file shape:
  # {
  #   "policyRule": { "if": {...}, "then": {...} },
  #   "parameters": { ... }          <-- optional
  # }
  policy_content = jsondecode(file(var.policy_json_path))
}

resource "azurerm_policy_definition" "this" {
  name         = var.name
  policy_type  = "Custom"
  mode         = var.mode
  display_name = var.display_name
  description  = var.description

  # Metadata is serialised here so callers pass a typed object rather than raw JSON.
  metadata = jsonencode({
    category = var.metadata.category
    version  = var.metadata.version
    owner    = var.metadata.owner
  })

  # policyRule is always present; parameters block is optional.
  policy_rule = jsonencode(local.policy_content.policyRule)
  parameters  = try(jsonencode(local.policy_content.parameters), null)

  management_group_id = var.management_group_id
}
