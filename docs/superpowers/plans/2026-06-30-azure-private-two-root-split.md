# azure-private — Two-Root Split (infra / bootstrap) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:subagent-driven-development. Steps use `- [ ]`.

**Goal:** Split `modules/azure-private` so the Azure infra layer (`infra/`) has **no Kubernetes/Helm provider** and can be applied from anywhere, and the in-cluster layer (`bootstrap/`) is a separate root run from the in-VNet jumpbox. The two layers are bridged by **Key Vault** (infra writes the Postgres/Redis connection URLs to KV; bootstrap reads them) — no shared Terraform state.

**Architecture:**
- `infra/` — azurerm only. Cluster, Postgres (PE), Redis (PE), Blob, Key Vault, identities, bastion, diagnostics. Writes Postgres + Redis connection URLs to Key Vault. Exposes outputs (cluster name, RG, namespace, identity client IDs).
- `bootstrap/` — kubernetes/helm only, run from the jumpbox. Discovers the cluster via `data.azurerm_kubernetes_cluster`, secrets/URLs via `data.azurerm_key_vault_secret`, identity client IDs via `data.azurerm_user_assigned_identity`. Contains the `k8s_bootstrap` module (namespace, K8s secrets, network policies, cert-manager, KEDA, **NGINX**).

**Tech stack:** Terraform, azurerm ~>4.0, azapi, kubernetes, helm. Mocked `terraform test`.

## Global Constraints
- `azure-private` has **never been applied** → no state migration concerns; restructure freely.
- Keep credential-bearing values (Postgres URL w/ password, Redis URL w/ AMR key, kube_config, KV secrets) **sensitive**: mark sensitive outputs, never log, propagate sensitivity into `kubernetes_secret_v1`/provider config (Corridor guardrail).
- `infra/` MUST end with **zero** `provider "kubernetes"`/`provider "helm"` and zero `kubernetes_*`/`helm_release`/`kubernetes_manifest` resources.
- Hardened posture is unchanged (overlay/Cilium/UDR/private/user-assigned identity/internal NGINX).
- Verify per task from the relevant root dir: `terraform fmt -check -recursive`, `terraform init -backend=false`, `terraform validate`, `terraform test`.
- Local commits only (origin is a fork; do not push). No "Generated with" badge; end messages with the `Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>` trailer.
- Branch `feat/aks-network-security-byo`.

---

### Task 1: `infra/` becomes azurerm-only + writes connection URLs to Key Vault + bootstrap outputs

**Files:** `infra/main.tf`, `infra/outputs.tf`, `infra/modules/keyvault/{main,variables}.tf`, `infra/modules/k8s-cluster/{main,variables,outputs}.tf`, `infra/tests/private_landing_zone.tftest.hcl`.

- [ ] **Step 1: Add connection-URL secrets to the keyvault module.** Add two variables to `modules/keyvault/variables.tf` (`postgres_connection_url`, `redis_connection_url`, both `type=string`, `default=""`, `sensitive=true`) and two conditional secrets in `modules/keyvault/main.tf` (only when the value is non-empty):
```hcl
resource "azurerm_key_vault_secret" "postgres_connection_url" {
  count        = var.postgres_connection_url != "" ? 1 : 0
  name         = "postgres-connection-url"
  value        = var.postgres_connection_url
  key_vault_id = azurerm_key_vault.kv.id   # match the existing secrets' key_vault_id reference
}
resource "azurerm_key_vault_secret" "redis_connection_url" {
  count        = var.redis_connection_url != "" ? 1 : 0
  name         = "redis-connection-url"
  value        = var.redis_connection_url
  key_vault_id = azurerm_key_vault.kv.id
}
```
(Use the same `key_vault_id`/`depends_on` pattern the existing `azurerm_key_vault_secret` resources in that module use.)

- [ ] **Step 2: Pass the URLs from the root into the keyvault module.** In `infra/main.tf`'s `module "keyvault"` block add:
```hcl
  postgres_connection_url = var.postgres_source == "external" ? module.postgres[0].connection_url : ""
  redis_connection_url    = var.redis_source == "external" ? module.redis[0].connection_url : ""
```

