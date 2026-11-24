resource "azurerm_container_app_environment" "gatling_container_env" {
  name                = "${var.name}-env"
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags
}

resource "azurerm_container_app" "gatling_container" {
  name                         = var.name
  resource_group_name          = var.resource_group_name
  container_app_environment_id = azurerm_container_app_environment.gatling_container_env.id
  # One replica of one revision: the server keeps its conversions, uploads and downloads in memory.
  revision_mode = "Single"
  tags          = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.gatling_identity.id]
  }

  ingress {
    external_enabled = true
    target_port      = local.port
    traffic_weight {
      percentage      = 100
      latest_revision = true
    }
  }

  dynamic "secret" {
    for_each = local.secrets
    content {
      name                = secret.value.secret_name
      key_vault_secret_id = secret.value.secret_id
      identity            = azurerm_user_assigned_identity.gatling_identity.id
    }
  }

  dynamic "secret" {
    for_each = local.registry_password ? [var.container.registry.password_secret_id] : []
    content {
      name                = "registry-password"
      key_vault_secret_id = secret.value
      identity            = azurerm_user_assigned_identity.gatling_identity.id
    }
  }

  # Without it, Container Apps pulls the image anonymously.
  dynamic "registry" {
    for_each = var.container.registry != null ? [var.container.registry] : []
    content {
      server               = registry.value.server
      identity             = local.registry_identity ? azurerm_user_assigned_identity.gatling_identity.id : null
      username             = registry.value.username
      password_secret_name = local.registry_password ? "registry-password" : null
    }
  }

  template {
    min_replicas = 1
    max_replicas = 1

    container {
      name   = "gatling-ai-server"
      image  = var.container.image
      cpu    = var.container.cpu
      memory = var.container.memory

      dynamic "env" {
        for_each = local.environment
        content {
          name  = env.key
          value = env.value
        }
      }

      dynamic "env" {
        for_each = local.secrets
        content {
          name        = env.value.name
          secret_name = env.value.secret_name
        }
      }

      # Readiness only: the startup check (/q/health/started) probes the model endpoint, which some providers keep
      # down while conversions run.
      startup_probe {
        transport               = "HTTP"
        port                    = local.port
        path                    = "/q/health/ready"
        interval_seconds        = 10
        timeout                 = 5
        failure_count_threshold = 10
      }

      readiness_probe {
        transport               = "HTTP"
        port                    = local.port
        path                    = "/q/health/ready"
        interval_seconds        = 10
        timeout                 = 5
        failure_count_threshold = 3
        success_count_threshold = 1
      }
    }
  }

  lifecycle {
    postcondition {
      condition     = "https://${self.ingress[0].fqdn}" == local.public_base_url
      error_message = "The container app's FQDN differs from GATLING_SERVER_PUBLIC_BASE_URL (${local.public_base_url})."
    }
  }

  depends_on = [
    azurerm_key_vault_access_policy.container_app_policy,
    time_sleep.key_vault_role_propagation,
    time_sleep.acr_pull_role_propagation,
  ]
}
