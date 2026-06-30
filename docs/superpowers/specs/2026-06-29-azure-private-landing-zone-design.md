# Design — `modules/azure-private`: a self-contained private/hub-spoke AKS landing zone

**Date:** 2026-06-29
**Status:** Approved; writing implementation plan
**Supersedes approach of:** branch `feat/aks-network-security-byo` (the in-place opt-in flags added to `modules/azure`)

---

## 1. Context

The `feat/aks-network-security-byo` branch added an "enterprise landing zone" capability set to the existing `modules/azure` module as **opt-in, default-off flags**: bring-your-own resource group & VNet, Azure CNI Overlay (Cilium), `userDefinedRouting` egress, a private API server, and a user-assigned control-plane identity. It is well-built and fully backward-compatible (`moved` blocks, no-op re-plan, 9/9 mocked tests).

The decision in this design is to **stop threading both the "simple managed" and "hardened enterprise" paths through one module** and instead **isolate the enterprise path into its own self-contained, forkable module**: `modules/azure-private`.

### Motivation (from the user)

- **Clean config for customers** — enterprise/private-VNet customers should get a minimal, opinionated, BYO-only configuration with no `create_*=false` flags to reason about.
- **Reduce complexity** — collapse the conditional logic and toggle matrix that accumulates when one module serves both audiences.
- **A clear path one could fork** — for teams running private VNets, hub-and-spoke, and private AKS. They fork-and-own; divergence is expected and acceptable.

---

## 2. Goals / Non-goals

### Goals
- A standalone `modules/azure-private/` that deploys LangSmith into an **existing** RG + VNet with a hardened posture **baked in as structural assumption** (no managed-vs-BYO toggles).
- **Self-contained**: it vendors its own copy of every sub-module it uses. A customer copies this one folder, fills in their IDs, and owns it. No `../azure/...` cross-references.
- **Significantly simpler Terraform** than the branch: most toggles removed, conditional logic collapsed, validation surface shrunk.
- **Best-practice backing-service networking**: external Postgres/Redis reach the cluster via **Private Endpoint / Private Link** (consistent with Blob/Key Vault), not VNet injection.
- Offline-green: `terraform fmt -check`, `validate`, and a mocked `terraform test` suite, mirroring today's quality bar.

