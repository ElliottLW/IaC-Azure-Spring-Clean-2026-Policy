variable "platform_mg_name" {
  type        = string
  description = "Name (not display name) of the platform management group (e.g. 'mg-platform'). This is where policy definitions and initiatives are created."
  default     = "mg-platform"
}

variable "landing_zones_mg_name" {
  type        = string
  description = "Name (not display name) of the landing zones management group (e.g. 'mg-landing-zones'). Must be a child of the platform MG or share a common parent."
  default     = "mg-landing-zones"
}

variable "allowed_locations" {
  type        = list(string)
  description = "List of Azure regions that resources are permitted to deploy into. Passed to both the platform and landing-zone initiatives."
  default     = ["uksouth", "ukwest", "northeurope", "westeurope"]
}

variable "log_analytics_workspace_id" {
  type        = string
  description = "Full resource ID of the central Log Analytics workspace used for the diagnostic settings policy (e.g. /subscriptions/.../resourceGroups/.../providers/Microsoft.OperationalInsights/workspaces/...)."
  # No default – this must be set per-environment.
}
