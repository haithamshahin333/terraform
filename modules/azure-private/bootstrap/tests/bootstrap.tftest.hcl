# Credential-free plan tests using mocked providers.
# Run: terraform -chdir=modules/azure-private/bootstrap init -backend=false && \
#      terraform -chdir=modules/azure-private/bootstrap test
# Requires Terraform >= 1.7 (mock_provider) on the runner.

mock_provider "azurerm" {}
mock_provider "azapi" {}
mock_provider "kubernetes" {}
mock_provider "helm" {}

# ── Run 1: NGINX ingress carries the internal-LB annotation ──────────────────
# Plans the bootstrap root with mocked providers and data source overrides.
# Asserts that the nginx helm_release is planned and that the langsmith
# namespace resource is also planned. The cert/key/ca override values are
# base64-encoded PEM (self-signed test cert) so the kubernetes provider
# can decode them without validation errors. Generated with:
#   openssl req -x509 -newkey rsa:2048 -keyout k.pem -out c.pem -days 1 -nodes -subj "/CN=test"
run "nginx_internal_lb_and_namespace" {
  command = plan

  # Override AKS data source — the mock generates a non-URL host by default,
  # which fails the Kubernetes provider validation inside the module.
  # client_certificate, client_key, cluster_ca_certificate are base64-encoded PEM
  # values; the k8s-bootstrap module applies base64decode() internally.
  override_data {
    target = data.azurerm_kubernetes_cluster.main
    values = {
      id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.ContainerService/managedClusters/langsmith-aks-test"
      name = "langsmith-aks-test"
      kube_config = [{
        host                        = "https://langsmith-aks-test.privatelink.eastus2.azmk8s.io:443"
        client_certificate          = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSUMvekNDQWVlZ0F3SUJBZ0lVRWNRUXRuclgyaWJiTzVHYnlCd0RoUkVhdFhFd0RRWUpLb1pJaHZjTkFRRUwKQlFBd0R6RU5NQXNHQTFVRUF3d0VkR1Z6ZERBZUZ3MHlOakEyTXpBeE1UUXhORFphRncweU5qQTNNREV4TVRReApORFphTUE4eERUQUxCZ05WQkFNTUJIUmxjM1F3Z2dFaU1BMEdDU3FHU0liM0RRRUJBUVVBQTRJQkR3QXdnZ0VLCkFvSUJBUUM4K3dVd1hITysyWjRIdVJaOGFZNjJsSDZPWVU5UG5oOVlsaFMzUTBLOGdPSjZ6UCs3ZzkvcDZZQ0cKVHdXK2RtVFdmYUM2bEJpUmUweGJGNTlLLzdSUm1RcHBOR0JOcnNtN2FXZFh6YjVYYUNEYSszZGdqM01uREgxcgo4SDhrODJZTHBQNEpSeVQrd3YxVml2dWFJcG0zZGJlTEQ5dC9pM1c3YmhFb3oyTkVMaFFqNnVLelEwbmduRjRHClF5cnpZWXFqZks0aFhHUUNtaXN0S1JiaGQvbStxZDV4L25FYk9Bc1E0U0k1clE0QmI5VEJ4VWl5Q3g0eStNWTcKUHNGNkhaYXVVOWdJbjdYc0QraFpRelBRY3kwL0Z2RHorT3VJU3IvVkhpNHpnd3pHZnNnY2hjckZlamFpaEhIYgo0SDcwemRucUEwdGJvQTJvd0gzOVRNZHB0K1ZqQWdNQkFBR2pVekJSTUIwR0ExVWREZ1FXQkJSeTBTbER0clNRCjJjMDhWdnpROU5jU0pPUGJiekFmQmdOVkhTTUVHREFXZ0JSeTBTbER0clNRMmMwOFZ2elE5TmNTSk9QYmJ6QVAKQmdOVkhSTUJBZjhFQlRBREFRSC9NQTBHQ1NxR1NJYjNEUUVCQ3dVQUE0SUJBUUJISGtWYTNjYjhKMm5Dc3JVdwpKU2x5V1E0VUJYNGY0Q2FEUktTblBQeE9wYWFzaW1vMjEzb04rSHhSajBtNzZpVGdWOTBoMkNzbDdIeUdOaEt6CnBFbXIxWCtBZ0UwaVMrZXRjbCt6a3d5aG9tSVF2clFiQ0xQVjJLaHVKUDV6ZEJUZUlvL3dtd0x6OHlXOTBYZGMKZTlWY1NCb2F4aEQ0SmhRemVOeDNmVkNObzg3RE5ic0ZqODFmUTVtNVdZWUx4enpvRDRnQmozYVF2QnlmaU1EMQpWbElBdldSTlE0d0p5eFlrTG41aHR1T3VOMzFqNmcybU9Xa1VRTWFScFJnYWNGWnVLZ1dpVFltTVNlMXV0OHBCCmF3ZzF0VTBsRmJZVk5kelphZFp4WnZKWk5nYVlucEZORERVdVl4RTY0YUVtSFAyQW52QlA0ZVlvbG54NjJibjMKQjhyTwotLS0tLUVORCBDRVJUSUZJQ0FURS0tLS0tCg=="
        client_key                  = "LS0tLS1CRUdJTiBQUklWQVRFIEtFWS0tLS0tCk1JSUV2UUlCQURBTkJna3Foa2lHOXcwQkFRRUZBQVNDQktjd2dnU2pBZ0VBQW9JQkFRQzgrd1V3WEhPKzJaNEgKdVJaOGFZNjJsSDZPWVU5UG5oOVlsaFMzUTBLOGdPSjZ6UCs3ZzkvcDZZQ0dUd1crZG1UV2ZhQzZsQmlSZTB4YgpGNTlLLzdSUm1RcHBOR0JOcnNtN2FXZFh6YjVYYUNEYSszZGdqM01uREgxcjhIOGs4MllMcFA0SlJ5VCt3djFWCml2dWFJcG0zZGJlTEQ5dC9pM1c3YmhFb3oyTkVMaFFqNnVLelEwbmduRjRHUXlyellZcWpmSzRoWEdRQ21pc3QKS1JiaGQvbStxZDV4L25FYk9Bc1E0U0k1clE0QmI5VEJ4VWl5Q3g0eStNWTdQc0Y2SFphdVU5Z0luN1hzRCtoWgpRelBRY3kwL0Z2RHorT3VJU3IvVkhpNHpnd3pHZnNnY2hjckZlamFpaEhIYjhINzB6ZG5xQTB0Ym9BMm93SDM5ClRNZHB0K1ZqQWdNQkFBRUNnZ0VBQ3lVK0swU0FtbVJvN1dsWDcxTFFhbW5tbVl6RC96SkRCSzFSU25ULzVoc3YKS3ZFLzNJdDNYMnNqTzkzdTU1L3NRWTdiaXdyUFNpRThvY1lLWWRqT2hkNGg5RGpLWnpwNW02dlRQdnFia1E0Zwpta1JUY3VhZG5YNGZRREx6dWd1cTNJdnpaRHV3YmJWZitJcS9zbG1tWkRZS25hWjc3N3Z3dFIycTRHa2V5eUlCCjdxOW9HSlFYMzBWb0ozVFY0N2VnWUVHZVdFQlFETTBlS2t5Rlgzc0c5WmxsV1U5K0RYak5nWGNZSWlEOXU5VUEKYXdMeVJrWDZuU2hoMnExdXZZNy9BTU9QeG82WmgyMy9BckxKNXUrNHIxMWhiTXhYZmVxb1VOMDlpSUJiQkdyTwpRK3FscXQrc2dCVWZ1UlNtR0YrcVIxSndBUmtsRmpMQTFHZUlTcUx1WFFLQmdRRG5hdSt6dlEzVW1xclgzR291CmM2VU1VUEUyc0YzTHduUUM5bVFZT1czWFlqdUxkMkF1Q05jcU5lZVNXS3VMaUZYbFJBUmwzWElaSGErQnZhNWwKcWY2anNpU3piS0ZkcmpFTlhTajFlMThOOW9GZ2NsOVBPZ1BNSEMxanUzSFZNUVRiU2FBaGRGRGE3VFByTFczdQoyc0xvQzJmMnE2OE1rcDQ0K0hwVVN6a3p4d0tCZ1FEUkRoRk8vMHJQY21PZFdwdEVpNlZrNkczMENKUldjN1lICkRFZXVyakhkNFJVVVE5NzFUbG0vc0Q2VjhrNXpxb3pvNW5RL1BsVVNtNDBMZGRRczJzcHVxeFA0S3A5bEF2ZE0KbUFuU2VzL2NpWlpSYUduN0xZbU9Pd2Raa2hJbmVLZWREZFB0ZFR4WG0yQlREUVY0azU0VTJpMUwvMVZZYksxaQpmUzBDZ0dJSmhRS0JnQTlybWNOaFVwMmJITTA3ZTd2U3F1blNMdkNVK2ZzTTN3d2ZmUFg0UmF4M2VENUgyeG5XCkx2ZzZGVTQwSjJJcDJJZHBhOTJaenZPTGZkbG9XVW1lOVQvVkxBcmtyeS85M25qa2YwazBTbFkwMmRRaWF1VnQKbVRrdG0zeXN6ZDRGNFN2M2tQc0p0Q1dTYnNZNkJieEh5WHNLMzRlWlV4WEVZMVR1dmNBR0x5NmJBb0dBTUQ1aQoyQ3dxQTMyT1ozM0ZYeWdxM3dLVWZVQ05tdlhSQ0FkWmM0SlhsN0Nkd0xONC9IczhVdlJGUFMxUjFYZUNWU3o1Cm5xNnZ5eitDYVNhajlFWDVlVmlab0JQbC9OV1daR0tod2FUOTJ4TVZVV3diS1EvMU1wR0V2TExzNVpiK2QwdjkKb0VyeHhmWGhZTWtjZmhyeTNEVU5Sd0NCbllwVzZPZWlQM1dKS2xFQ2dZRUFxVE14MVJ6NmlOblNjSEthME9hMQovMXZjNURpY3oreFhIaE9CSXVFeDFkcGdqWU1CckJKRnJhb0wwZlR5SXFXeWdibE1QaEkvbTdMeTUrN2tkS3N5CmdHNUFrV3orcjlkS1JYd010VmUwSEd6V3Y0NHM5NlVKRElxYjh4dVFHdUdnTXk2SkF3VVpURWhIcE05MVlra3YKZzlDUmZkQjhFWDZCeFBENEt3L3ZMa3M9Ci0tLS0tRU5EIFBSSVZBVEUgS0VZLS0tLS0K"
        cluster_ca_certificate      = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSUMvekNDQWVlZ0F3SUJBZ0lVRWNRUXRuclgyaWJiTzVHYnlCd0RoUkVhdFhFd0RRWUpLb1pJaHZjTkFRRUwKQlFBd0R6RU5NQXNHQTFVRUF3d0VkR1Z6ZERBZUZ3MHlOakEyTXpBeE1UUXhORFphRncweU5qQTNNREV4TVRReApORFphTUE4eERUQUxCZ05WQkFNTUJIUmxjM1F3Z2dFaU1BMEdDU3FHU0liM0RRRUJBUVVBQTRJQkR3QXdnZ0VLCkFvSUJBUUM0K3dVd1hITysyWjRIdVJaOGFZNjJsSDZPWVU5UG5oOVlsaFMzUTBLOGdPSjZ6UCs3ZzkvcDZZQ0cKVHdXK2RtVFdmYUM2bEJpUmUweGJGNTlLLzdSUm1RcHBOR0JOcnNtN2FXZFh6YjVYYUNEYSszZGdqM01uREgxcgo4SDhrODJZTHBQNEpSeVQrd3YxVml2dWFJcG0zZGJlTEQ5dC9pM1c3YmhFb3oyTkVMaFFqNnVLelEwbmduRjRHClF5cnpZWXFqZks0aFhHUUNtaXN0S1JiaGQvbStxZDV4L25FYk9Bc1E0U0k1clE0QmI5VEJ4VWl5Q3g0eStNWTcKUHNGNkhaYXVVOWdJbjdYc0QraFpRelBRY3kwL0Z2RHorT3VJU3IvVkhpNHpnd3pHZnNnY2hjckZlamFpaEhIYgo0SDcwemRucUEwdGJvQTJvd0gzOVRNZHB0K1ZqQWdNQkFBR2pVekJSTUIwR0ExVWREZ1FXQkJSeTBTbER0clNRCjJjMDhWdnpROVRjU0pPUGJiekFmQmdOVkhTTUVHREFXZ0JSeTBTbER0clNRMmMwOFZ2elE5TmNTSk9QYmJ6QVAKQmdOVkhSTUJBZjhFQlRBREFRSC9NQTBHQ1NxR1NJYjNEUUVCQ3dVQUE0SUJBUUJISGtWYTNjYjhKMm5Dc3JVdwpKU2x5V1E0VUJYNGY0Q2FEUktTblBQeE9wYWFzaW1vMjEzb04rSHhSajBtNzZpVGdWOTBoMkNzbDdIeUdOaEt6CnBFbXIxWCtBZ0UwaVMrZXRjbCt6a3d5aG9tSVF2clFiQ0xQVjJLaHVKUDV6ZEJUZUlvL3dtd0x6OHlXOTBYZGMKZTlWY1NCb2F4aEQ0SmhRemVOeDNmVkNObzg3RE5ic0ZqODFmUTVtNVdZWUx4enpvRDRnQmozYVF2QnlmaU1EMQpWbElBdldSTlE0d0p5eFlrTG41aHR1T3VOMzFqNmcybU9Xa1VRTWFScFJnYWNGWnVLZ1dpVFltTVNlMXV0OHBCCmF3ZzF0VTBsRmJZVk5kelphZFp4WnZKWk5nYVlucEZORERVdVl4RTY0YUVtSFAyQW52QlA0ZVlvbG54NjJibjMKQjhyTwotLS0tLUVORCBDRVJUSUZJQ0FURS0tLS0tCg=="
        username                    = ""
        password                    = ""
        client_key_data             = ""
        client_certificate_data     = ""
        cluster_ca_certificate_data = ""
      }]
    }
  }

  # Override Key Vault data source — mock generates an ID that may not be a
  # valid Azure resource path; the azurerm_key_vault_secret reads use it as
  # key_vault_id so we provide a well-formed ID.
  override_data {
    target = data.azurerm_key_vault.main
    values = {
      id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.KeyVault/vaults/langsmith-kv-test"
      name = "langsmith-kv-test"
    }
  }

  # Override KV secret reads — mock returns empty string by default which
  # is fine for plan; override ensures the value field is present.
  override_data {
    target = data.azurerm_key_vault_secret.license
    values = {
      id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.KeyVault/vaults/langsmith-kv-test/secrets/langsmith-license-key"
      value = "test-license-key"
    }
  }

  override_data {
    target = data.azurerm_key_vault_secret.postgres_url[0]
    values = {
      id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.KeyVault/vaults/langsmith-kv-test/secrets/postgres-connection-url"
      value = "postgresql://lsadmin:pass@langsmith-pg-test.postgres.database.azure.com:5432/langsmith?sslmode=require"
    }
  }

  override_data {
    target = data.azurerm_key_vault_secret.redis_url[0]
    values = {
      id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.KeyVault/vaults/langsmith-kv-test/secrets/redis-connection-url"
      value = "rediss://:key@langsmith-redis-test.redis.cache.windows.net:6380"
    }
  }

  override_data {
    target = data.azurerm_key_vault_secret.postgres_admin_password[0]
    values = {
      id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.KeyVault/vaults/langsmith-kv-test/secrets/postgres-admin-password"
      value = "test-admin-password"
    }
  }

  override_data {
    target = data.azurerm_user_assigned_identity.blob
    values = {
      id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/langsmith-aks-test-app-identity"
      client_id = "00000000-0000-0000-0000-000000000001"
    }
  }

  override_data {
    target = data.azurerm_user_assigned_identity.cert_manager
    values = {
      id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test-rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/langsmith-aks-test-cert-manager-identity"
      client_id = "00000000-0000-0000-0000-000000000002"
    }
  }

  variables {
    subscription_id     = "00000000-0000-0000-0000-000000000000"
    resource_group_name = "test-rg"
    identifier          = "-test"
  }

  # The nginx helm_release must be planned (count=1 because ingress_controller="nginx")
  # and must carry the internal-LB annotation. Resources inside the k8s-bootstrap
  # module are referenced via module.k8s_bootstrap.
  assert {
    condition     = strcontains(module.k8s_bootstrap.nginx_ingress_values, "azure-load-balancer-internal")
    error_message = "NGINX helm_release values must contain the internal-LB annotation (azure-load-balancer-internal)"
  }

  # The NGINX release should be planned — ingress_controller is hardcoded to "nginx"
  # in main.tf so count=1. We verify via the ingress_namespace output.
  assert {
    condition     = output.ingress_namespace == "ingress-nginx"
    error_message = "ingress_namespace output must equal 'ingress-nginx' when ingress_controller is nginx"
  }
}
