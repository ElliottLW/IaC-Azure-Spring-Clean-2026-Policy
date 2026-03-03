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
  # Authenticates via environment variables or OIDC in CI.
  # Required env vars: ARM_TENANT_ID, ARM_SUBSCRIPTION_ID, ARM_CLIENT_ID
  # (+ ARM_CLIENT_SECRET for SP, or OIDC token in GitHub Actions)
}

# ──────────────────────────────────────────────────────────────────────────────
# Management Group data sources
# ──────────────────────────────────────────────────────────────────────────────
# All policy definitions and initiatives are created at the platform MG, which
# is the common ancestor of landing-zones in a standard ALZ hierarchy:
#
#   Tenant Root
#   └─ mg-platform          ← definitions + platform assignment live here
#      └─ mg-landing-zones  ← landing-zone assignment lives here
#
# If your MG names differ, update var.platform_mg_name and var.landing_zones_mg_name.

data "azurerm_management_group" "platform" {
  name = var.platform_mg_name
}

data "azurerm_management_group" "landing_zones" {
  name = var.landing_zones_mg_name
}

# ──────────────────────────────────────────────────────────────────────────────
# Policy Definitions
# ──────────────────────────────────────────────────────────────────────────────
# Definitions are created at the platform MG so they can be assigned anywhere
# in the subtree (platform MG itself + landing-zones MG below it).

module "deny_public_ip" {
  source = "../../modules/policy_definition"

  name                = "deny-public-ip-on-nics"
  display_name        = "Deny public IP on network interfaces"
  description         = "Prevents network interfaces from having a public IP address attached. Blocks lateral internet exposure inside landing zones."
  policy_json_path    = "${path.module}/../../../policies/definitions/network/deny-public-ip.json"
  mode                = "All"
  management_group_id = data.azurerm_management_group.platform.id

  metadata = {
    category = "Network"
    version  = "1.0.0"
    owner    = "platform-team"
  }
}

module "require_tags" {
  source = "../../modules/policy_definition"

  name                = "require-environment-cost-tags"
  display_name        = "Require environment and costCenter tags"
  description         = "Enforces the presence of configurable tag keys on all Indexed resources. Defaults to 'environment' and 'costCenter'."
  policy_json_path    = "${path.module}/../../../policies/definitions/governance/require-tags.json"
  mode                = "Indexed"
  management_group_id = data.azurerm_management_group.platform.id

  metadata = {
    category = "Tags"
    version  = "1.0.0"
    owner    = "platform-team"
  }
}

module "allowed_locations" {
  source = "../../modules/policy_definition"

  name                = "allowed-azure-locations"
  display_name        = "Restrict deployments to approved Azure regions"
  description         = "Denies resource creation outside the approved Azure region list. Exempts 'global' and B2C directory resources."
  policy_json_path    = "${path.module}/../../../policies/definitions/compliance/allowed-locations.json"
  mode                = "Indexed"
  management_group_id = data.azurerm_management_group.platform.id

  metadata = {
    category = "Compliance"
    version  = "1.0.0"
    owner    = "platform-team"
  }
}

module "require_diagnostics" {
  source = "../../modules/policy_definition"

  name                = "require-diagnostics-keyvault"
  display_name        = "Require diagnostic settings on Key Vault and Storage"
  description         = "Audits Key Vault and Storage Account resources that do not send diagnostic logs to the central Log Analytics workspace."
  policy_json_path    = "${path.module}/../../../policies/definitions/monitoring/require-diagnostics-key-services.json"
  mode                = "All"
  management_group_id = data.azurerm_management_group.platform.id

  metadata = {
    category = "Monitoring"
    version  = "1.0.0"
    owner    = "platform-team"
  }
}

# ──────────────────────────────────────────────────────────────────────────────
# Platform Baseline Initiative
# Scope: platform MG  |  Policies: require-tags + allowed-locations + diagnostics
# ──────────────────────────────────────────────────────────────────────────────
module "platform_baseline_initiative" {
  source = "../../modules/policy_initiative"

  name                = "platform-baseline"
  display_name        = "Platform Baseline Policy Initiative"
  description         = "Governance, compliance, and monitoring guardrails for the platform management group."
  management_group_id = data.azurerm_management_group.platform.id

  metadata = {
    category = "General"
    version  = "1.0.0"
  }

  # Initiative-level parameters let assignment callers override values without
  # re-wiring the initiative. The '[parameters(...)]' expressions below pass them
  # through to the individual policy definitions at evaluation time.
  parameters = jsonencode({
    allowedLocations = {
      type = "Array"
      metadata = {
        displayName = "Allowed Locations"
        description = "Azure regions permitted for resource deployment."
      }
      defaultValue = var.allowed_locations
    }
    tagName1 = {
      type         = "String"
      defaultValue = "environment"
      metadata     = { displayName = "First Required Tag Key" }
    }
    tagName2 = {
      type         = "String"
      defaultValue = "costCenter"
      metadata     = { displayName = "Second Required Tag Key" }
    }
    taggingEffect = {
      type          = "String"
      defaultValue  = "deny"
      allowedValues = ["audit", "deny", "disabled"]
      metadata      = { displayName = "Tagging Policy Effect" }
    }
    diagnosticsEffect = {
      type          = "String"
      defaultValue  = "AuditIfNotExists"
      allowedValues = ["AuditIfNotExists", "Disabled"]
      metadata      = { displayName = "Diagnostics Policy Effect" }
    }
    logAnalyticsWorkspaceId = {
      type = "String"
      metadata = {
        displayName = "Log Analytics Workspace Resource ID"
        description = "Full resource ID of the central Log Analytics workspace."
      }
    }
  })

