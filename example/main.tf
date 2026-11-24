provider "azurerm" {
  features {}
  subscription_id = "<SubscriptionUUID>"
}

# Deploy Gatling AI Server on Azure Container Apps
# Reference: https://docs.gatling.io/ai/server/
module "ai_server" {
  # From the Terraform Registry: source = "gatling/ai-server/azure", with the module's version
  source              = "../"
  resource_group_name = "<ResourceGroup>"
  location            = "<Region>"
  key_vault_id        = "/subscriptions/<SubscriptionUUID>/resourceGroups/<ResourceGroup>/providers/Microsoft.KeyVault/vaults/<Vault>"

  server = {
    # Any OpenAI-compatible endpoint: Anthropic, OpenAI, Azure OpenAI, a gateway of your own
    model = {
      base_url          = "https://api.anthropic.com/v1/"
      name              = "<Model>"
      api_key_secret_id = "https://<Vault>.vault.azure.net/secrets/<ModelApiKeySecret>"
    }
    # Lets a client that retries follow a conversion past 3 min, and ask stateless clients their questions
    request_state_key_secret_id = "https://<Vault>.vault.azure.net/secrets/<RequestStateKeySecret>"
  }

  # name                    = "gatling-ai-server"
  # key_vault_authorization = "rbac"
  # container = {
  #   # From the registry below; without one, "gatlingcorp/gatling-ai-server:<Version>"
  #   image  = "<Registry>.azurecr.io/gatling-ai-server:<Version>"
  #   cpu    = 1.0
  #   memory = "2Gi"
  #   # The server's optional settings
  #   # Reference: https://docs.gatling.io/ai/server/configuration/
  #   environment = {
  #     QUARKUS_LOG_CONSOLE_JSON_ENABLED = "true"
  #   }
  #   # A private registry for the image: an Azure Container Registry, pulled through the module's identity
  #   registry = {
  #     server = "<Registry>.azurecr.io"
  #     id     = "/subscriptions/<SubscriptionUUID>/resourceGroups/<ResourceGroup>/providers/Microsoft.ContainerRegistry/registries/<Registry>"
  #     # Or any other registry, its host in server and in image, and in place of id: its username, and its password
  #     # in the Key Vault
  #     # username           = "<Username>"
  #     # password_secret_id = "https://<Vault>.vault.azure.net/secrets/<RegistryPasswordSecret>"
  #   }
  # }
  # tags = {}
}

output "url" {
  value = module.ai_server.url
}
