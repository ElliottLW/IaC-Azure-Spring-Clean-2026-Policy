# Azure Policy Terraform Framework

> **"Mini EPAC for Terraform"** — a data‑driven, module‑based baseline for platform teams enforcing Azure Policy across a management group hierarchy using Terraform.

This repo implements a fully working, opinionated pattern for managing Azure Policy at scale:

- **Policy artefacts as first-class JSON** — policy rules live in `policies/definitions/` and are read at plan time, not buried in HCL strings
- **Three thin Terraform modules** — `policy_definition`, `policy_initiative`, and `policy_assignment` hide all provider boilerplate so callers only supply typed variables
- **Data-driven baseline** — 4 concrete policies grouped into 2 initiatives covering network security, governance, compliance, and monitoring
- **Two-layer deployment model** — the nonprod workspace owns all definitions and initiatives; the prod workspace references them via data sources and adds stricter assignment effects
- **Audit-first enforcement** — nonprod assignments use `enforce = false` and `audit` effects so teams can see compliance state before any deny takes effect

The framework has been live-deployed and validated against a real Azure tenant (see [Deployment](#deployment)).

---

## Contents

- [Azure Policy Terraform Framework](#azure-policy-terraform-framework)
  - [Contents](#contents)
  - [Use case](#use-case)
  - [What gets deployed](#what-gets-deployed)
  - [Repo layout](#repo-layout)
  - [Management group hierarchy assumed](#management-group-hierarchy-assumed)
  - [Baseline policies](#baseline-policies)
  - [Initiatives](#initiatives)
  - [Two-layer deployment model](#two-layer-deployment-model)
  - [Prerequisites](#prerequisites)
  - [Quick start](#quick-start)
  - [Deployment](#deployment)
  - [Module reference](#module-reference)
    - [`policy_definition`](#policy_definition)
    - [`policy_initiative`](#policy_initiative)
    - [`policy_assignment`](#policy_assignment)
  - [Adding a new policy](#adding-a-new-policy)
  - [Cleanup](#cleanup)
  - [CI/CD](#cicd)
  - [Frequently asked questions](#frequently-asked-questions)
  - [Contributing](#contributing)

---

## What gets deployed

Running `terraform apply` in `terraform/env/nonprod` creates **8 Azure resources**:

| # | Resource type | Name |
|---|---|---|
| 1 | `azurerm_policy_definition` | `deny-public-ip-on-nics` |
| 2 | `azurerm_policy_definition` | `require-resource-tags` |
| 3 | `azurerm_policy_definition` | `allowed-locations` |
| 4 | `azurerm_policy_definition` | `require-diagnostics-key-services` |
| 5 | `azurerm_policy_set_definition` | `platform-baseline` |
| 6 | `azurerm_policy_set_definition` | `landing-zone-baseline` |
| 7 | `azurerm_management_group_policy_assignment` | `plat-base-np` → `mg-platform` |
| 8 | `azurerm_management_group_policy_assignment` | `lz-base-np` → `mg-landing-zones` |

Both assignments use `enforce = false` (DoNotEnforce) so compliance is reported but nothing is blocked until you're ready.

---

## Use case

> "Platform team enforcing a security, governance, and monitoring baseline across a **platform** and **landing‑zones** management group hierarchy using Terraform."

This lines up with [Azure Landing Zones (ALZ)](https://learn.microsoft.com/en-us/azure/cloud-adoption-framework/ready/landing-zone/) and [Enterprise‑Scale](https://github.com/Azure/Enterprise-Scale). The pattern is intentionally simple enough to read in an afternoon and extend without rewriting the modules.

---

## Repo layout

```text
.
├── policies/
│   ├── definitions/
│   │   ├── network/
│   │   │   └── deny-public-ip.json               # policyRule + parameters
│   │   ├── governance/
│   │   │   └── require-tags.json
│   │   ├── compliance/
│   │   │   └── allowed-locations.json
│   │   └── monitoring/
│   │       └── require-diagnostics-key-services.json
│   └── initiatives/
│       ├── platform-baseline.json                # reference / documentation
│       └── landing-zone-baseline.json
├── terraform/
│   ├── modules/
│   │   ├── policy_definition/                    # wraps azurerm_policy_definition
│   │   ├── policy_initiative/                    # wraps azurerm_policy_set_definition
│   │   └── policy_assignment/                    # wraps azurerm_management_group_policy_assignment
│   └── env/
│       ├── nonprod/                              # full stack: definitions + initiatives + assignments
│       │   ├── main.tf
│       │   ├── variables.tf
│       │   └── terraform.tfvars.example          # copy to terraform.tfvars and populate
│       └── prod/                                 # assignments only (data-sources for definitions)
│           ├── main.tf
│           ├── variables.tf
│           └── terraform.tfvars.example
└── pipelines/
    ├── github-actions-policy.yml
    └── azure-devops-policy.yml
```

**Key ideas:**

| Decision | Rationale |
|---|---|
| JSON policy artefacts in `/policies` | Keeps policy logic readable and diffable outside Terraform |
| Three thin modules | Hide provider API surface; callers only deal with typed variables |
| `env/nonprod` creates definitions | One state file owns the shared artefacts |
| `env/prod` uses `data` sources | Prod state is small and can't accidentally delete definitions |
| `enforce = false` in nonprod | Audit-first: see compliance state before blocking |
| OIDC auth in CI | No stored secrets; works with both GitHub Actions and Azure DevOps |

---

## Management group hierarchy assumed

```text
Tenant Root Group
└── mg-platform              ← policy definitions + platform assignment
    └── mg-landing-zones     ← landing-zone assignment
```

> If your MG names differ, update `platform_mg_name` and `landing_zones_mg_name` in `terraform.tfvars`.

If `mg-landing-zones` is a *sibling* of `mg-platform` (not a child), move the policy definitions up to their common parent and set `management_group_id` on each module accordingly.

---

## Baseline policies

| File | Effect | Scope |
|---|---|---|
| `network/deny-public-ip.json` | `deny` (hardcoded) | `Microsoft.Network/networkInterfaces` with a public IP attached |
| `governance/require-tags.json` | configurable (`audit`/`deny`) | All `Indexed` resources missing `tagName1` or `tagName2` |
| `compliance/allowed-locations.json` | configurable (`audit`/`deny`) | Resources deployed outside `allowedLocations` |
| `monitoring/require-diagnostics-key-services.json` | `AuditIfNotExists` | Key Vault and Storage Account resources without diagnostic settings pointing to the central Log Analytics workspace |

Each JSON file contains a `policyRule` block and a `parameters` block — the two fields the `policy_definition` module extracts and passes to the azurerm provider.

### ⚠️ Azure Policy alias constraint: `deny-public-ip`

The `deny-public-ip` policy uses a `not / notLike` pattern on the `ipConfigurations[*].publicIPAddress.id` alias rather than a `count` expression:

```json
"if": {
  "allOf": [
    { "field": "type", "equals": "Microsoft.Network/networkInterfaces" },
    {
      "not": {
        "field": "Microsoft.Network/networkInterfaces/ipConfigurations[*].publicIPAddress.id",
        "notLike": "*"
      }
    }
  ]
}
```

**Why not `count`?** The Azure Policy `count.field` evaluator only accepts top-level `[*]` aliases — it rejects nested property paths such as `ipConfigurations[*].publicIPAddress.id` with an `InvalidCountExpression` error at apply time. This is **not** caught by `terraform validate` (which only checks HCL syntax and provider schema) — it is enforced by the Azure Policy engine when the definition is created. The `not / notLike "*"` pattern is the correct idiom for testing whether any array member's nested property is populated.

---

## Initiatives

| Initiative | Member policies | Typical scope |
|---|---|---|
| `platform-baseline` | require-tags + allowed-locations + require-diagnostics | Platform MG |
| `landing-zone-baseline` | deny-public-ip + require-tags + allowed-locations | Landing Zones MG |

Initiative JSON files in `policies/initiatives/` document the initiative structure in a format similar to Azure Policy native initiative definitions. Terraform reads the individual policy definition JSON files; the initiative wiring happens in `terraform/env/*/main.tf`.

---

## Two-layer deployment model

```
Layer 1 (nonprod workspace)
  ├── azurerm_policy_definition   × 4
  ├── azurerm_policy_set_definition × 2
  └── azurerm_management_group_policy_assignment × 2  (enforce=false, audit effects)

Layer 2 (prod workspace)
  └── azurerm_management_group_policy_assignment × 2  (enforce=true, deny effects)
      uses data.azurerm_policy_set_definition to reference Layer 1 artefacts
```

This mirrors the layered approach used in EPAC and ALZ Terraform accelerators. State files are separate so a prod apply cannot delete a policy definition that nonprod created.

---

## Prerequisites

| Tool | Minimum version |
|---|---|
| Terraform | 1.5.0 |
| azurerm provider | ~> 3.80 |
| Azure CLI | latest (for local auth) |

**Azure RBAC requirements** for the identity running Terraform:

| Role | Scope | Purpose |
|---|---|---|
| `Resource Policy Contributor` | Management Group | Create/update/delete policy definitions and assignments |
| `Management Group Contributor` | Management Group | Read MG hierarchy |

> For CI/CD with a remote Terraform backend, also add `Reader` on the backend resource group and `Storage Blob Data Contributor` on the storage account.

---

## Quick start

### 1. Clone and configure

```bash
git clone https://github.com/<your-org>/azure-policy-terraform-framework
cd azure-policy-terraform-framework
```

### 2. Create your management groups

If they don't already exist, create the MGs the framework targets:

```bash
# mg-platform as a child of the tenant root
az account management-group create \
  --name mg-platform \
  --display-name "Platform" \
  --parent <tenant-root-id>

# mg-landing-zones as a child of mg-platform
az account management-group create \
  --name mg-landing-zones \
  --display-name "Landing Zones" \
  --parent mg-platform
```

### 3. Create tfvars for nonprod

```bash
cp terraform/env/nonprod/terraform.tfvars.example terraform/env/nonprod/terraform.tfvars
# Edit terraform/env/nonprod/terraform.tfvars with your values
```

Minimum required values:

```hcl
platform_mg_name         = "mg-platform"
landing_zones_mg_name    = "mg-landing-zones"
allowed_locations        = ["uksouth", "ukwest", "northeurope", "westeurope"]
log_analytics_workspace_id = "/subscriptions/<sub-id>/resourceGroups/<rg>/providers/Microsoft.OperationalInsights/workspaces/<name>"
```

### 4. Authenticate

```bash
az login
az account set --subscription "<your-subscription-id>"
```

### 5. Initialise and deploy nonprod

```bash
cd terraform/env/nonprod
terraform init
terraform plan  -var-file=terraform.tfvars -out=tfplan
terraform apply tfplan
```

> **Remote backend**: the `main.tf` files ship without a backend block so `terraform init` defaults to local state — ideal for first-time testing. To use Azure Blob Storage, add a `backend "azurerm" {}` block to the relevant `main.tf` and run `terraform init -backend-config=...`. The CI/CD pipelines pass backend config via environment variables and `-backend-config` flags so no changes to the HCL are needed in CI.

### 6. Review compliance, then deploy prod

Once nonprod is green in the Azure Policy compliance blade:

```bash
cd ../prod
cp terraform.tfvars.example terraform.tfvars
# Edit with prod values

terraform init
terraform plan  -var-file=terraform.tfvars -out=tfplan
terraform apply tfplan
```

---

## Deployment

This framework has been live-deployed and validated against a real Azure tenant:

| Item | Value |
|---|---|
| Terraform version | 1.14.3 |
| azurerm provider | 3.117.1 |
| Subscription | MPN - ANS |
| Management groups | `mg-platform` (root child) → `mg-landing-zones` (child of mg-platform) |
| Resources deployed | 8 (4 definitions + 2 initiatives + 2 assignments) |
| State | Local (no backend) |

**Validation steps run:**

1. `terraform fmt -recursive terraform/` — clean, zero formatting issues after auto-fix
2. `terraform validate` — clean on both `nonprod` and `prod` workspaces
3. `terraform apply` — all 8 resources created successfully on first apply after fixing the `deny-public-ip` alias issue (see [Baseline policies](#baseline-policies))

**Bug discovered at apply time (not by validate):**

The original `deny-public-ip` rule used `count.field` targeting a nested path `ipConfigurations[*].publicIPAddress.id`. The Azure Policy engine rejected this with `InvalidCountExpression` when creating the definition — `count.field` only accepts top-level array aliases. Fixed to a `not / notLike "*"` pattern. See the [Baseline policies](#baseline-policies) section for the corrected rule.

---

## Module reference

### `policy_definition`

Creates a custom `azurerm_policy_definition` from a JSON file.

```hcl
module "deny_public_ip" {
  source = "../../modules/policy_definition"

  name                = "deny-public-ip-on-nics"
  display_name        = "Deny public IP on network interfaces"
  policy_json_path    = "${path.module}/../../../policies/definitions/network/deny-public-ip.json"
  mode                = "All"
  management_group_id = data.azurerm_management_group.platform.id

  metadata = {
    category = "Network"
    version  = "1.0.0"
    owner    = "platform-team"
  }
}
```

| Input | Type | Required | Description |
|---|---|---|---|
| `name` | `string` | ✅ | Resource name (unique within the MG) |
| `display_name` | `string` | ✅ | Portal display name |
| `policy_json_path` | `string` | ✅ | Path to JSON with `policyRule` (+ optional `parameters`) |
| `mode` | `string` | — | `All` (default) or `Indexed` |
| `management_group_id` | `string` | ✅ | MG resource ID |
| `metadata` | `object` | — | `category`, `version`, `owner` |

Outputs: `id`, `name`, `definition` (object with id + name).

---

### `policy_initiative`

Creates a custom `azurerm_policy_set_definition` from a list of definition IDs.

```hcl
module "platform_baseline_initiative" {
  source = "../../modules/policy_initiative"

  name                = "platform-baseline"
  display_name        = "Platform Baseline Policy Initiative"
  management_group_id = data.azurerm_management_group.platform.id

  metadata = { category = "General", version = "1.0.0" }

  parameters = jsonencode({
    allowedLocations = {
      type         = "Array"
      defaultValue = ["uksouth", "ukwest"]
    }
  })

  member_definitions = [
    {
      id           = module.allowed_locations.id
      reference_id = "allowed-locations"
      parameters = {
        allowedLocations = "[parameters('allowedLocations')]"
        effect           = "deny"
      }
    }
  ]
}
```

| Input | Type | Required | Description |
|---|---|---|---|
| `name` | `string` | ✅ | Resource name |
| `display_name` | `string` | ✅ | Portal display name |
| `management_group_id` | `string` | ✅ | MG resource ID |
| `parameters` | `string` | — | `jsonencode()`-ed initiative-level parameters |
| `member_definitions` | `list(object)` | ✅ | Each entry: `id`, `reference_id`, `parameters` map |

`parameters` values in `member_definitions` can be literal strings (`"deny"`) or initiative parameter references (`"[parameters('taggingEffect')]"`). The module wraps them in the `{ value = "..." }` envelope the API requires.

Outputs: `id`, `name`.

---

### `policy_assignment`

Creates an `azurerm_management_group_policy_assignment`.

```hcl
module "assign_platform_baseline" {
  source = "../../modules/policy_assignment"

  name          = "plat-base-np"
  display_name  = "Platform Baseline – Non-Production"
  scope         = data.azurerm_management_group.platform.id
  definition_id = module.platform_baseline_initiative.id
  enforce       = false

  parameters = {
    allowedLocations        = var.allowed_locations   # list
    taggingEffect           = "audit"                 # string
    logAnalyticsWorkspaceId = var.log_analytics_workspace_id
  }

  non_compliance_message = "Resource is non-compliant with the Platform Baseline initiative."
}
```

| Input | Type | Required | Description |
|---|---|---|---|
| `name` | `string` | ✅ | Assignment name (unique at scope) |
| `scope` | `string` | ✅ | Management group resource ID |
| `definition_id` | `string` | ✅ | Policy or initiative resource ID |
| `parameters` | `any` | — | Map of name → value (strings, lists, booleans) |
| `enforce` | `bool` | — | `false` = DoNotEnforce / audit mode |
| `non_compliance_message` | `string` | — | Portal message shown to users |
| `identity_type` | `string` | — | `None` (default) or `SystemAssigned` for DINE/Modify |
| `role_definition_ids` | `list(string)` | — | Roles for the managed identity |
| `not_scopes` | `list(string)` | — | Scopes excluded from the assignment |

Outputs: `id`, `name`, `identity_principal_id`.

---

## Adding a new policy

1. **Write the policy rule** in `policies/definitions/<category>/<your-policy>.json`:

    ```json
    {
      "policyRule": {
        "if": { ... },
        "then": { "effect": "[parameters('effect')]" }
      },
      "parameters": {
        "effect": {
          "type": "String",
          "defaultValue": "audit",
          "allowedValues": ["audit", "deny", "disabled"]
        }
      }
    }
    ```

2. **Register it in Terraform** by adding a `policy_definition` module call in `terraform/env/nonprod/main.tf`:

    ```hcl
    module "my_new_policy" {
      source              = "../../modules/policy_definition"
      name                = "my-new-policy"
      display_name        = "My New Policy"
      policy_json_path    = "${path.module}/../../../policies/definitions/<category>/<your-policy>.json"
      mode                = "Indexed"
      management_group_id = data.azurerm_management_group.platform.id
      metadata            = { category = "<Category>", version = "1.0.0" }
    }
    ```

3. **Add it to an initiative** by appending to the relevant `member_definitions` list:

    ```hcl
    {
      id           = module.my_new_policy.id
      reference_id = "my-new-policy"
      parameters   = { effect = "[parameters('taggingEffect')]" }
    }
    ```

4. **Open a PR** — the pipeline runs `fmt`, `validate`, and `plan` automatically and posts the plan as a PR comment.

---

## Cleanup

To remove everything this framework deployed (useful after a test deployment):

```bash
# Remove nonprod resources first (owns definitions, initiatives, and assignments)
cd terraform/env/nonprod
terraform destroy -var-file=terraform.tfvars

# If prod was also applied, destroy it first before nonprod
# because prod assignments reference definitions owned by nonprod
cd ../prod
terraform destroy -var-file=terraform.tfvars
```

To remove the test management groups created for validation:

```bash
az account management-group delete --name mg-landing-zones
az account management-group delete --name mg-platform
```

> Management groups cannot be deleted if they have child subscriptions or other MGs. Move or remove those first.

---

## CI/CD

Two pipeline files are provided in `pipelines/`. Both follow the same stage progression:

```
Lint & Validate → Plan (nonprod) → Apply (nonprod) → Plan (prod) → Apply (prod)
```

- **PR / branch builds**: run Lint & Validate + Plan (nonprod) only. The plan output is posted as a PR comment (GitHub Actions) or published as a pipeline artifact (Azure DevOps).
- **Merge to `main`**: runs the full sequence. Prod apply requires a manual approval gate.

### GitHub Actions setup

1. Create a **federated credential** on your App Registration for each GitHub environment (`nonprod`, `prod`).
2. Add repository secrets: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`.
3. Add per-environment secrets: `NONPROD_LOG_ANALYTICS_ID`, `PROD_LOG_ANALYTICS_ID`.
4. Add repository variables: `BACKEND_RESOURCE_GROUP`, `BACKEND_STORAGE_ACCOUNT`, `BACKEND_CONTAINER`.
5. Create two GitHub Environments (`nonprod`, `prod`) — add a required reviewer approval check to `prod`.
6. Copy or symlink `pipelines/github-actions-policy.yml` to `.github/workflows/policy.yml` to activate it.

### Azure DevOps setup

1. Create a service connection named `azure-policy-sc` using **Workload Identity Federation** (Project Settings → Service connections). Update the `azureServiceConnection` variable at the top of the pipeline file if you use a different name.
2. Create two variable groups in Library: `policy-nonprod-vars` and `policy-prod-vars` (see the comment header in the pipeline file for required keys).
3. Create two Environments in Pipelines → Environments: `nonprod` and `prod`. Add a required approval check to `prod`.
4. Import the pipeline from `pipelines/azure-devops-policy.yml`.

---

## Frequently asked questions

**Q: Why are policy definitions created in nonprod rather than a separate "policy-defs" workspace?**

For a first-time setup, one workspace is simpler. As the estate grows, extract definitions into a dedicated `terraform/env/shared` workspace, have nonprod and prod reference them via `data` sources (as prod already does), and use [Terraform remote state](https://developer.hashicorp.com/terraform/language/state/remote-state-data) to share outputs between stacks.

**Q: Why not use `azurerm_policy_assignment` instead of `azurerm_management_group_policy_assignment`?**

The generic `azurerm_policy_assignment` resource was deprecated in azurerm 3.x in favour of scope-specific resources. Using `azurerm_management_group_policy_assignment` is the current recommended approach and avoids implicit scope detection.

**Q: How do I add a `DeployIfNotExists` policy with remediation?**

Set `identity_type = "SystemAssigned"` and `location = "uksouth"` on the assignment module, and pass the required role definition IDs in `role_definition_ids`. The module creates the `azurerm_role_assignment` resources automatically.

**Q: Can I target subscription scope instead of management group?**

The `policy_assignment` module currently wraps `azurerm_management_group_policy_assignment`. For subscription-scoped assignments, duplicate the module and swap the resource type to `azurerm_subscription_policy_assignment` — the variable interface is identical.

---

## Contributing

1. Fork the repo and create a feature branch.
2. Add your policy JSON under `policies/definitions/<category>/`.
3. Wire it up in a module call in the relevant env.
4. Run `terraform fmt -recursive terraform/` before pushing.
5. Open a PR — the pipeline will run `fmt`, `validate`, and `plan` automatically.
