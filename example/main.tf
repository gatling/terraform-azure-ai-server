provider "azurerm" {
  features {}
  subscription_id = "<SubscriptionUUID>"
}

# Deploy Gatling AI Server on Azure Container Apps
# Reference: https://docs.gatling.io/ai/server/
module "ai-server" {
  # From the Terraform Registry: source = "gatling/ai-server/azure", with the module's version
  source              = "../"
  resource-group-name = "<ResourceGroup>"
  location            = "<Region>"
  key-vault-id        = "/subscriptions/<SubscriptionUUID>/resourceGroups/<ResourceGroup>/providers/Microsoft.KeyVault/vaults/<Vault>"

  server = {
    # Any OpenAI-compatible endpoint: Anthropic, OpenAI, Azure OpenAI, a gateway of your own
    model = {
      base-url          = "https://api.anthropic.com/v1/"
      name              = "<Model>"
      api-key-secret-id = "https://<Vault>.vault.azure.net/secrets/<ModelApiKeySecret>"
    }
    # Lets a client that retries follow a conversion past 3 min 30 s, and ask stateless clients their questions
    request-state-key-secret-id = "https://<Vault>.vault.azure.net/secrets/<RequestStateKeySecret>"
  }

  # name                    = "gatling-ai-server"
  # key-vault-authorization = "rbac"
  # container = {
  #   image  = "gatlingcorp/gatling-ai-server:<Version>"
  #   cpu    = 1.0
  #   memory = "2Gi"
  #   # The server's optional settings
  #   # Reference: https://docs.gatling.io/ai/server/configuration/
  #   environment = {
  #     QUARKUS_LOG_CONSOLE_JSON_ENABLED = "true"
  #   }
  # }
  # tags = {}
}

output "url" {
  value = module.ai-server.url
}
