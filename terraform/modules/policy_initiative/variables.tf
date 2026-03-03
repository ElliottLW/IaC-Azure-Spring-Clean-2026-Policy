variable "name" {
  type        = string
  description = "The unique name for the policy set definition (initiative)."
}

variable "display_name" {
  type        = string
  description = "The friendly display name shown in the Azure Portal."
}

variable "description" {
  type        = string
  description = "A human-readable description of what this initiative enforces."
  default     = ""
}

variable "management_group_id" {
  type        = string
  description = "The resource ID of the management group to scope this initiative to."
}

variable "metadata" {
  description = "Metadata for the initiative."
  type = object({
    category = string
    version  = string
  })
  default = {
    category = "General"
    version  = "1.0.0"
  }
}

# Initiative-level parameters, pre-encoded as a JSON string.
# Use jsonencode() in the calling module, e.g.:
#   parameters = jsonencode({
#     allowedLocations = {
#       type         = "Array"
#       defaultValue = ["uksouth", "ukwest"]
#       metadata     = { displayName = "Allowed Locations" }
#     }
#   })
variable "parameters" {
  type        = string
  description = "JSON-encoded string of initiative-level parameter definitions. These are passed through to member policy parameters using '[parameters(\"name\")]' expressions."
  default     = "{}"
}

variable "member_definitions" {
  description = "List of policy definitions to include in this initiative. Each entry maps a definition ID to a policy reference ID and an optional parameter passthrough map."
  type = list(object({
    id           = string
    reference_id = string
    # Keys are policy-level parameter names; values are either literal values or
    # initiative-parameter references like "[parameters('tagName1')]".
    parameters = optional(map(string), {})
  }))
}