- [ ] **Step 3: Remove the in-cluster layer from `infra/`.** Delete the entire `module "k8s_bootstrap"` block from `infra/main.tf`. In `infra/modules/k8s-cluster/main.tf` delete: the `provider "helm"` block, the `helm_release` resources (`nginx_ingress`, `istio_base`, `istiod`, `istio_gateway`, `envoy_gateway`), and the istio-addon `service_mesh_profile` dynamic block (if present). In `k8s-cluster/variables.tf` delete the now-unused vars (`ingress_controller`, `istio_version`, `istio_addon_revision`, `envoy_gateway_version`, `istio_external_gateway_enabled`, and any agic remnants). In `k8s-cluster/outputs.tf` delete cred outputs only the old bootstrap used (`host`, `client_certificate`, `client_key`, `cluster_ca_certificate`) — **keep** `cluster_name`, `oidc_issuer_url`, `cluster_id`, `workload_identity_client_id`, `cert_manager_identity_client_id`, `private_fqdn`.

- [ ] **Step 4: Confirm no kubernetes/helm providers remain in `infra/`.**
```bash
cd modules/azure-private/infra
grep -rnE 'provider "(kubernetes|helm)"|resource "(kubernetes_|helm_release)' . && echo "STILL PRESENT — remove" || echo "clean"
```
Expected: clean. (The `module "k8s_bootstrap"` dir still physically exists under `infra/modules/` but is no longer referenced — Task 2 moves it. Unreferenced module dirs don't load.)

- [ ] **Step 5: Add bootstrap-facing outputs to `infra/outputs.tf`.** Ensure these exist (add if missing): `aks_cluster_name`, `resource_group_name`, `langsmith_namespace` (= `var.langsmith_namespace`), `key_vault_name`, `workload_identity_client_id` (= `module.aks.workload_identity_client_id`), `cert_manager_identity_client_id` (= `module.aks.cert_manager_identity_client_id`). Mark none of these sensitive (they're names/client-ids).

- [ ] **Step 6: Update `infra/tests/private_landing_zone.tftest.hcl`.** Remove `mock_provider "kubernetes"`/`"helm"` (no longer used by infra) and any assertion that referenced the removed `module.k8s_bootstrap` or the nginx release. Keep: `aks_posture_hardcoded` (module-level k8s-cluster posture), `postgres_external_uses_private_endpoint`, `root_creates_no_rg_or_vnet`, `reject_cluster_identity_conflict`. The `aks_posture_hardcoded` run no longer needs an `ingress_controller` variable (removed).

- [ ] **Step 7: Verify + commit.**
```bash
cd modules/azure-private/infra
terraform fmt -recursive && terraform init -backend=false -upgrade && terraform validate && terraform test
```
Expected: validate Success; test all pass; Step 4 grep clean.
```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform
git add modules/azure-private/infra/main.tf modules/azure-private/infra/outputs.tf \
        modules/azure-private/infra/modules/keyvault modules/azure-private/infra/modules/k8s-cluster \
        modules/azure-private/infra/tests
git commit -m "refactor(azure-private): infra is azurerm-only; write Postgres/Redis URLs to Key Vault

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 2: Create the `bootstrap/` root (Kubernetes/Helm layer)

**Files:** move `infra/modules/k8s-bootstrap` → `bootstrap/modules/k8s-bootstrap`; create `bootstrap/{versions,variables,main,outputs}.tf`, `bootstrap/tests/bootstrap.tftest.hcl`, `bootstrap/terraform.tfvars.example`.

**Interfaces consumed (from Azure, via data sources — no infra state):** cluster `kube_config` via `data.azurerm_kubernetes_cluster`; `postgres-connection-url`/`redis-connection-url`/`postgres-admin-password`/`langsmith-license-key` via `data.azurerm_key_vault_secret`; blob + cert-manager client IDs via `data.azurerm_user_assigned_identity`.

- [ ] **Step 1: Move the module.** `git mv modules/azure-private/infra/modules/k8s-bootstrap modules/azure-private/bootstrap/modules/k8s-bootstrap`.

- [ ] **Step 2: Move NGINX into the k8s-bootstrap module.** Add the internal-NGINX `helm_release` (the one removed from k8s-cluster in Task 1, with `controller.service.annotations."service.beta.kubernetes.io/azure-load-balancer-internal" = "true"`) to `bootstrap/modules/k8s-bootstrap/main.tf`, gated `count = var.ingress_controller == "nginx" ? 1 : 0`. It uses the module's existing `helm` provider. Keep the module's existing `provider "kubernetes"`/`"helm"` blocks (configured from the `host`/`client_certificate`/`client_key`/`cluster_ca_certificate` variables) — the bootstrap root feeds those from the data source.

- [ ] **Step 3: `bootstrap/versions.tf`** — `required_version >= 1.5`; `required_providers` azurerm `~>4.0` + azapi + kubernetes + helm; `provider "azurerm" { features {} subscription_id = var.subscription_id }`. (Kubernetes/Helm providers are configured inside the k8s-bootstrap module, fed by the root — do not also declare them at root unless the module is changed to inherit.)

- [ ] **Step 4: `bootstrap/variables.tf`** — `subscription_id` (required), `resource_group_name` (required), `identifier` (default ""), `langsmith_namespace` (default "langsmith"), `key_vault_name` (default "", else derive `langsmith-kv${identifier}`), `use_external_postgres`/`use_external_redis` (bool, default true), `tls_certificate_source` (default "none"), `letsencrypt_email` (default ""), `cert_manager_version`/`keda_version` (carry the module defaults).

- [ ] **Step 5: `bootstrap/main.tf`** — data sources + the module call:
```hcl
locals {
  cluster_name   = "langsmith-aks${var.identifier}"
  key_vault_name = var.key_vault_name != "" ? var.key_vault_name : "langsmith-kv${var.identifier}"
}

data "azurerm_kubernetes_cluster" "main" {
  name                = local.cluster_name
  resource_group_name = var.resource_group_name
}

data "azurerm_key_vault" "main" {
  name                = local.key_vault_name
  resource_group_name = var.resource_group_name
}

data "azurerm_key_vault_secret" "postgres_url" {
  count        = var.use_external_postgres ? 1 : 0
  name         = "postgres-connection-url"
  key_vault_id = data.azurerm_key_vault.main.id
}
data "azurerm_key_vault_secret" "redis_url" {
  count        = var.use_external_redis ? 1 : 0
  name         = "redis-connection-url"
  key_vault_id = data.azurerm_key_vault.main.id
}
data "azurerm_key_vault_secret" "postgres_admin_password" {
  count        = var.use_external_postgres ? 1 : 0
  name         = "postgres-admin-password"
  key_vault_id = data.azurerm_key_vault.main.id
}
data "azurerm_key_vault_secret" "license" {
  name         = "langsmith-license-key"
  key_vault_id = data.azurerm_key_vault.main.id
}

data "azurerm_user_assigned_identity" "blob" {
  name                = "${local.cluster_name}-app-identity"
  resource_group_name = var.resource_group_name
}
data "azurerm_user_assigned_identity" "cert_manager" {
  name                = "${local.cluster_name}-cert-manager-identity"
  resource_group_name = var.resource_group_name
}

module "k8s_bootstrap" {
  source = "./modules/k8s-bootstrap"

  host                   = data.azurerm_kubernetes_cluster.main.kube_config[0].host
  client_certificate     = base64decode(data.azurerm_kubernetes_cluster.main.kube_config[0].client_certificate)
  client_key             = base64decode(data.azurerm_kubernetes_cluster.main.kube_config[0].client_key)
  cluster_ca_certificate = base64decode(data.azurerm_kubernetes_cluster.main.kube_config[0].cluster_ca_certificate)

  langsmith_namespace = var.langsmith_namespace
  ingress_controller  = "nginx"

  use_external_postgres   = var.use_external_postgres
  postgres_connection_url = var.use_external_postgres ? data.azurerm_key_vault_secret.postgres_url[0].value : ""
  postgres_admin_password = var.use_external_postgres ? data.azurerm_key_vault_secret.postgres_admin_password[0].value : ""
  use_external_redis      = var.use_external_redis
  redis_connection_url    = var.use_external_redis ? data.azurerm_key_vault_secret.redis_url[0].value : ""

  blob_managed_identity_client_id = data.azurerm_user_assigned_identity.blob.client_id
  langsmith_license_key           = data.azurerm_key_vault_secret.license.value
  cert_manager_identity_client_id = data.azurerm_user_assigned_identity.cert_manager.client_id

  tls_certificate_source  = var.tls_certificate_source
  letsencrypt_email       = var.letsencrypt_email
  subscription_id         = var.subscription_id
  dns_zone_name           = ""
  dns_resource_group_name = var.resource_group_name
}
```
> Verify the exact `kube_config` attribute names and whether `client_certificate`/`client_key`/`cluster_ca_certificate` need `base64decode` against the azurerm docs while implementing — adjust to what the provider exposes. Confirm the k8s-bootstrap module variable names match (`host`, `client_certificate`, `client_key`, `cluster_ca_certificate`).

- [ ] **Step 6: `bootstrap/outputs.tf`** — `ingress_namespace`, and a `note` describing how to fetch the internal ingress IP. Nothing sensitive.

- [ ] **Step 7: `bootstrap/tests/bootstrap.tftest.hcl`** — mocked providers (`azurerm`, `azapi`, `kubernetes`, `helm`, `null`, `time`). One `plan` run with `subscription_id`/`resource_group_name`/`identifier` set; assert the nginx release carries the internal-LB annotation and that `kubernetes_namespace_v1.langsmith` is planned. Use `override_data` for the `data.azurerm_kubernetes_cluster`/`data.azurerm_key_vault_secret` reads if the mock's generated values break the plan (mirror the infra test's override pattern).

- [ ] **Step 8: `bootstrap/terraform.tfvars.example`** — `subscription_id`, `resource_group_name`, `identifier`, with a comment that it runs from the jumpbox after `infra` is applied.

- [ ] **Step 9: Verify + commit.**
```bash
cd modules/azure-private/bootstrap
terraform fmt -recursive && terraform init -backend=false -upgrade && terraform validate && terraform test
```
Expected: validate Success; test passes.
```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform
git add modules/azure-private/bootstrap
git commit -m "feat(azure-private): bootstrap root (k8s/helm layer) — KV/data-source discovery, runs from jumpbox

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 3: Docs + scaffold + final verification

**Files:** `modules/azure-private/DEPLOYMENT.md`, `README.md`, `test/hub-spoke/README.md` + its `outputs.tf` snippet.

- [ ] **Step 1: DEPLOYMENT.md** — rewrite Phase 1/3 to the two-root flow: **Phase 1** `terraform -chdir=infra apply` (runs from anywhere — infra has no cluster dependency); **Phase 2** access; **Phase 3** `terraform -chdir=bootstrap apply` **from the jumpbox** (cert-manager/KEDA/NGINX/secrets). Update the `make`-mapping + "what runs in the cluster" to point at `bootstrap/`.

- [ ] **Step 2: README.md** — update "What this is" to note the two roots (`infra/` azurerm-only, `bootstrap/` in-cluster), and that the in-cluster layer is a separate apply from the jumpbox.

- [ ] **Step 3: test/hub-spoke** — update the README run sequence: apply scaffold → apply `infra` (from here, using `azure_private_tfvars`) → SSH to jumpbox → apply `bootstrap`. The `azure_private_tfvars` output feeds `infra`; add a note that `bootstrap` only needs `subscription_id`/`resource_group_name`/`identifier`.

- [ ] **Step 4: Final verification.**
```bash
cd modules/azure-private/infra && terraform fmt -check -recursive && terraform init -backend=false -upgrade && terraform validate && terraform test
cd ../bootstrap && terraform fmt -check -recursive && terraform init -backend=false -upgrade && terraform validate && terraform test
cd ../infra && grep -rnE 'provider "(kubernetes|helm)"|resource "(kubernetes_|helm_release)' . || echo "infra clean of k8s/helm"
```
Expected: both roots green; infra clean of k8s/helm.

- [ ] **Step 5: Commit docs.**
```bash
cd /Users/haithamshahin/dev/infra/upstream-infra/terraform
git add modules/azure-private/DEPLOYMENT.md modules/azure-private/README.md modules/azure-private/test/hub-spoke
git commit -m "docs(azure-private): document the infra/bootstrap two-phase split

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

## Self-review checklist
- infra/: zero kubernetes/helm providers + resources; KV holds postgres+redis connection URLs; validate+test green.
- bootstrap/: discovers cluster+secrets+identities via data sources/KV; nginx internal annotation present; validate+test green.
- Sensitivity preserved on KV-secret reads + kube_config.
- Hardened posture unchanged in infra k8s-cluster.
