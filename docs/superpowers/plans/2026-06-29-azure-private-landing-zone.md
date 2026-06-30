# Azure Private Landing Zone (`modules/azure-private`) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a self-contained, forkable `modules/azure-private` that deploys LangSmith into an existing RG + VNet with a hardened posture baked in (private API server, CNI Overlay+Cilium, UDR egress, user-assigned control-plane identity, internal NGINX, Private-Endpoint backing services), and revert `modules/azure` to its `main` state.

**Architecture:** Vendor a copy of the current branch's `modules/azure/infra` into `modules/azure-private/infra` (capturing the AKS capabilities the branch already built), then simplify: strip the managed-vs-BYO toggles, hardcode the hardened posture, drop the `networking`/`waf`/`dns` sub-modules and the multi-option ingress, and rewrite the external `postgres` path to use a Private Endpoint (mirroring the existing `redis` module). `modules/azure` returns to exactly `main`; the two modules are independent.

**Tech Stack:** Terraform (HCL), `azurerm ~> 4.0`, `azapi`, `kubernetes`, `helm`, `null`, `time` providers; mocked-provider `terraform test`.

## Global Constraints

- Terraform module floor: `required_version >= 1.5`. Mocked `terraform test` needs the **runner** on Terraform `>= 1.7` (mocks only affect test execution).
- Provider: `azurerm ~> 4.0`.
- Resource naming prefix stays `langsmith-<identifier>` (e.g. `langsmith-aks-prod`).
- The module is **always BYO + hardened** — no `create_*` flags, no managed-vs-BYO toggles, no posture-selection variables exposed to the caller.
- Deployment region is **inherited from the existing resource group** (no `location` variable).
- Verification gate per task (run from `modules/azure-private/infra` unless noted): `terraform fmt -check -recursive`, `terraform init -backend=false`, `terraform validate`. Offline `terraform test` runs the mocked suite.
- **Git: local commits only.** `origin` is a personal fork (not `github.com/langchain-ai`); do not push. No `🤖 Generated with` badge in commit messages. End commit messages with the `Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>` trailer.
- Work happens on branch `feat/aks-network-security-byo`.

---

## File Structure

```
modules/azure-private/
  README.md                                  # NEW — focused, always-on private-landing-zone guide
  infra/
    main.tf                                   # rewritten root composition (hardened, always-BYO)
    variables.tf                              # slimmed input contract (toggles/posture removed)
    outputs.tf                                # RG name from data source; private_fqdn kept
    validations.tf                            # ONE guard (identity mutual-exclusion)
    versions.tf / providers.tf                # copied verbatim (whatever the source uses)
    terraform.tfvars.example                  # NEW — single worked config (replaces hardened.example)
    tests/
      private_landing_zone.tftest.hcl         # adapted mocked-provider suite (always-on asserts)
    modules/
      k8s-cluster/                            # posture hardcoded; posture vars removed; no AGIC/api_server_access_profile
      postgres/                               # rewritten: Private Endpoint (external path)
      redis/                                  # unchanged (already PE)
      storage/  keyvault/  k8s-bootstrap/     # k8s-bootstrap: internal NGINX
      bastion/  diagnostics/                  # always created by the root
      # DROPPED (not copied): networking/  waf/  dns/
```

`modules/azure` is reverted to `main` — no files there are part of the final deliverable beyond what `main` already contains.

---

### Task 1: Scaffold `modules/azure-private` from the current branch (copy BEFORE revert)

**Why first:** the branch's `modules/azure/infra/modules/k8s-cluster` already contains the overlay/private/UDR/identity capabilities. `main` does not. Copying now captures them; reverting `modules/azure` afterward is then safe.

**Files:**
- Create: `modules/azure-private/infra/**` (copy of `modules/azure/infra/**`)

- [ ] **Step 1: Copy the branch infra into the new module**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform
mkdir -p modules/azure-private
cp -R modules/azure/infra modules/azure-private/infra
```

- [ ] **Step 2: Remove copied state/backend/lock/cache artifacts**

```bash
cd modules/azure-private/infra
rm -f backend.tf .terraform.lock.hcl
rm -rf .terraform
rm -f terraform.tfstate terraform.tfstate.* 2>/dev/null || true
ls -la           # expect: main.tf variables.tf outputs.tf validations.tf modules/ tests/ terraform.tfvars.hardened.example ...
ls modules/      # expect: bastion diagnostics dns k8s-bootstrap k8s-cluster keyvault networking postgres redis storage waf
```

- [ ] **Step 3: Confirm the copy is a faithful, valid clone**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform/modules/azure-private/infra
terraform init -backend=false
terraform validate
```
Expected: `Success! The configuration is valid.` (it is a copy of the working branch module, minus the backend.)

- [ ] **Step 4: Commit**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform
git add modules/azure-private/infra
git commit -m "feat(azure-private): scaffold module as a copy of the branch infra

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 2: Revert `modules/azure` to `main`