### Non-goals
- No change to the behavior or surface of `modules/azure` other than **reverting it to its `main` state** (removing the branch's BYO additions).
- Not a shared-module refactor — we explicitly accept sub-module duplication/drift in exchange for forkability (the user chose "self-contained fork").
- No multi-cloud or non-Azure work.
- Not solving centralized/BYO private-DNS-zone ownership for Postgres/Redis beyond what the existing modules already do (documented caveat carries over).

---

## 3. Decision & rationale

**Chosen: Approach A — self-contained fork.** A new `modules/azure-private/` vendors its own sub-modules, hardcoded to the hardened posture, no flags. `modules/azure` reverts entirely to `main`.

Rejected alternatives:
- **B — shared sub-modules, dedicated enterprise root.** DRY and most maintainable, but a customer forking the enterprise folder must also carry the shared `modules/` dir via relative paths — not a clean single-folder fork. Rejected because forkability is the primary goal.
- **C — keep the flags + ship a hardened profile.** Least work, already tested, but does not meet the clarity/complexity goals — readers still wade through conditionals and there is no clean fork point.

**Honest trade-off:** a fork is not strictly *easier* than the flags (it trades conditional-complexity for duplication and future drift). It is decisively *clearer* for the target audience, which is what we are optimizing for. Drift risk is absorbed by the fork-and-own model.

---

## 4. Module boundary & posture (what is hardcoded)

`modules/azure-private/` always:
- deploys into an **existing resource group** (data lookup; deployment region inherited from that RG — no `location` variable),
- deploys into an **existing VNet / subnets** (customer supplies IDs),
- runs a **private API server** (`private_cluster_enabled = true`),
- uses **Azure CNI Overlay + Cilium** (`network_plugin_mode = overlay`, `network_policy = cilium`, `network_data_plane = cilium`),
- routes egress via **`userDefinedRouting`** (customer's subnet route table → firewall/NVA),
- uses a **user-assigned control-plane identity**,
- installs a single **internal NGINX** ingress (internal Azure Load Balancer),
- reaches external backing services (Postgres/Redis) via **Private Endpoint**.

These are structural assumptions written directly into the resources — not variables. That removal is the bulk of the simplification.

---

## 5. Input contract (the clean config)

**Removed from the variable surface entirely** (vs. the branch + the standard module):
`create_resource_group`, `create_vnet`, `create_waf`, `create_diagnostics`, `create_bastion`, `create_dns_zone`, `location`, `aks_network_plugin_mode`, `aks_network_policy`, `aks_outbound_type`, `aks_private_cluster_enabled`, `aks_authorized_ip_ranges`, `ingress_controller` (multi-option), `agic_subnet_id`, and the AGIC/istio/envoy-gateway-specific knobs that no longer apply. Plus the dual `local.location`/`local.resource_group_id` indirection and the `moved` blocks.

**Kept** — only what genuinely varies per environment:

| Category | Variables |
|---|---|
| Identity | `subscription_id`, `identifier` |
| Existing RG | `resource_group_name` (region inherited from it) |
| Existing network IDs | `vnet_id`, `aks_subnet_id`, `postgres_subnet_id`, `redis_subnet_id`, `bastion_subnet_id` |
| CIDRs | `aks_service_cidr`, `aks_dns_service_ip`, `aks_pod_cidr` |
| **Structural knob — API-server DNS** | `aks_private_dns_zone_id` (`""`=System / `"None"` / custom zone ID), `aks_private_cluster_public_fqdn_enabled` (default `false`) |
| **Structural knob — control-plane identity** | `aks_create_cluster_identity` *xor* `aks_cluster_identity_id` (mutually exclusive — the one surviving validation guard) |
| Backing-service source (kept per user) | `postgres_source` (`in-cluster`\|`external`), `redis_source` (`in-cluster`\|`external`); `external` ⇒ Private Endpoint |
| Standard app inputs | secrets (`postgres_admin_password`, `langsmith_admin_password`, `langsmith_license_key`, `langsmith_api_key_salt`, `langsmith_jwt_secret`), `langsmith_domain` (ingress host), `tls_certificate_source` (cert-manager / BYO cert — kept), node-pool sizing, `keyvault_purge_protection`, `amr_sku`, blob TTL settings, ClickHouse config |

Net: a reader sees an opinionated, top-to-bottom enterprise composition with ~2 structural knobs (API-server DNS mode + identity choice) plus the unavoidable environment IDs/CIDRs and app inputs.

---

## 6. Backing-service networking decision — Postgres via Private Endpoint

**Question raised:** is VNet-injected Flexible Server the only path, or should we recommend a Private Endpoint?

**Decision:** for the **external** Postgres path, the vendored `postgres` sub-module is rewritten to **public-network-access-disabled + Private Endpoint** (Private Link), mirroring the existing `redis` (AMR) module. VNet injection is dropped from this module.

**Rationale (grounded in Microsoft Learn — see References):**
1. **UDR compatibility (the clincher).** VNet-integrated Flexible Server is documented as **not supporting** a catch-all `0.0.0.0/0 → NVA` route on the server's subnet — it "can interfere with required platform connectivity... including High Availability scenarios." That routing is precisely what this module assumes (`userDefinedRouting` → firewall). A Private Endpoint reaches the server over the Microsoft backbone via Private Link, independent of the spoke's route table, sidestepping the conflict.
2. **Consistency.** Redis (AMR), Blob, and Key Vault already use Private Endpoint / Private Link. Making Postgres a PE gives one mental model — all backing services via Private Link.
3. **Hub-spoke friendliness.** PEs resolve cleanly across **peered VNets** and centralized private DNS; VNet injection scopes DNS to the injected VNet. PE also drops **subnet delegation** — the BYO Postgres subnet needs only an IP for the endpoint, not a Postgres-only delegated subnet.
4. **Microsoft's own framing.** The Private Link doc calls it "a recommended alternative to the networking capabilities provided by virtual network integration," and the security guidance lists "disable public network access → use Private Endpoints" first.

**Constraints carried into implementation:**
- VNet integration vs Private Endpoint is a **creation-time, mutually exclusive** choice on Flexible Server — fine for a greenfield module.
- The module creates the `privatelink.postgres.database.azure.com` and `privatelink.redis.azure.net` zones and links them to the customer's VNet. **Caveat (carried over):** if a platform team centrally manages those zones and already links them to the VNet, that conflicts (a VNet can't link two same-named zones). No BYO-private-DNS-zone toggle for Postgres/Redis exists yet; documented as a known limitation.
- BYO Postgres/Redis subnets become **Private Endpoint subnets** (regular subnets with spare IPs; no delegation, no dedicated-subnet requirement). README updated accordingly.

---

## 7. Sub-module inventory

**Vendored & kept** (copied into `modules/azure-private/infra/modules/`):
- `k8s-cluster` — posture baked in (overlay/Cilium/UDR/private/user-assigned identity); posture variables stripped; API-server-DNS + identity knobs kept; `api_server_access_profile`/`authorized_ip_ranges` removed; AGIC locals removed.
- `postgres` — **rewritten to Private Endpoint** (external path); `in-cluster` path preserved via `postgres_source`.
- `redis` — Private Endpoint (already the case); `in-cluster` path preserved via `redis_source`.
- `storage` (blob), `keyvault` — unchanged in substance.
- `k8s-bootstrap` — installs namespace, secrets, cert-manager, KEDA, and **internal NGINX** ingress.
- `bastion` — **always created** (the private-cluster apply host).
- `diagnostics` — **always created** (enterprise observability default).

**Dropped** (not copied):
- `networking` — never creates a VNet here.
- `waf` — public Application Gateway WAF; no fit for the internal-NGINX/private posture.
- `dns` — public Azure DNS zone; customers own DNS in hub-spoke.

**Ingress options dropped:** `agic`, `istio`, `istio-addon`, `envoy-gateway`, `none` — collapsed to a single internal NGINX.

---

## 8. Validation guards

Of the branch's four `terraform_data` precondition guards, **three become structurally impossible** and are removed:
- "UDR requires BYO VNet" — always true (always BYO VNet).
- "Cilium requires overlay" — always true (overlay hardcoded).
- "private cluster forbids authorized_ip_ranges" — the variable no longer exists.

**Surviving guard:** the control-plane identity mutual-exclusion (`aks_create_cluster_identity` xor `aks_cluster_identity_id`).

---

## 9. Testing strategy

- Port `network_security.tftest.hcl` into `modules/azure-private/infra/tests/`, adjusted for the always-on posture:
  - Assert overlay / Cilium data plane / `userDefinedRouting` / `private_cluster_enabled` are set **unconditionally** (no longer behind input variables).
  - Assert the plan **never** creates a resource group or VNet.
  - Assert external Postgres produces a **Private Endpoint** (not a delegated/VNet-injected server).
  - Keep the identity mutual-exclusion **negative** test (`expect_failures`).
- Offline gate (no Azure calls, mocked providers): `terraform fmt -check -recursive`, `terraform validate`, `terraform test` all green — the same bar the branch meets today (currently 9/9).
- Apply-level demonstration reuses the tiered plan already drafted (offline → plan-only → baseline apply → **private-cluster apply from an in-VNet jump host**), now targeting the dedicated module.

---

## 10. Documentation

- New `modules/azure-private/README.md` — a focused, always-on rewrite of the branch's `BYO_NETWORK.md`: prerequisites (existing RG; VNet + AKS/Postgres-PE/Redis-PE/bastion subnets with service endpoints; route table → firewall; in-VNet apply host), the ~2 structural knobs, the API-server-DNS three modes, the control-plane-identity three modes, and the PE-based backing-service wiring.
- New `modules/azure-private/infra/terraform.tfvars.example` — the single worked config (the module is inherently hardened, so no "hardened vs not" split). `.tfvars.example` is not gitignored (only `*.tfvars` is).
- Revert `modules/azure/README.md` to `main` (BYO section removed) as part of the revert.

---

## 11. Relationship to `modules/azure`, migration, branch strategy

- **Greenfield module** — no state migration, no `moved` blocks; nothing has prior state at the new addresses.
- **`modules/azure` reverts to exactly `main`.** Existing standard deployments are untouched (they never saw the branch's flags), so there is no plan churn for them.
- **Branch strategy:** on `feat/aks-network-security-byo`, revert the `modules/azure` changes and add `modules/azure-private/`. (Exact git sequencing is an implementation-plan concern.) Local commits only; the user pushes/PRs themselves.

---

## 12. Implementation staging (outline — detail goes to the implementation plan)

1. **Revert** `modules/azure` to `main` on the branch (drop BYO flags, validations, `moved` blocks, doc section).
2. **Scaffold** `modules/azure-private/infra` by copying `modules/azure/infra`; drop `networking`, `waf`, `dns`.
3. **Simplify the root** — remove the toggles; RG via data lookup; region from RG; BYO subnet inputs; internal NGINX hardcoded.
4. **Rewrite `postgres`** to Private Endpoint (external); preserve `postgres_source` in-cluster path; confirm `redis` PE + `redis_source`.
5. **Bake posture into `k8s-cluster`** — overlay/Cilium/UDR/private/user-assigned identity hardcoded; strip posture vars; keep DNS-zone + identity knobs.
6. **Trim `validations.tf`** to the single identity guard.
7. **Port tests** and reach offline-green.
8. **Docs** — module README + `terraform.tfvars.example`; revert standard README.
9. **Verify** — `fmt`/`validate`/`test`; optional plan against a real environment.

---

## 13. Resolved decisions / open risks

**Resolved:**
- **TLS for internal ingress** — keep `tls_certificate_source` (carry the existing cert-manager / BYO-cert behavior). Note: public ACME (HTTP-01/DNS-01) does not fit a private/internal cluster cleanly, so the recommended value for this module is a BYO / internal-CA certificate; the README will call this out.
- **Module name** — `modules/azure-private`.

**Open risks:**
- **Drift management.** Vendored sub-modules will diverge from `modules/azure` over time. Accepted by the fork-and-own model; worth a short note in the README about provenance.
- **Centralized private DNS** for Postgres/Redis remains unsolved (documented limitation).

---

## 14. References

- Networking overview (two modes): https://learn.microsoft.com/azure/postgresql/network/concepts-networking-public
- Private access (VNet integration) + unsupported NVA catch-all route: https://learn.microsoft.com/azure/postgresql/network/concepts-networking-private
- Networking with Private Link ("recommended alternative to virtual network integration"; PE/VNet-injection mutually exclusive): https://learn.microsoft.com/azure/postgresql/network/concepts-networking-private-link
- Security — network (disable public access → Private Endpoints first): https://learn.microsoft.com/azure/postgresql/security/security-overview#network-security
- AKS limit egress traffic (UDR firewall allowlist): https://learn.microsoft.com/azure/aks/limit-egress-traffic