  member_definitions = [
    {
      id           = module.require_tags.id
      reference_id = "require-tags"
      parameters = {
        tagName1 = "[parameters('tagName1')]"
        tagName2 = "[parameters('tagName2')]"
        effect   = "[parameters('taggingEffect')]"
      }
    },
    {
      id           = module.allowed_locations.id
      reference_id = "allowed-locations"
      parameters = {
        allowedLocations = "[parameters('allowedLocations')]"
        effect           = "deny"
      }
    },
    {
      id           = module.require_diagnostics.id
      reference_id = "require-diagnostics-key-services"
      parameters = {
        logAnalyticsWorkspaceId = "[parameters('logAnalyticsWorkspaceId')]"
        effect                  = "[parameters('diagnosticsEffect')]"
      }
    }
  ]
}

# ──────────────────────────────────────────────────────────────────────────────
# Landing Zone Baseline Initiative
# Scope: landing-zones MG  |  Policies: deny-public-ip + require-tags + allowed-locations
# ──────────────────────────────────────────────────────────────────────────────
module "landing_zone_baseline_initiative" {
  source = "../../modules/policy_initiative"

  name                = "landing-zone-baseline"
  display_name        = "Landing Zone Baseline Policy Initiative"
  description         = "Network, governance, and compliance guardrails for landing zone subscriptions. Tagging starts as audit to give workload teams a remediation window."
  management_group_id = data.azurerm_management_group.platform.id # defined at platform so it can assign to landing-zones child

  metadata = {
    category = "General"
    version  = "1.0.0"
  }

  parameters = jsonencode({
    allowedLocations = {
      type         = "Array"
      defaultValue = var.allowed_locations
      metadata     = { displayName = "Allowed Locations" }
    }
    tagName1 = {
      type         = "String"
      defaultValue = "environment"
      metadata     = { displayName = "First Required Tag Key" }
    }
    tagName2 = {
      type         = "String"
      defaultValue = "costCenter"
      metadata     = { displayName = "Second Required Tag Key" }
    }
    taggingEffect = {
      type          = "String"
      defaultValue  = "audit"
      allowedValues = ["audit", "deny", "disabled"]
      metadata      = { displayName = "Tagging Policy Effect" }
    }
    locationEffect = {
      type          = "String"
      defaultValue  = "audit"
      allowedValues = ["audit", "deny", "disabled"]
      metadata      = { displayName = "Location Policy Effect" }
    }
  })

  member_definitions = [
    {
      id           = module.deny_public_ip.id
      reference_id = "deny-public-ip"
      parameters   = {} # no parameters – effect is always deny, hardcoded in the policy rule
    },
    {
      id           = module.require_tags.id
      reference_id = "require-tags"
      parameters = {
        tagName1 = "[parameters('tagName1')]"
        tagName2 = "[parameters('tagName2')]"
        effect   = "[parameters('taggingEffect')]"
      }
    },
    {
      id           = module.allowed_locations.id
      reference_id = "allowed-locations"
      parameters = {
        allowedLocations = "[parameters('allowedLocations')]"
        effect           = "[parameters('locationEffect')]"
      }
    }
  ]
}

# ──────────────────────────────────────────────────────────────────────────────
# Policy Assignments
# ──────────────────────────────────────────────────────────────────────────────

module "assign_platform_baseline" {
  source = "../../modules/policy_assignment"

  name          = "plat-base-np"
  display_name  = "Platform Baseline – Non-Production"
  description   = "Assigns the platform baseline initiative to the platform management group in non-production."
  scope         = data.azurerm_management_group.platform.id
  definition_id = module.platform_baseline_initiative.id

  # enforce = false keeps the assignment in DoNotEnforce mode so you can
  # validate compliance state before turning on hard blocking.
  enforce = false

  parameters = {
    allowedLocations        = var.allowed_locations
    tagName1                = "environment"
    tagName2                = "costCenter"
    taggingEffect           = "audit"
    diagnosticsEffect       = "AuditIfNotExists"
    logAnalyticsWorkspaceId = var.log_analytics_workspace_id
  }

  non_compliance_message = "Resource does not comply with the Platform Baseline initiative. Review tagging, location, and diagnostic settings requirements."
}

module "assign_landing_zone_baseline" {
  source = "../../modules/policy_assignment"

  name          = "lz-base-np"
  display_name  = "Landing Zone Baseline – Non-Production"
  description   = "Assigns the landing zone baseline initiative to the landing-zones management group in non-production."
  scope         = data.azurerm_management_group.landing_zones.id
  definition_id = module.landing_zone_baseline_initiative.id

  enforce = false

  parameters = {
    allowedLocations = var.allowed_locations
    tagName1         = "environment"
    tagName2         = "costCenter"
    taggingEffect    = "audit"
    locationEffect   = "audit"
  }

  non_compliance_message = "Resource does not comply with the Landing Zone Baseline initiative. Review public IP, tagging, and region requirements."
}