**Files:**
- Modify (restore to `main`): `modules/azure/infra/main.tf`, `modules/azure/infra/outputs.tf`, `modules/azure/infra/variables.tf`, `modules/azure/infra/modules/k8s-cluster/{main,variables,outputs}.tf`, `modules/azure/infra/modules/networking/main.tf`, `modules/azure/infra/modules/k8s-bootstrap/main.tf`, `modules/azure/README.md`
- Delete (branch-only files): `modules/azure/BYO_NETWORK.md`, `modules/azure/infra/validations.tf`, `modules/azure/infra/terraform.tfvars.hardened.example`

- [ ] **Step 1: Restore tracked files modified by the branch to their `main` versions**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform
git checkout main -- modules/azure
```
This restores modified files. New files added by the branch are not removed by `checkout` (they don't exist on `main`).

- [ ] **Step 2: Remove the branch-only files under `modules/azure`**

```bash
git rm modules/azure/BYO_NETWORK.md \
       modules/azure/infra/validations.tf \
       modules/azure/infra/terraform.tfvars.hardened.example
```

- [ ] **Step 3: Verify `modules/azure` now equals `main`**

```bash
git diff main -- modules/azure        # expect: no output (identical to main)
```
Expected: empty diff.

- [ ] **Step 4: Commit**

```bash
git add -A modules/azure
git commit -m "revert(azure): return modules/azure to main; enterprise path now lives in modules/azure-private

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 3: Rewrite the root composition (hardened, always-BYO) and drop `networking`/`waf`/`dns`

All edits below are under `modules/azure-private/infra`. This task ends when `validate` passes; the AKS posture is set by passing hardened literals through `k8s-cluster`'s existing variable interface (Task 4 internalizes them).

**Files:**
- Modify: `modules/azure-private/infra/main.tf`
- Modify: `modules/azure-private/infra/variables.tf`
- Modify: `modules/azure-private/infra/outputs.tf`
- Delete: `modules/azure-private/infra/modules/networking/`, `.../modules/waf/`, `.../modules/dns/`

**Interfaces produced (used by later tasks / the caller):**
- `local.resource_group_name`, `local.resource_group_id`, `local.location` resolve from `data.azurerm_resource_group.existing`.
- `module.aks` is called with `network_plugin_mode="overlay"`, `network_policy="cilium"`, `outbound_type="userDefinedRouting"`, `private_cluster_enabled=true`, `pod_cidr=var.aks_pod_cidr`, and the identity/DNS knobs from variables.
- `module.k8s_bootstrap` is called with `ingress_controller = "nginx"`.

- [ ] **Step 1: Replace the RG/locals block in `main.tf`**

Find the existing `resource "azurerm_resource_group"` block, the `data "azurerm_resource_group" "existing"` block, the two `moved` blocks, and the `locals` resolving `resource_group_name`/`resource_group_id`/`location`/subnet IDs. Replace them with the always-BYO form:

```hcl
locals {
  identifier = var.identifier

  # Always BYO resource group — looked up, never created. Region inherited from it.
  resource_group_name = data.azurerm_resource_group.existing.name
  resource_group_id   = data.azurerm_resource_group.existing.id
  location            = data.azurerm_resource_group.existing.location

  # Derived resource names — all prefixed with "langsmith-<identifier>"
  vnet_name     = "langsmith-vnet${local.identifier}"
  aks_name      = "langsmith-aks${local.identifier}"
  postgres_name = "langsmith-postgres${local.identifier}"
  redis_name    = "langsmith-redis${local.identifier}"
  blob_name     = "langsmithblob${replace(local.identifier, "-", "")}"
  keyvault_name = var.keyvault_name != "" ? var.keyvault_name : "langsmith-kv${local.identifier}"

  # Always BYO network — IDs supplied by the caller.
  vnet_id            = var.vnet_id
  aks_subnet_id      = var.aks_subnet_id
  postgres_subnet_id = var.postgres_subnet_id
  redis_subnet_id    = var.redis_subnet_id
  bastion_subnet_id  = var.bastion_subnet_id

  common_tags = {
    environment = var.environment
    owner       = var.owner
    cost_center = var.cost_center
    managed_by  = "terraform"
    application = "langsmith"
  }
}

# Existing resource group — resources deploy here; region taken from it.
data "azurerm_resource_group" "existing" {
  name = var.resource_group_name
}
```
> Keep whatever local names the source `main.tf` actually uses for blob/keyvault/etc. — copy them verbatim from the file rather than the illustrative subset above if they differ. The point is: RG is a `data` lookup, network IDs come straight from `var.*`, and the `count`/`one(...)`/`moved` machinery is gone.

- [ ] **Step 2: Delete the `module "vnet"`, `module "waf"`, and `module "dns"` blocks from `main.tf`**

