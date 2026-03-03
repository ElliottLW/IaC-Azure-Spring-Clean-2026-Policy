variable "platform_mg_name" {
  type        = string
  description = "Name (not display name) of the platform management group."
  default     = "mg-platform"
}

variable "landing_zones_mg_name" {
  type        = string
  description = "Name (not display name) of the landing zones management group."
  default     = "mg-landing-zones"
}

variable "allowed_locations" {
  type        = list(string)
  description = "List of Azure regions permitted for resource deployment in production. Typically a subset of nonprod allowed regions."
  default     = ["uksouth", "ukwest"]
}

variable "log_analytics_workspace_id" {
  type        = string
  description = "Full resource ID of the central Log Analytics workspace for diagnostic settings enforcement."
}
