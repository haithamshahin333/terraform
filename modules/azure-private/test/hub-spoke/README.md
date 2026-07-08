# Test scaffold — hub-and-spoke + Azure Firewall for `azure-private`

> **Test-only.** This stands up the *prerequisite* network that `modules/azure-private`
> consumes (it's a BYO-VNet module). It is **not** part of a production deployment. It deploys
> into an **existing resource group** (`var.resource_group_name`, default `rg-langsmith-test`) and
> never creates or deletes that RG — `terraform destroy` removes only the scaffold's resources.
> Apply it, feed its outputs into `azure-private`, run the module **from the jumpbox**, then
> `terraform destroy` everything. **It runs an Azure Firewall and a VM — it costs money while
> up.** Tear it down when done.

## What it creates

```
Hub VNet 10.0.0.0/16
  ├─ AzureFirewallSubnet            (10.0.0.0/26)
  ├─ AzureFirewallManagementSubnet  (10.0.0.64/26)   ← required by Firewall Basic
  └─ Azure Firewall (Basic) + policy: allow AKS egress
        • app rule:  AzureKubernetesService FQDN tag (80/443)
        • net rules: UDP 1194 + TCP 9000 → AzureCloud, UDP 123 (NTP)
Spoke VNet 10.1.0.0/16
  ├─ aks         (10.1.0.0/22)  route table 0.0.0.0/0 → firewall; SE: Storage + KeyVault
  ├─ postgres-pe (10.1.4.0/24)  private-endpoint subnet (NOT delegated)
  ├─ redis-pe    (10.1.5.0/24)  private-endpoint subnet
  └─ jumpbox     (10.1.6.0/24)  apply-host VM (public IP, SSH from your CIDR only)
Peering hub <-> spoke (forwarded traffic allowed)
```

## Usage

### Step 1 — Apply the scaffold (from anywhere)

```bash
cd modules/azure-private/test/hub-spoke
cp terraform.tfvars.example terraform.tfvars
# edit: subscription_id, allowed_ssh_cidr (your IP/32), jumpbox_ssh_public_key
terraform init
terraform apply

# Grab the values for the infra/ root:
terraform output azure_private_tfvars     # paste into ../../infra/terraform.tfvars
terraform output -raw jumpbox_ssh         # SSH command for the apply host
```

### Step 2 — Apply `infra/` (from anywhere)

The `infra/` root has no Kubernetes or Helm providers and is not blocked by the private API
server. Run it from your laptop or any CI host:

```bash
cd ../../infra
cp terraform.tfvars.example terraform.tfvars
# Paste the azure_private_tfvars output from the scaffold, fill in subscription_id + secrets
terraform init   # configure a remote backend (backend.tf) before this for shared state
terraform plan
terraform apply
```

### Step 3 — SSH to the jumpbox

```bash
# from the scaffold output:
terraform -chdir=modules/azure-private/test/hub-spoke output -raw jumpbox_ssh
# => ssh azureuser@<public-ip>
```

On the jumpbox: install `az`, `terraform`, `kubectl`, `helm`; then `az login`.

### Step 4 — Apply `bootstrap/` (from the jumpbox)

The `bootstrap/` root installs in-cluster components (KEDA, NGINX, namespace,
Postgres/Redis K8s secrets). It discovers everything from Azure data sources and Key Vault — it
needs only three variables:

| Variable | Source |
|---|---|
| `subscription_id` | your Azure subscription ID |
| `resource_group_name` | from the `azure_private_tfvars` output (same RG) |
| `identifier` | the `identifier` you used in `infra/terraform.tfvars` |

```bash
# On the jumpbox — clone the repo, then:
cd modules/azure-private/bootstrap
terraform init   # configure the same remote backend used by infra/
terraform apply \
  -var="subscription_id=<SUB>" \
  -var="resource_group_name=<RG>" \
  -var="identifier=<IDENTIFIER>"
```

Verify:
```bash
kubectl -n langsmith get secret            # langsmith-postgres-secret / langsmith-redis-secret present
kubectl get pods -A | grep -E 'keda|ingress-nginx'   # Running
```

For TLS, create the self-signed `langsmith-tls` secret (testing only):
```bash
bash modules/azure-private/infra/scripts/create-tls-secret.sh --hostname langsmith.local
```

See [`../../DEPLOYMENT.md`](../../DEPLOYMENT.md) for the full module deploy runbook (incl. the
in-VNet apply-host requirement and the Phase-4 Helm step).

## Notes

- **CIDR overlap:** `azure-private`'s default `aks_service_cidr` (`10.0.64.0/20`) overlaps the
  hub `10.0.0.0/16`. The `azure_private_tfvars` output already overrides it to `10.2.0.0/20`
  (with `aks_pod_cidr = 10.244.0.0/16`) — keep those non-overlapping values.
- **Two VMs in the jumpbox subnet:** `azure-private` also provisions its own bastion VM (always
  on) in `bastion_subnet_id`. That's fine — this scaffold's jumpbox is your *apply host*; the
  module's bastion is for day-2 access.
- **System private DNS:** with `aks_private_dns_zone_id = ""`, AKS auto-links its API-server
  zone to the spoke VNet, so the jumpbox resolves the private API. No custom DNS forwarder is
  needed in this basic setup.
- **`infra/` is not blocked by the private API.** Apply it from anywhere. Only `bootstrap/`
  needs VNet connectivity (it uses the Kubernetes and Helm providers).

## Teardown

Destroy `bootstrap/` first (from the jumpbox), then `infra/`, then the scaffold:

```bash
# On the jumpbox:
terraform -chdir=modules/azure-private/bootstrap destroy

# From anywhere:
terraform -chdir=modules/azure-private/infra destroy

# Then the scaffold:
cd modules/azure-private/test/hub-spoke && terraform destroy
```