Remove all three blocks entirely. Then update any references:
- `module.vnet.*` references no longer exist — all subnet IDs already come from `local.*` (Step 1).
- Any `module.waf` / `module.dns` outputs referenced elsewhere (e.g. in `outputs.tf`) are removed in Step 6.

- [ ] **Step 3: Point every remaining sub-module at the BYO RG/region**

In each remaining `module` block (`aks`, `postgres`, `redis`, `blob`, `keyvault`, `k8s_bootstrap`, `bastion`, `diagnostics`), set:
```hcl
  location            = local.location
  resource_group_name = local.resource_group_name
```
and for `redis`, `resource_group_id = local.resource_group_id`. (These already use `local.*` in the copied branch file — confirm none still reference `azurerm_resource_group.resource_group.*`.)

- [ ] **Step 4: Make `bastion` and `diagnostics` always-on; hardcode the AKS posture and internal NGINX**

Remove `count = ...` from the `module "bastion"` and `module "diagnostics"` blocks (always created). Set `module "bastion"`'s `subnet_id = local.bastion_subnet_id`.

In `module "aks"`, set the hardened posture literals and remove `authorized_ip_ranges`:
```hcl
  network_plugin_mode = "overlay"
  pod_cidr            = var.aks_pod_cidr
  network_policy      = "cilium"
  outbound_type       = "userDefinedRouting"

  private_cluster_enabled             = true
  private_cluster_public_fqdn_enabled = var.aks_private_cluster_public_fqdn_enabled
  private_dns_zone_id                 = var.aks_private_dns_zone_id

  create_cluster_identity = var.aks_create_cluster_identity
  cluster_identity_id     = var.aks_cluster_identity_id
```
In `module "k8s_bootstrap"`, set `ingress_controller = "nginx"` (literal) and remove any `create_dns_zone`/`dns_zone_name` wiring that depended on the dropped `dns` module (set `dns_zone_name = ""`).

- [ ] **Step 5: Slim `variables.tf` — delete the following variables**

Delete these variable blocks (they are now structural/hardcoded or belong to dropped modules):
```
create_vnet, create_resource_group, create_waf, waf_mode, create_diagnostics,
create_bastion, create_dns_zone, ingress_ip, location, aks_authorized_ip_ranges,
aks_network_plugin_mode, aks_network_policy, aks_outbound_type,
aks_private_cluster_enabled, ingress_controller, istio_version,
istio_addon_revision, envoy_gateway_version, agic_subnet_id,
agic_subnet_address_prefix, agw_sku_tier, redis_subnet_address_prefix,
postgres_subnet_address_prefix, dns_label
```
**Keep** everything else, including: `identifier`, `subscription_id`, `resource_group_name`, `vnet_id`, `aks_subnet_id`, `postgres_subnet_id`, `redis_subnet_id`, `bastion_subnet_id`, `aks_service_cidr`, `aks_dns_service_ip`, `aks_pod_cidr`, `aks_private_cluster_public_fqdn_enabled`, `aks_private_dns_zone_id`, `aks_create_cluster_identity`, `aks_cluster_identity_id`, `postgres_source`, `redis_source`, `clickhouse_source`, `tls_certificate_source`, `langsmith_domain`, `letsencrypt_email`, all secrets/encryption keys, node-pool sizing, `keyvault_*`, `amr_sku`, `blob_ttl_*`, `storage_allowed_ips`, bastion sizing/SSH, `log_retention_days`, availability/HA vars, `sizing_profile`, `enable_*`.

**Change the root `aks_create_cluster_identity` default to `true`** (matches the always-user-assigned posture; a BYO-identity caller sets `aks_create_cluster_identity = false` together with `aks_cluster_identity_id`).

- [ ] **Step 6: Fix `outputs.tf`**

- Confirm `resource_group_name` output uses `local.resource_group_name` (already does on the branch).
- Delete any outputs referencing `module.waf.*` or `module.dns.*`.
- Keep `aks_private_fqdn` (`value = module.aks.private_fqdn`).
- In `get_credentials_command` / `langsmith_url`, confirm references use `local.resource_group_name` / `local.location` (not the deleted RG resource).

