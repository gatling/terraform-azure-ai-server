locals {
  port = 8080
  # The app's own FQDN, which ingress[0].fqdn reports once the app exists: built from the environment to avoid a cycle.
  public_base_url = "https://${var.name}.${azurerm_container_app_environment.gatling_container_env.default_domain}"
  environment = merge(var.container.environment, {
    GATLING_SERVER_PUBLIC_BASE_URL  = local.public_base_url
    GATLING_MODEL_ENDPOINT_BASE_URL = var.server.model.base_url
    GATLING_MODEL_ENDPOINT_MODEL    = var.server.model.name
    # Container Apps ends every HTTP request at 240 s: a tool call waits 3 min, 60 s under it as the server asks of
    # any proxy, then hands a conversion still running back to a client on a stateless MCP session, which retries.
    GATLING_SERVER_SYNC_TIMEOUT   = "PT3M"
    GATLING_MCP_CONTINUE_ON_RETRY = "true"
  })
  secrets = concat(
    [
      {
        name        = "GATLING_MODEL_ENDPOINT_API_KEY"
        secret_name = "model-api-key"
        secret_id   = var.server.model.api_key_secret_id
      }
    ],
    var.server.request_state_key_secret_id != null ? [
      {
        name        = "GATLING_MCP_REQUEST_STATE_KEY"
        secret_name = "mcp-request-state-key"
        secret_id   = var.server.request_state_key_secret_id
      }
    ] : []
  )
  # Pull with the identity, or with a username and password. Told apart by the username, a literal in practice, rather
  # than by the ID, which is unknown at plan time when the registry is created in the same configuration.
  registry_identity = var.container.registry != null && try(var.container.registry.username, null) == null
  registry_password = var.container.registry != null && try(var.container.registry.username, null) != null
}
