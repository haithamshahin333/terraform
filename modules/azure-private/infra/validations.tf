# ══════════════════════════════════════════════════════════════════════════════
# Input-combination guards for modules/azure-private.
# The hardened posture (always BYO VNet, overlay+Cilium, UDR, private API server)
# makes the other cross-field guards structurally impossible, so only the
# control-plane identity choice remains a real either/or.
# ══════════════════════════════════════════════════════════════════════════════

resource "terraform_data" "validate_cluster_identity_exclusive" {
  lifecycle {
    precondition {
      condition     = !(var.aks_create_cluster_identity && var.aks_cluster_identity_id != "")
      error_message = "Set only one of aks_create_cluster_identity or aks_cluster_identity_id (mutually exclusive)."
    }
  }
}