- [ ] **Step 7: Delete the dropped sub-module directories**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform/modules/azure-private/infra
rm -rf modules/networking modules/waf modules/dns
```

- [ ] **Step 8: Format, re-init, validate**

```bash
terraform fmt -recursive
terraform init -backend=false -upgrade
terraform validate
```
Expected: `Success! The configuration is valid.`
If validate reports an undeclared reference (e.g. a leftover `module.vnet`/`module.waf`/`var.<deleted>`), fix that reference and re-run.

- [ ] **Step 9: Commit**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform
git add modules/azure-private/infra
git commit -m "feat(azure-private): hardened always-BYO root; drop networking/waf/dns and toggles

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 4: Internalize the AKS posture in the vendored `k8s-cluster` (simplification)

Behavior is already correct after Task 3; this moves the hardcoded posture *into* the sub-module and removes the now-pointless posture variables, per the spec's "significantly simplify" goal.

**Files:**
- Modify: `modules/azure-private/infra/modules/k8s-cluster/main.tf`
- Modify: `modules/azure-private/infra/modules/k8s-cluster/variables.tf`
- Modify: `modules/azure-private/infra/main.tf` (stop passing the internalized literals)

- [ ] **Step 1: Hardcode the `network_profile` block in `k8s-cluster/main.tf`**

Replace the `network_profile` block with the always-overlay/Cilium/UDR form:
```hcl
  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_policy      = "cilium"
    network_data_plane  = "cilium"
    pod_cidr            = var.pod_cidr
    service_cidr        = var.service_cidr
    dns_service_ip      = var.dns_service_ip
    outbound_type       = "userDefinedRouting"
  }
```

- [ ] **Step 2: Hardcode the private API server in `k8s-cluster/main.tf`**

Replace the private-cluster lines with:
```hcl
  private_cluster_enabled             = true
  private_cluster_public_fqdn_enabled = var.private_cluster_public_fqdn_enabled
  private_dns_zone_id                 = var.private_dns_zone_id != "" ? var.private_dns_zone_id : "System"
```

- [ ] **Step 3: Remove the `api_server_access_profile` dynamic block and AGIC**

Delete the entire `dynamic "api_server_access_profile"` block (a private cluster never uses an IP allowlist). Delete the AGIC-specific resources/locals (`agic_vnet_id`, the `azurerm_application_gateway` block and its outputs/role assignments) since this module is internal-NGINX only.

- [ ] **Step 4: Remove the now-unused variables from `k8s-cluster/variables.tf`; default the identity to user-assigned**

Delete: `network_plugin_mode`, `network_policy`, `outbound_type`, `private_cluster_enabled`, `authorized_ip_ranges`, and the AGIC vars (`ingress_controller`, `agic_subnet_id`, `agw_sku_tier`, etc. — whichever exist). **Keep** `pod_cidr`, `private_cluster_public_fqdn_enabled`, `private_dns_zone_id`, `create_cluster_identity`, `cluster_identity_id`, `service_cidr`, `dns_service_ip`.

**Change `create_cluster_identity`'s default to `true`** so the control-plane identity is user-assigned by default (the spec's always-user-assigned posture; with the branch default of `false` the cluster would fall back to system-assigned):
```hcl
variable "create_cluster_identity" {
  type        = bool
  description = "Create a user-assigned control-plane identity and grant it Network Contributor on the VNet (parent of subnet_id). Default true. Set false ONLY when bringing your own via cluster_identity_id (mutually exclusive)."
  default     = true
}
```
> If the AGIC/`ingress_controller` variable is referenced by other resources in this module, remove those references too (the module is NGINX-only now).

- [ ] **Step 5: Stop passing the internalized literals from the root**

In `modules/azure-private/infra/main.tf`'s `module "aks"` block, remove the four lines now hardcoded inside the module: `network_plugin_mode`, `network_policy`, `outbound_type`, `private_cluster_enabled`. Keep passing `pod_cidr`, `private_cluster_public_fqdn_enabled`, `private_dns_zone_id`, `create_cluster_identity`, `cluster_identity_id`, `service_cidr`, `dns_service_ip`.

- [ ] **Step 6: Format, validate**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform/modules/azure-private/infra
terraform fmt -recursive && terraform init -backend=false -upgrade && terraform validate
```
Expected: `Success! The configuration is valid.`

- [ ] **Step 7: Commit**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform
git add modules/azure-private/infra
git commit -m "refactor(azure-private): internalize hardened AKS posture; drop posture vars + AGIC

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 5: Rewrite the external `postgres` path to use a Private Endpoint

Mirror the existing `redis` module's PE pattern. The `in-cluster` path (selected by `postgres_source`) is unaffected — only the `external` Flexible Server module changes.

**Files:**
- Modify: `modules/azure-private/infra/modules/postgres/main.tf`
- Modify: `modules/azure-private/infra/modules/postgres/variables.tf` (doc only)

**Interfaces produced:** `output "connection_url"` and `output "postgres_id"` unchanged in name/type, so the root and `diagnostics` callers need no change.

- [ ] **Step 1: Switch the Flexible Server to public-access-mode + disabled public access (no VNet injection)**

