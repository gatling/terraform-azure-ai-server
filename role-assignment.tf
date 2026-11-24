resource "azurerm_user_assigned_identity" "gatling_identity" {
  name                = "${var.name}-identity"
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags
}

resource "azurerm_role_assignment" "key_vault_secrets_user" {
  count                = var.key_vault_authorization == "rbac" ? 1 : 0
  scope                = var.key_vault_id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.gatling_identity.principal_id
  principal_type       = "ServicePrincipal"
}

# Azure can take minutes to apply a new role assignment, and Container Apps reads the secrets when it creates the app.
resource "time_sleep" "key_vault_role_propagation" {
  count           = var.key_vault_authorization == "rbac" ? 1 : 0
  create_duration = "60s"

  triggers = {
    role_assignment_id = azurerm_role_assignment.key_vault_secrets_user[0].id
  }
}

resource "azurerm_role_assignment" "acr_pull" {
  count                = local.registry_identity ? 1 : 0
  scope                = var.container.registry.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.gatling_identity.principal_id
  principal_type       = "ServicePrincipal"
}

# Likewise, Container Apps pulls the image when it creates the app.
resource "time_sleep" "acr_pull_role_propagation" {
  count           = local.registry_identity ? 1 : 0
  create_duration = "60s"

  triggers = {
    role_assignment_id = azurerm_role_assignment.acr_pull[0].id
  }
}

resource "azurerm_key_vault_access_policy" "container_app_policy" {
  count              = var.key_vault_authorization == "access-policy" ? 1 : 0
  key_vault_id       = var.key_vault_id
  tenant_id          = azurerm_user_assigned_identity.gatling_identity.tenant_id
  object_id          = azurerm_user_assigned_identity.gatling_identity.principal_id
  secret_permissions = ["Get"]
}
