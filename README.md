# terraform-azure-ai-server

Terraform module to deploy [Gatling AI Server](https://docs.gatling.io/ai/server/) on Azure Container Apps: the MCP
server that converts JMeter test plans into Gatling simulations for the AI assistants your users already work in
(Claude Code, VS Code, Cursor, and others). Users sign in with their Gatling Enterprise account.

![Your users' AI assistant reaches Gatling AI Server through the HTTPS ingress of an Azure Container Apps environment in your resource group, where the server runs as one container app with no volume and tool calls wait at most 3 minutes, under the 240 s request limit; it reads its secrets from your Azure Key Vault through a user-assigned managed identity, sends code snippets to your model endpoint and validates tokens against Gatling's sign-in service, where users sign in from their browser](https://github.com/gatling/terraform-azure-ai-server/raw/main/docs/architecture.png)

## Features

- Deploys Gatling AI Server as an Azure Container App, with one replica, on the app's own HTTPS address
- Sets the server's public URL to that address
- Reads the model API key and the request state key from Azure Key Vault through a user-assigned identity
- Passes any other server setting as an environment variable
- Pulls the image from a private registry: an Azure Container Registry through the identity, or any other registry
  with a password from Key Vault

## Prerequisites

- Terraform `>= 1.5` and the Azure CLI, signed in to your subscription
- The `Microsoft.App` and `Microsoft.ManagedIdentity` resource providers registered in your subscription: azurerm 5,
  which `>= 4.0` resolves to, registers none by default. Registering one needs its `register/action` permission, which
  Contributor and Owner include. `Microsoft.KeyVault` is registered already, since your vault exists, and
  `Microsoft.Authorization` is registered by default:

  ```console
  az provider register --namespace Microsoft.App --wait
  az provider register --namespace Microsoft.ManagedIdentity --wait
  ```

  Check that each prints `Registered`:

  ```console
  az provider show --namespace Microsoft.App --query registrationState --output tsv
  az provider show --namespace Microsoft.ManagedIdentity --query registrationState --output tsv
  ```

- An existing resource group
- An existing Azure Key Vault, and the right to write its secrets and grant access to it. When the vault uses Azure
  RBAC, the default of new vaults: the Key Vault Secrets Officer role on it, which Owner does not include, and the
  right to create role assignments on it (Owner, User Access Administrator or Role Based Access Control
  Administrator). When it uses access policies: the secret Set permission and the right to change its access policies
- An API key for an OpenAI-compatible model endpoint: Anthropic, OpenAI, Azure OpenAI, or a gateway of your own
- A Gatling Enterprise account for each user

> [!IMPORTANT]
> This module does **not** create the resource group, the Key Vault or its secrets. These must be provided as inputs.

## Install

1. Store the model API key and a request state key, 32 random bytes in base64, in your Key Vault:

   ```console
   az keyvault secret set --vault-name <Vault> --name gatling-ai-model-api-key --value "<ApiKey>"
   az keyvault secret set --vault-name <Vault> --name gatling-ai-request-state-key --value "$(openssl rand -base64 32)"
   ```

2. Call the module, as in the [example](example/):

   ```hcl
   provider "azurerm" {
     features {}
     subscription_id = "<SubscriptionUUID>"
   }

   module "ai_server" {
     source              = "gatling/ai-server/azure"
     version             = "~> 0.1"
     resource_group_name = "<ResourceGroup>"
     location            = "<Region>"
     key_vault_id        = "/subscriptions/<SubscriptionUUID>/resourceGroups/<ResourceGroup>/providers/Microsoft.KeyVault/vaults/<Vault>"

     server = {
       model = {
         base_url          = "https://api.anthropic.com/v1/"
         name              = "<Model>"
         api_key_secret_id = "https://<Vault>.vault.azure.net/secrets/gatling-ai-model-api-key"
       }
       request_state_key_secret_id = "https://<Vault>.vault.azure.net/secrets/gatling-ai-request-state-key"
     }

     container = {
       image = "gatlingcorp/gatling-ai-server:<Version>"
     }
   }

   output "url" {
     value = module.ai_server.url
   }
   ```

3. Deploy it:

   ```console
   terraform init
   terraform apply
   ```

4. Check that the server is ready, then that the MCP endpoint asks for authentication with a `401 Unauthorized`:

   ```console
   curl -fsS "$(terraform output -raw url)/q/health/ready"
   curl -i "$(terraform output -raw url)/mcp"
   ```

5. Connect your AI assistant to `<url>/mcp`, as [Connect your AI assistant](https://docs.gatling.io/ai/server/connect/)
   describes, for example with Claude Code:

   ```console
   claude mcp add --transport http --scope user gatling-ai "$(terraform output -raw url)/mcp"
   ```

   Then try a first conversion with the sample plan of this repository: "Convert samples/EcommApp.zip to a Gatling
   simulation."

> [!WARNING]
> Pin `container.image` to a release version in production, and upgrade on purpose. The `latest` tag, the default,
> points to the version Gatling published last.

Azure can take a few minutes to apply a new role assignment. The module waits 60 seconds after granting the Key Vault
Secrets User role, or the AcrPull role on a registry; if the first `terraform apply` still fails because the identity
cannot read a secret or pull the image, run it again.

## Private registry

Without `container.registry`, the app pulls `container.image` anonymously. With it, in the module's call, the app signs
in to the registry the image is in.

From an Azure Container Registry, the app pulls through the identity, which the module grants the AcrPull role on the
registry:

```hcl
container = {
  image = "<Registry>.azurecr.io/gatling-ai-server:<Version>"
  registry = {
    server = "<Registry>.azurecr.io"
    id     = "/subscriptions/<SubscriptionUUID>/resourceGroups/<ResourceGroup>/providers/Microsoft.ContainerRegistry/registries/<Registry>"
  }
}
```

Granting the role needs the right to create role assignments on the registry (Owner, User Access Administrator or Role
Based Access Control Administrator). For the identity to pull, the registry must accept ARM audience tokens, as it does
by default: `az acr config authentication-as-arm show -r <Registry>` must show the status `enabled`.

A registry in the RBAC Registry + ABAC Repository Permissions mode does not honor AcrPull: the identity needs the
Container Registry Repository Reader role instead. The module cannot tell the modes apart, since azurerm's
`azurerm_container_registry` data source does not expose a registry's mode, so it grants AcrPull. For such a registry,
which `az acr show --name <Registry> --query roleAssignmentMode --output tsv` shows as `AbacRepositoryPermissions`:

1. Run `terraform apply`. It creates the identity, `<name>-identity` (`gatling-ai-server-identity` by default), then
   fails, since the app cannot pull the image.
2. Grant the identity the Container Registry Repository Reader role on the registry, with `<PrincipalId>` the ID the
   first command prints and `<RegistryId>` the registry's resource ID, `container.registry.id`:

   ```console
   az identity show --name gatling-ai-server-identity --resource-group <ResourceGroup> --query principalId --output tsv
   az role assignment create --role "Container Registry Repository Reader" --scope <RegistryId> \
     --assignee-object-id <PrincipalId> --assignee-principal-type ServicePrincipal
   ```

3. Run `terraform apply` again. Azure can take a few minutes to apply the role; if the app still cannot pull the image,
   run it again.

From any other registry, the app pulls with a username and a password, which it reads from your Key Vault through the
identity:

```console
az keyvault secret set --vault-name <Vault> --name gatling-ai-registry-password --value "<Password>"
```

```hcl
container = {
  image = "<RegistryHost>/gatling-ai-server:<Version>"
  registry = {
    server             = "<RegistryHost>"
    username           = "<Username>"
    password_secret_id = "https://<Vault>.vault.azure.net/secrets/gatling-ai-registry-password"
  }
}
```

## Inputs

| Name                                 | Description                                                                                                                                                                             | Default                                |
|--------------------------------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|----------------------------------------|
| `name`                               | Name of the container app, which starts its URL. The environment (`<name>-env`) and the identity (`<name>-identity`) are named after it.                                                 | `gatling-ai-server`                    |
| `resource_group_name`                | Resource group name.                                                                                                                                                                    | required                               |
| `location`                           | Azure region.                                                                                                                                                                           | required                               |
| `key_vault_id`                       | Resource ID of the Key Vault that holds the server's secrets.                                                                                                                           | required                               |
| `key_vault_authorization`            | Permission model of the Key Vault: `rbac` grants the identity the Key Vault Secrets User role on the vault, `access-policy` adds an access policy that lets it get secrets. It must match the vault's: `az keyvault show --name <Vault> --query properties.enableRbacAuthorization` prints `true` for `rbac`. | `rbac`                                 |
| `container.image`                    | The server's image.                                                                                                                                                                     | `gatlingcorp/gatling-ai-server:latest` |
| `container.cpu`, `container.memory`  | vCPU and memory, a Consumption pair whose memory is twice the CPU, from `0.25` and `0.5Gi` to `2` and `4Gi`. The JVM's heap may grow to 75% of the memory.                              | `1.0`, `2Gi`                           |
| `container.environment`              | The server's other settings, as environment variables: the [configuration reference](https://docs.gatling.io/ai/server/configuration/) lists them. It cannot set the variables the module sets, under any profile, nor pass them as `-D` system properties. | `{}`                                   |
| `container.registry`                 | The private registry to pull `container.image` from, as in [Private registry](#private-registry). Without it, the image is pulled anonymously.                                          | `null`                                 |
| `container.registry.server`          | The registry's host, such as `myregistry.azurecr.io`, with no scheme and no path.                                                                                                       | required                               |
| `container.registry.id`              | Resource ID of an Azure Container Registry: the module grants the identity the AcrPull role on it, and the app pulls through the identity. Set it alone, or `username` and `password_secret_id`. | `null`                                 |
| `container.registry.username`, `container.registry.password_secret_id` | Any other registry: the username, and the Key Vault secret ID of its password, in the `key_vault_id` vault, which the app reads through the identity. | `null`                                 |
| `server.model.base_url`              | The root of the OpenAI-compatible model endpoint, HTTPS.                                                                                                                                | required                               |
| `server.model.name`                  | The model's name at the provider.                                                                                                                                                       | required                               |
| `server.model.api_key_secret_id`     | Key Vault secret ID of the model API key.                                                                                                                                               | required                               |
| `server.request_state_key_secret_id` | Key Vault secret ID of the request state key, 32 random bytes or more in base64. Without it, conversions are not handed back past 3 minutes, and stateless clients are asked no question. | `null`                                 |
| `tags`                               | Tags of the container app, its environment and its identity.                                                                                                                            | `{}`                                   |

The module sets these server settings itself: `GATLING_SERVER_PUBLIC_BASE_URL` (the app's HTTPS address),
`GATLING_MODEL_ENDPOINT_BASE_URL`, `GATLING_MODEL_ENDPOINT_MODEL`, `GATLING_MODEL_ENDPOINT_API_KEY` and
`GATLING_MCP_REQUEST_STATE_KEY` (from Key Vault), `GATLING_SERVER_SYNC_TIMEOUT=PT3M` and
`GATLING_MCP_CONTINUE_ON_RETRY=true`.

## Outputs

| Name               | Description                                                                                  |
|--------------------|----------------------------------------------------------------------------------------------|
| `url`              | The server's HTTPS URL, its `GATLING_SERVER_PUBLIC_BASE_URL`. MCP clients connect to `<url>/mcp`. |
| `container_app_id` | Resource ID of the container app.                                                            |

## Conversions longer than 3 minutes

Azure Container Apps ends every HTTP request at
[240 seconds](https://learn.microsoft.com/en-us/azure/container-apps/ingress-overview). The module therefore sets
`GATLING_SERVER_SYNC_TIMEOUT=PT3M` and `GATLING_MCP_CONTINUE_ON_RETRY=true`: a tool call waits 3 minutes for its
conversion, 60 seconds under that limit as the server asks of any proxy, and a conversion still running then is handed
back to a client on a stateless MCP session, which follows it by retrying. This needs the request state key.

On Azure Container Apps, a conversion that runs past 3 minutes is canceled for a client that cannot retry.
If you need longer conversions, use the Helm chart on AKS.

## One replica

The server keeps its conversions, uploads and download links in memory, so the module runs exactly one replica, in
single revision mode. When a change creates a new revision (a new image, setting, CPU or memory), Container Apps keeps
the old replica until the new one is ready: for a few seconds, two replicas run and requests are split between them,
and a request that reaches the replica that does not hold its conversion, upload or download fails. Apply such changes
when nobody converts. Azure may also run an extra replica for a short time during
[platform maintenance](https://learn.microsoft.com/en-us/azure/container-apps/scale-app).

## Data

The server keeps nothing across a restart: the module mounts no storage. A restart, a new revision or a secret rotation
loses the conversions in progress, the uploads and the download links, which the server keeps in memory. It also
resets the day's model token count, so the model token quota starts over.

## Secrets

With a secret ID without a version, as above, Container Apps reads a new version of the secret within 30 minutes and
restarts the server, which resets its data. A secret ID with a version pins that version.

## Logs

The environment keeps no logs: stream the server's log with the Azure CLI.

```console
az containerapp logs show --name gatling-ai-server --resource-group <ResourceGroup> --follow
```

## Uninstall

```console
terraform destroy
```

The secrets stay in your Key Vault.

## Requirements

| Name                                                                  | Version |
|-----------------------------------------------------------------------|---------|
| [terraform](https://www.terraform.io/)                                | >= 1.5  |
| [azurerm](https://registry.terraform.io/providers/hashicorp/azurerm/) | >= 4.0  |
| [time](https://registry.terraform.io/providers/hashicorp/time/)       | >= 0.9  |

## Providers

| Name                                                                  |
|-----------------------------------------------------------------------|
| [azurerm](https://registry.terraform.io/providers/hashicorp/azurerm/) |
| [time](https://registry.terraform.io/providers/hashicorp/time/)       |

## Resources

| Name                                | Type     |
|-------------------------------------|----------|
| `azurerm_container_app_environment` | resource |
| `azurerm_container_app`             | resource |
| `azurerm_user_assigned_identity`    | resource |
| `azurerm_role_assignment`           | resource |
| `azurerm_key_vault_access_policy`   | resource |
| `time_sleep`                        | resource |

## Documentation

- [Gatling AI Server](https://docs.gatling.io/ai/server/)
- [Configuration](https://docs.gatling.io/ai/server/configuration/)
- [Connect your AI assistant](https://docs.gatling.io/ai/server/connect/)

## License

Apache 2.0 — see [LICENSE](LICENSE) for details.