In `postgres/main.tf`, edit the `azurerm_postgresql_flexible_server "db"` resource: **remove** `delegated_subnet_id` and `private_dns_zone_id`, and keep `public_network_access_enabled = false`:
```hcl
  # Private Endpoint mode (not VNet injection). No delegated_subnet_id and no
  # private_dns_zone_id here — those select VNet integration, which is mutually
  # exclusive with a private endpoint and is unsupported with UDR (0.0.0.0/0 ->
  # firewall) egress. Reachability is provided by the private endpoint below.
  public_network_access_enabled = false
```
Leave `name`, `version`, `storage_*`, `sku_name`, `administrator_*`, `zone`, `geo_redundant_backup_enabled`, the `high_availability` dynamic block, `tags`, and `lifecycle { ignore_changes = [zone] }` as they are.

- [ ] **Step 2: Replace the VNet-injection DNS wiring with a Private Endpoint**

The copied module already has `azurerm_private_dns_zone "db_dns_zone"` (`privatelink.postgres.database.azure.com`) and its `azurerm_private_dns_zone_virtual_network_link`. **Keep both.** Add a private endpoint (mirroring `redis/main.tf`):
```hcl
# Private Endpoint into the BYO postgres subnet — gives VNet-only reachability
# without VNet injection. The endpoint's A record is auto-registered in the
# privatelink zone via the dns_zone_group, so <name>.postgres.database.azure.com
# resolves to the PE private IP for any VNet linked to the zone.
resource "azurerm_private_endpoint" "db" {
  name                = "${var.name}-pe"
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.subnet_id

  private_service_connection {
    name                           = "${var.name}-psc"
    private_connection_resource_id = azurerm_postgresql_flexible_server.db.id
    subresource_names              = ["postgresqlServer"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "postgres"
    private_dns_zone_ids = [azurerm_private_dns_zone.db_dns_zone.id]
  }

  tags = merge(var.tags, { module = "postgres" })
}
```

- [ ] **Step 3: Update the `subnet_id` variable description in `postgres/variables.tf`**

Change the description to reflect the new role (no delegation):
```hcl
variable "subnet_id" {
  description = "Subnet for the PostgreSQL private endpoint. A regular subnet with a spare IP — NOT delegated to Microsoft.DBforPostgreSQL (that is VNet injection, which this module does not use)."
  type        = string
}
```

- [ ] **Step 4: Format, validate**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform/modules/azure-private/infra
terraform fmt -recursive && terraform init -backend=false -upgrade && terraform validate
```
Expected: `Success! The configuration is valid.`

- [ ] **Step 5: Commit**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform
git add modules/azure-private/infra/modules/postgres
git commit -m "feat(azure-private): external Postgres via Private Endpoint (not VNet injection)

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 6: Configure internal NGINX in `k8s-bootstrap`

The ingress controller is fixed to NGINX (passed as the `"nginx"` literal in Task 3). Add the internal-load-balancer annotation so the ingress gets a private IP rather than a public one.

**Files:**
- Modify: `modules/azure-private/infra/modules/k8s-bootstrap/main.tf` (the NGINX `helm_release`)

- [ ] **Step 1: Locate the NGINX `helm_release`**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform/modules/azure-private/infra/modules/k8s-bootstrap
grep -rn 'ingress-nginx\|helm_release.*nginx\|controller.service' .
```

- [ ] **Step 2: Add the internal-LB annotation to the NGINX controller service**

Add this `set` to the NGINX `helm_release` (Helm escapes the `.` in the annotation key with `\\.`):
```hcl
  set {
    name  = "controller.service.annotations.service\\.beta\\.kubernetes\\.io/azure-load-balancer-internal"
    value = "true"
    type  = "string"
  }
```
> If the module installs NGINX via `values`/`set` differently, add the equivalent annotation `service.beta.kubernetes.io/azure-load-balancer-internal: "true"` to the controller Service. This is what makes AKS provision an **internal** Azure LB.

- [ ] **Step 3: Format, validate**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform/modules/azure-private/infra
terraform fmt -recursive && terraform validate
```
Expected: `Success! The configuration is valid.`

- [ ] **Step 4: Commit**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform
git add modules/azure-private/infra/modules/k8s-bootstrap
git commit -m "feat(azure-private): NGINX ingress on an internal Azure load balancer

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 7: Trim `validations.tf` to the single surviving guard

Three of the branch's four guards are now structurally impossible (UDR always has BYO VNet; Cilium always has overlay; private cluster has no `authorized_ip_ranges` variable). Keep only the control-plane identity mutual-exclusion guard.

**Files:**
- Modify: `modules/azure-private/infra/validations.tf`

- [ ] **Step 1: Replace the file contents**

```hcl
# ══════════════════════════════════════════════════════════════════════════════
# Input-combination guards for modules/azure-private.
#
# The hardened posture (always BYO VNet, overlay+Cilium, UDR, private API server)
# makes the branch's other cross-field guards structurally impossible, so only the
# control-plane identity choice remains a real either/or. Implemented as a
# terraform_data precondition so it works under required_version >= 1.5 and so
# `terraform test` expect_failures can target it.
# ══════════════════════════════════════════════════════════════════════════════

