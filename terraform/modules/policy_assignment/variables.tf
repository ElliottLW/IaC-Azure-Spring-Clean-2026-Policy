variable "name" {
  type        = string
  description = "The name for this policy assignment. Must be 1–128 characters (alphanumeric, hyphens, underscores, periods)."
}

variable "display_name" {
  type        = string
  description = "Friendly display name shown in the Azure Portal compliance blade."
}

variable "description" {
  type        = string
  description = "Human-readable description of why this assignment exists."
  default     = ""
}

variable "scope" {
  type        = string
  description = "The management group resource ID to assign the policy/initiative to (e.g. the value of data.azurerm_management_group.platform.id)."
}

variable "definition_id" {
  type        = string
  description = "The resource ID of the policy definition OR policy set definition (initiative) to assign."
}

# Use type = any so Terraform accepts both lists and strings without type-checking failures.
# The module wraps each value in the { value = ... } envelope required by the Azure Policy API.
# Example:
#   parameters = {
#     allowedLocations        = ["uksouth", "ukwest"]   # list
#     tagName1                = "environment"            # string
#     logAnalyticsWorkspaceId = "/subscriptions/..."    # string
#   }
variable "parameters" {
  type        = any
  description = "Map of parameter name → value. Values can be strings, lists, or booleans. The module serialises them into the JSON envelope the API expects."
  default     = {}
}

variable "non_compliance_message" {
  type        = string
  description = "Message displayed to users when a resource is non-compliant. Leave null to omit."
  default     = null
}

variable "enforce" {
  type        = bool
  description = "Set to false to put the assignment in 'DoNotEnforce' mode (useful for staging). Defaults to true (enforced)."
  default     = true
}

variable "not_scopes" {
  type        = list(string)
  description = "Optional list of scopes (subscription IDs, resource group IDs, resource IDs) to exclude from this assignment."
  default     = []
}

variable "identity_type" {
  type        = string
  description = "Type of managed identity for the assignment. Required for DeployIfNotExists or Modify effects. Use 'None' for Audit/Deny policies."
  default     = "None"

  validation {
    condition     = contains(["None", "SystemAssigned"], var.identity_type)
    error_message = "identity_type must be 'None' or 'SystemAssigned'."
  }
}

variable "location" {
  type        = string
  description = "Azure region for the managed identity. Required when identity_type = 'SystemAssigned'."
  default     = null
}

variable "role_definition_ids" {
  type        = list(string)
  description = "List of role definition resource IDs to grant to the assignment's managed identity at the assignment scope. Only used when identity_type = 'SystemAssigned'."
  default     = []
}
