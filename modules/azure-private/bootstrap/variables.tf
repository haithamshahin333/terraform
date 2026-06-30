# ── Required ───────────────────────────────────────────────────────────────────

variable "subscription_id" {
  type        = string
  description = "Azure subscription ID containing the AKS cluster and Key Vault"
}

variable "resource_group_name" {
  type        = string
  description = "Name of the resource group that holds the AKS cluster, Key Vault, and managed identities (created by the infra root)"
}

# ── Naming ─────────────────────────────────────────────────────────────────────

variable "identifier" {
  type        = string
  description = "Suffix appended to resource names (e.g. \"-dev\"). Must match the identifier used when applying the infra root."
  default     = ""
}

# ── Key Vault ──────────────────────────────────────────────────────────────────

variable "key_vault_name" {
  type        = string
  description = "Key Vault name. Defaults to 'langsmith-kv<identifier>' when empty."
  default     = ""
}

# ── Namespace ─────────────────────────────────────────────────────────────────

variable "langsmith_namespace" {
  type        = string
  description = "Kubernetes namespace for LangSmith workloads"
  default     = "langsmith"
}

# ── Backing services ──────────────────────────────────────────────────────────

variable "use_external_postgres" {
  type        = bool
  description = "Read postgres-connection-url and postgres-admin-password from Key Vault and pass them to the k8s-bootstrap module"
  default     = true
}

variable "use_external_redis" {
  type        = bool
  description = "Read redis-connection-url from Key Vault and pass it to the k8s-bootstrap module"
  default     = true
}

# ── TLS ────────────────────────────────────────────────────────────────────────

variable "tls_certificate_source" {
  type        = string
  description = "TLS certificate source. 'letsencrypt' = HTTP-01 via cert-manager. 'dns01' = DNS-01 via Azure DNS + Workload Identity. 'none' = skip."
  default     = "none"

  validation {
    condition     = contains(["letsencrypt", "dns01", "none"], var.tls_certificate_source)
    error_message = "tls_certificate_source must be 'letsencrypt', 'dns01', or 'none'."
  }
}

variable "letsencrypt_email" {
  type        = string
  description = "Email for Let's Encrypt certificate notifications. Required when tls_certificate_source = 'dns01'."
  default     = ""
}

# ── cert-manager / KEDA versions ──────────────────────────────────────────────
# Mirrors the defaults in the k8s-bootstrap module. Set here only if you need
# to pin a version at the root level; otherwise the module default is used.

variable "cert_manager_version" {
  type        = string
  description = "cert-manager Helm chart version. Defaults to the k8s-bootstrap module default (v1.14.4) when null."
  default     = null
}

variable "keda_version" {
  type        = string
  description = "KEDA Helm chart version. Defaults to the k8s-bootstrap module default (2.14.0) when null."
  default     = null
}