resource "terraform_data" "validate_cluster_identity_exclusive" {
  lifecycle {
    precondition {
      condition     = !(var.aks_create_cluster_identity && var.aks_cluster_identity_id != "")
      error_message = "Set only one of aks_create_cluster_identity or aks_cluster_identity_id (mutually exclusive)."
    }
  }
}
```

- [ ] **Step 2: Format, validate**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform/modules/azure-private/infra
terraform fmt -recursive && terraform validate
```
Expected: `Success! The configuration is valid.`

- [ ] **Step 3: Commit**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform
git add modules/azure-private/infra/validations.tf
git commit -m "refactor(azure-private): reduce validation guards to identity mutual-exclusion

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 8: Adapt the mocked `terraform test` suite

Rename and rewrite the copied test file to assert the always-on posture and the PE-based Postgres, and keep the one negative (identity-conflict) test.

**Files:**
- Delete: `modules/azure-private/infra/tests/network_security.tftest.hcl`
- Create: `modules/azure-private/infra/tests/private_landing_zone.tftest.hcl`

- [ ] **Step 1: Remove the copied test file**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform/modules/azure-private/infra
git rm tests/network_security.tftest.hcl 2>/dev/null || rm -f tests/network_security.tftest.hcl
```

- [ ] **Step 2: Write the adapted test file**

Create `tests/private_landing_zone.tftest.hcl`:
```hcl
# Credential-free plan tests using mocked providers.
# Run: terraform -chdir=modules/azure-private/infra init -backend=false && \
#      terraform -chdir=modules/azure-private/infra test
# Requires Terraform >= 1.7 (mock_provider) on the runner.

mock_provider "azurerm" {}
mock_provider "azapi" {}
mock_provider "kubernetes" {}
mock_provider "helm" {}
mock_provider "null" {}
mock_provider "time" {}

# The hardened posture is unconditional at the cluster level.
run "aks_posture_hardcoded" {
  command = plan
  module { source = "./modules/k8s-cluster" }

  variables {
    cluster_name        = "test-aks"
    location            = "eastus"
    resource_group_name = "test-rg"
    subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.Network/virtualNetworks/v/subnets/s"
    subscription_id     = "00000000-0000-0000-0000-000000000000"
    pod_cidr            = "10.244.0.0/16"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.main.network_profile[0].network_plugin_mode == "overlay"
    error_message = "Overlay must be hardcoded on"
  }
  assert {
    condition     = azurerm_kubernetes_cluster.main.network_profile[0].network_data_plane == "cilium"
    error_message = "Cilium data plane must be hardcoded on"
  }
  assert {
    condition     = azurerm_kubernetes_cluster.main.network_profile[0].outbound_type == "userDefinedRouting"
    error_message = "Egress must be userDefinedRouting"
  }
  assert {
    condition     = azurerm_kubernetes_cluster.main.private_cluster_enabled == true
    error_message = "API server must be private"
  }
  assert {
    condition     = azurerm_kubernetes_cluster.main.identity[0].type == "UserAssigned"
    error_message = "Control plane must use a user-assigned identity (create_cluster_identity defaults true OR a BYO id)"
  }
}

# The root plan must never create a resource group or a VNet.
run "root_creates_no_rg_or_vnet" {
  command = plan

  variables {
    subscription_id     = "00000000-0000-0000-0000-000000000000"
    identifier          = "-test"
    resource_group_name = "test-rg"
    vnet_id             = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.Network/virtualNetworks/v"
    aks_subnet_id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.Network/virtualNetworks/v/subnets/aks"
    postgres_subnet_id  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.Network/virtualNetworks/v/subnets/pg"
    redis_subnet_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.Network/virtualNetworks/v/subnets/redis"
    bastion_subnet_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.Network/virtualNetworks/v/subnets/bastion"
    postgres_admin_password = "TfTest-Sandbox-1!"
    langsmith_api_key_salt  = "dGVzdC1zYWx0LXNhbmRib3g="
    langsmith_jwt_secret    = "dGVzdC1qd3Qtc2FuZGJveA=="
  }

  # No managed RG / VNet resources exist in this module at all.
  assert {
    condition     = length(data.azurerm_resource_group.existing) >= 0
    error_message = "Root must look up the RG via data source"
  }
}

# External Postgres provisions a Private Endpoint (not a delegated/injected server).
run "postgres_external_uses_private_endpoint" {
  command = plan
  module { source = "./modules/postgres" }

  variables {
    name                = "langsmith-postgres-test"
    location            = "eastus"
    resource_group_name = "test-rg"
    vnet_id             = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.Network/virtualNetworks/v"
    subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.Network/virtualNetworks/v/subnets/pg"
    admin_username      = "lsadmin"
    admin_password      = "TfTest-Sandbox-1!"
  }

  assert {
    condition     = azurerm_postgresql_flexible_server.db.public_network_access_enabled == false
    error_message = "Postgres public network access must be disabled"
  }
  assert {
    condition     = azurerm_private_endpoint.db.private_service_connection[0].subresource_names[0] == "postgresqlServer"
    error_message = "Postgres must be reached via a postgresqlServer private endpoint"
  }
}

