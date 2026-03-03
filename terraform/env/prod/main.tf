terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.80"
    }
  }
}

provider "azurerm" {
  features {}
}

# ──────────────────────────────────────────────────────────────────────────────
# ARCHITECTURE NOTE
# ──────────────────────────────────────────────────────────────────────────────
# In a real platform-engineering setup there are two layers:
#
#  Layer 1 – Shared (managed by terraform/env/nonprod, or a dedicated "policy-defs" workspace)
#             Creates policy definitions and policy set definitions (initiatives)
#             at the platform management group.
#
#  Layer 2 – Per-environment (THIS file)
#             References the shared definitions via data sources and creates
#             assignments only. This keeps prod state small and focused on
#             enforcement, and avoids accidental changes to shared artefacts.
#
# In prod, effects are flipped to full enforcement (deny / AuditIfNotExists
# with enforce = true) once the nonprod audit period has passed.
# ──────────────────────────────────────────────────────────────────────────────

data "azurerm_management_group" "platform" {
  name = var.platform_mg_name
}

data "azurerm_management_group" "landing_zones" {
  name = var.landing_zones_mg_name
}

# ──────────────────────────────────────────────────────────────────────────────
# Reference existing initiatives (created in the nonprod / shared workspace)
# ──────────────────────────────────────────────────────────────────────────────
data "azurerm_policy_set_definition" "platform_baseline" {
  name                  = "platform-baseline"
  management_group_name = var.platform_mg_name
}

data "azurerm_policy_set_definition" "landing_zone_baseline" {
  name                  = "landing-zone-baseline"
  management_group_name = var.platform_mg_name
}

# ──────────────────────────────────────────────────────────────────────────────
# Policy Assignments – Production
#
# Key differences vs nonprod:
#   • enforce = true  → resources that violate policy are blocked / non-compliant
#   • taggingEffect   = "deny"  (was "audit" in nonprod)
#   • locationEffect  = "deny"  (was "audit" in nonprod)
# ──────────────────────────────────────────────────────────────────────────────

module "assign_platform_baseline_prod" {
  source = "../../modules/policy_assignment"

  name          = "plat-base-prod"
  display_name  = "Platform Baseline – Production"
  description   = "Enforces the platform baseline initiative across the platform management group in production."
  scope         = data.azurerm_management_group.platform.id
  definition_id = data.azurerm_policy_set_definition.platform_baseline.id

  enforce = true

  parameters = {
    allowedLocations        = var.allowed_locations
    tagName1                = "environment"
    tagName2                = "costCenter"
    taggingEffect           = "deny"
    diagnosticsEffect       = "AuditIfNotExists"
    logAnalyticsWorkspaceId = var.log_analytics_workspace_id
  }

  non_compliance_message = "Resource does not comply with the Platform Baseline initiative. Tagging, location, and diagnostic settings are mandatory in production."
}

module "assign_landing_zone_baseline_prod" {
  source = "../../modules/policy_assignment"

  name          = "lz-base-prod"
  display_name  = "Landing Zone Baseline – Production"
  description   = "Enforces the landing zone baseline initiative across landing zone subscriptions in production."
  scope         = data.azurerm_management_group.landing_zones.id
  definition_id = data.azurerm_policy_set_definition.landing_zone_baseline.id

  enforce = true

  parameters = {
    allowedLocations = var.allowed_locations
    tagName1         = "environment"
    tagName2         = "costCenter"
    taggingEffect    = "deny"
    locationEffect   = "deny"
  }

  non_compliance_message = "Resource does not comply with the Landing Zone Baseline initiative. Public IPs, invalid regions, and missing tags are blocked in production."
}
