variable "name" {
  type        = string
  description = "The unique name for the policy definition. Used as the resource name in Azure."

  validation {
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9\\-]{0,62}[a-zA-Z0-9]$", var.name))
    error_message = "Policy definition name must be 2-64 alphanumeric characters or hyphens, and cannot start or end with a hyphen."
  }
}

variable "display_name" {
  type        = string
  description = "The friendly display name shown in the Azure Portal."
}

variable "description" {
  type        = string
  description = "A human-readable description of what this policy enforces."
  default     = ""
}

variable "policy_json_path" {
  type        = string
  description = "Absolute or root-module-relative path to the JSON file containing 'policyRule' and optionally 'parameters' keys."
}

variable "mode" {
  type        = string
  description = "Policy mode. Use 'All' for resource group, subscription, and all resource types; 'Indexed' for resource types that support tags and location."
  default     = "All"

  validation {
    condition     = contains(["All", "Indexed"], var.mode)
    error_message = "mode must be 'All' or 'Indexed'."
  }
}

variable "management_group_id" {
  type        = string
  description = "The resource ID of the management group to scope this policy definition to (e.g. /providers/Microsoft.Management/managementGroups/mg-platform)."
}

variable "metadata" {
  description = "Metadata to attach to the policy definition."
  type = object({
    category = string
    version  = string
    owner    = optional(string, "platform-team")
  })
  default = {
    category = "General"
    version  = "1.0.0"
    owner    = "platform-team"
  }
}