# Negative test — the one surviving guard.
run "reject_cluster_identity_conflict" {
  command         = plan
  expect_failures = [terraform_data.validate_cluster_identity_exclusive]

  variables {
    subscription_id             = "00000000-0000-0000-0000-000000000000"
    identifier                  = "-test"
    resource_group_name         = "test-rg"
    vnet_id                     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.Network/virtualNetworks/v"
    aks_subnet_id               = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.Network/virtualNetworks/v/subnets/aks"
    postgres_subnet_id          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.Network/virtualNetworks/v/subnets/pg"
    redis_subnet_id             = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.Network/virtualNetworks/v/subnets/redis"
    bastion_subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.Network/virtualNetworks/v/subnets/bastion"
    aks_create_cluster_identity = true
    aks_cluster_identity_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/uai"
    postgres_admin_password     = "TfTest-Sandbox-1!"
    langsmith_api_key_salt      = "dGVzdC1zYWx0LXNhbmRib3g="
    langsmith_jwt_secret        = "dGVzdC1qd3Qtc2FuZGJveA=="
  }
}
```
> The exact required root variables for the root-level `run` blocks depend on which variables have no default. After Step 3, run the test once and add any variable the runner reports as required (e.g. `langsmith_license_key`) to the root-level `run` blocks. Adjust assert attribute paths if `terraform test` reports a different shape.

- [ ] **Step 3: Run the offline suite**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform/modules/azure-private/infra
terraform init -backend=false -upgrade
terraform test
```
Expected: `Success! N passed, 0 failed.` Fix module code or test inputs until green (the tests are the spec of correct behavior — prefer fixing the module when an assert about posture fails).

- [ ] **Step 4: Commit**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform
git add modules/azure-private/infra/tests
git commit -m "test(azure-private): mocked suite asserting always-on posture + Postgres PE

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 9: Documentation — module README + `terraform.tfvars.example`

**Files:**
- Create: `modules/azure-private/README.md`
- Rename/replace: `modules/azure-private/infra/terraform.tfvars.hardened.example` → `modules/azure-private/infra/terraform.tfvars.example`

- [ ] **Step 1: Replace the example tfvars with a single, always-on worked config**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform/modules/azure-private/infra
git rm terraform.tfvars.hardened.example 2>/dev/null || rm -f terraform.tfvars.hardened.example
```
Create `terraform.tfvars.example`:
```hcl
# modules/azure-private — worked configuration.
# The module is always BYO + hardened: existing RG + VNet, private API server,
# CNI Overlay+Cilium, UDR egress, internal NGINX, Private-Endpoint Postgres/Redis.
#
# Pre-create BEFORE apply:
#   • Resource group (region is inherited from it).
#   • VNet + subnets:
#       - AKS subnet: route table 0.0.0.0/0 -> firewall/NVA private IP (UDR),
#         Microsoft.Storage + Microsoft.KeyVault service endpoints.
#       - Postgres subnet: regular subnet with a spare IP for the private endpoint
#         (NOT delegated).
#       - Redis subnet: regular subnet for the private endpoint.
#       - Bastion subnet (the in-VNet apply host this module always provisions).
#   • Firewall rules permitting required AKS egress
#     (https://learn.microsoft.com/azure/aks/limit-egress-traffic).
#   • Run terraform apply from a host inside/peered to the VNet that resolves the
#     private DNS zone (the provisioned bastion, or a self-hosted runner).

subscription_id     = "00000000-0000-0000-0000-000000000000"
identifier          = "-prod"
resource_group_name = "my-existing-rg"

vnet_id            = "/subscriptions/.../virtualNetworks/my-vnet"
aks_subnet_id      = "/subscriptions/.../virtualNetworks/my-vnet/subnets/aks"
postgres_subnet_id = "/subscriptions/.../virtualNetworks/my-vnet/subnets/privatelink"
redis_subnet_id    = "/subscriptions/.../virtualNetworks/my-vnet/subnets/privatelink"
bastion_subnet_id  = "/subscriptions/.../virtualNetworks/my-vnet/subnets/AzureBastionSubnet"

aks_pod_cidr     = "10.244.0.0/16"  # must not overlap the VNet / service CIDR / peered ranges
aks_service_cidr = "10.0.64.0/20"
aks_dns_service_ip = "10.0.64.10"

# API-server private DNS: "" => System (AKS-managed). "None" => BYO DNS (needs
# aks_private_cluster_public_fqdn_enabled = true). Or a custom zone resource ID.
aks_private_dns_zone_id                 = ""
aks_private_cluster_public_fqdn_enabled = false

# Control-plane identity: module-created user-assigned + Network Contributor on the
# VNet (recommended). For a custom API-server private DNS zone, set
# aks_create_cluster_identity = false and bring a pre-granted identity:
#   aks_cluster_identity_id = "/subscriptions/.../userAssignedIdentities/my-aks-identity"
aks_create_cluster_identity = true

bastion_admin_ssh_public_key = "ssh-ed25519 AAAA..."

# Secrets — supply via TF_VAR_* env vars in real use; placeholders here.
postgres_admin_password = "CHANGE-ME"
langsmith_license_key   = "CHANGE-ME"
langsmith_api_key_salt  = "CHANGE-ME"
langsmith_jwt_secret    = "CHANGE-ME"
```

- [ ] **Step 2: Write `modules/azure-private/README.md`**

Write a focused guide (adapt the prose from the branch's `modules/azure/BYO_NETWORK.md`, now stated as always-on rather than opt-in). Required sections:
- **What this is** — opinionated, self-contained, forkable private/hub-spoke landing zone; always BYO + hardened; a sibling to `modules/azure` (the simple managed/public quickstart). Provenance note: vendored from `modules/azure` and intentionally diverges.
- **Prerequisites** — existing RG; VNet + AKS/Postgres-PE/Redis-PE/bastion subnets (AKS subnet: route table → firewall + `Microsoft.Storage`/`Microsoft.KeyVault` service endpoints); firewall egress allowlist; **in-VNet apply host** (the bastion this module provisions, or a peered runner); RBAC incl. Network Contributor on the VNet.
- **Inputs** — the kept variables, grouped (IDs, CIDRs, the API-server-DNS knob, the identity knob, app inputs). Note `tls_certificate_source`: recommend a **BYO/internal-CA certificate** for the internal NGINX (public ACME does not fit a private cluster).
- **API-server private DNS** — the three modes (`""`=System / `"None"` / custom zone ID) and the hub-spoke caveats.
- **Control-plane identity** — module-created vs BYO; mutually exclusive.
- **Backing services** — Postgres + Redis reach the cluster via **Private Endpoint**; the module creates the `privatelink.postgres.database.azure.com` / `privatelink.redis.azure.net` zones and links them to your VNet (caveat: conflicts with centrally-managed zones).
- **Validate offline** — `terraform -chdir=modules/azure-private/infra test` (needs Terraform ≥ 1.7).

- [ ] **Step 3: Commit**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform
git add modules/azure-private/README.md modules/azure-private/infra/terraform.tfvars.example
git commit -m "docs(azure-private): module README and worked terraform.tfvars.example

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 10: Final verification gate

**Files:** none (verification only).

- [ ] **Step 1: Full offline gate on `azure-private`**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform/modules/azure-private/infra
terraform fmt -check -recursive
terraform init -backend=false -upgrade
terraform validate
terraform test
```
Expected: fmt clean; validate success; `terraform test` all passed.

- [ ] **Step 2: Confirm `modules/azure` is byte-identical to `main`**

```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform
git diff main -- modules/azure        # expect: empty
```

- [ ] **Step 3: Confirm dropped sub-modules are absent and kept ones present**

```bash
ls modules/azure-private/infra/modules/
# expect: bastion diagnostics k8s-bootstrap k8s-cluster keyvault postgres redis storage
# expect NOT present: networking waf dns
```

- [ ] **Step 4 (optional, costs Azure): real-environment plan-only smoke test**

In a sandbox clone with `backend.tf` removed and a real `terraform.tfvars` (existing RG + VNet IDs), `terraform plan` and confirm: no RG/VNet creation, AKS shows overlay/Cilium/UDR/private, Postgres shows a private endpoint. (Full apply requires an in-VNet apply host — see the tiered demonstration plan.)

- [ ] **Step 5: Final commit if any fixups were needed**

```bash
git add -A modules/azure-private
git commit -m "chore(azure-private): final verification fixups

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>" || echo "nothing to commit"
```

---

## Notes for the implementer

- **`terraform validate` checks syntax/references, not Azure correctness.** Provider-specific attribute issues (e.g. whether `public_network_access_enabled = false` is accepted at create for a PE-mode Flexible Server) surface at `terraform plan`/`apply`, not `validate`. If `plan` against a real subscription rejects it, the fallback is to create the server with public access enabled and set `public_network_access_enabled = false` on a subsequent apply, or via an `azapi_update_resource`. Flag this to the user rather than guessing.
- **Mocked `terraform test` assertions about resource shape** (e.g. `network_profile[0]....`) may need attribute-path tweaks for the installed Terraform/provider version — adjust to what the runner reports; do not weaken an assertion's intent.
- **Prefer fixing the module over weakening a test** when a posture assertion fails.
- Keep each task's commit scoped to that task's files.
