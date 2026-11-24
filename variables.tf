variable "name" {
  description = "Name of the container app, which starts its URL. The environment and the identity are named after it."
  type        = string
  default     = "gatling-ai-server"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,30}[a-z0-9]$", var.name)) && !strcontains(var.name, "--")
    error_message = "The name must be 2 to 32 lowercase letters, digits or hyphens, start with a letter, end with a letter or a digit, and not contain '--'."
  }
}

variable "resource_group_name" {
  description = "Resource group name."
  type        = string

  validation {
    condition     = length(var.resource_group_name) > 0
    error_message = "Resource group must not be empty."
  }
}

variable "location" {
  description = "Azure region of the container app, its environment and its identity."
  type        = string

  validation {
    condition     = length(var.location) > 0
    error_message = "Location must not be empty."
  }
}

variable "key_vault_id" {
  description = "Resource ID of the Key Vault that holds the server's secrets."
  type        = string

  validation {
    condition     = can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.KeyVault/vaults/[^/]+$", var.key_vault_id))
    error_message = "key_vault_id must be a Key Vault resource ID: /subscriptions/<id>/resourceGroups/<group>/providers/Microsoft.KeyVault/vaults/<name>."
  }
}

variable "key_vault_authorization" {
  description = "Permission model of the Key Vault: 'rbac' grants the identity the Key Vault Secrets User role on the vault; 'access-policy' adds an access policy that lets it get secrets."
  type        = string
  default     = "rbac"

  validation {
    condition     = contains(["rbac", "access-policy"], var.key_vault_authorization)
    error_message = "key_vault_authorization must be either 'rbac' or 'access-policy'."
  }
}

variable "container" {
  description = "The server's container: its image, CPU and memory, the server's optional settings as environment variables, and the private registry to pull the image from."
  type = object({
    image       = optional(string, "gatlingcorp/gatling-ai-server:latest")
    cpu         = optional(number, 1.0)
    memory      = optional(string, "2Gi")
    environment = optional(map(string), {})
    registry = optional(object({
      server             = string
      id                 = optional(string)
      username           = optional(string)
      password_secret_id = optional(string)
    }))
  })
  default = {}

  validation {
    condition     = contains([0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2], var.container.cpu) && var.container.memory == "${var.container.cpu * 2}Gi"
    error_message = "container.cpu and container.memory must be a Consumption pair, the memory twice the CPU: 0.25 and 0.5Gi, 0.5 and 1Gi, up to 2 and 4Gi."
  }

  # A profile's variable (_PROD_GATLING_SERVER_SYNC_TIMEOUT, the server runs the prod profile) outranks the plain one.
  validation {
    condition = alltrue([
      for key in keys(var.container.environment) :
      !can(regex("(^|_)GATLING_(SERVER_(PUBLIC_BASE_URL|SYNC_TIMEOUT)|MCP_(CONTINUE_ON_RETRY|REQUEST_STATE_KEY)|MODEL_ENDPOINT_(BASE_URL|MODEL|API_KEY))$", upper(replace(key, "/[^A-Za-z0-9]/", "_"))))
    ])
    error_message = "container.environment must not set a variable the module sets, under any profile: GATLING_SERVER_PUBLIC_BASE_URL, GATLING_SERVER_SYNC_TIMEOUT, GATLING_MCP_CONTINUE_ON_RETRY, GATLING_MCP_REQUEST_STATE_KEY or GATLING_MODEL_ENDPOINT_BASE_URL, _MODEL or _API_KEY."
  }

  # A system property, in JDK_JAVA_OPTIONS or JAVA_TOOL_OPTIONS, outranks an environment variable.
  validation {
    condition = alltrue([
      for value in values(var.container.environment) :
      !can(regex("-D(%[^.]+\\.)?gatling\\.(server\\.(public-base-url|sync-timeout)|mcp\\.(continue-on-retry|request-state-key)|model\\.endpoint\\.(base-url|model|api-key))", value))
    ])
    error_message = "container.environment must not pass a system property for a setting the module sets (-Dgatling.server.sync-timeout, -D%prod.gatling.server.sync-timeout and the like)."
  }

  validation {
    condition     = var.container.registry == null || can(regex("^[^/\\s]+$", var.container.registry.server))
    error_message = "container.registry.server must be the registry's host, such as myregistry.azurecr.io, with no scheme and no path."
  }

  # try() and can() guard the attributes of a null registry: Terraform 1.5 evaluates both sides of || and &&.
  validation {
    condition = var.container.registry == null || try(
      var.container.registry.id != null
      ? var.container.registry.username == null && var.container.registry.password_secret_id == null
      : try(length(var.container.registry.username) > 0, false) && var.container.registry.password_secret_id != null,
      false
    )
    error_message = "container.registry must set either id, or both a non-empty username and password_secret_id."
  }

  validation {
    condition     = try(var.container.registry.id, null) == null || can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.ContainerRegistry/registries/[^/]+$", var.container.registry.id))
    error_message = "container.registry.id must be a container registry resource ID: /subscriptions/<id>/resourceGroups/<group>/providers/Microsoft.ContainerRegistry/registries/<name>."
  }

  validation {
    condition     = try(var.container.registry.password_secret_id, null) == null || can(regex("^https://[^/]+/secrets/[^/]+(/[^/]+)?$", var.container.registry.password_secret_id))
    error_message = "container.registry.password_secret_id must be a Key Vault secret ID: https://<vault>.vault.azure.net/secrets/<name>."
  }
}

variable "server" {
  description = "The server's settings: the model endpoint that ports the plans' code snippets, and the Key Vault secret IDs of its API key and of the request state key."
  type = object({
    model = object({
      base_url          = string
      name              = string
      api_key_secret_id = string
    })
    request_state_key_secret_id = optional(string)
  })

  validation {
    condition     = can(regex("^https?://", var.server.model.base_url))
    error_message = "server.model.base_url must be the endpoint's URL, such as https://api.anthropic.com/v1/."
  }

  validation {
    condition     = length(var.server.model.name) > 0
    error_message = "server.model.name must not be empty."
  }

  validation {
    condition     = can(regex("^https://[^/]+/secrets/[^/]+(/[^/]+)?$", var.server.model.api_key_secret_id))
    error_message = "server.model.api_key_secret_id must be a Key Vault secret ID: https://<vault>.vault.azure.net/secrets/<name>."
  }

  validation {
    condition     = var.server.request_state_key_secret_id == null || can(regex("^https://[^/]+/secrets/[^/]+(/[^/]+)?$", var.server.request_state_key_secret_id))
    error_message = "server.request_state_key_secret_id must be a Key Vault secret ID: https://<vault>.vault.azure.net/secrets/<name>."
  }
}

variable "tags" {
  description = "Tags of the container app, its environment and its identity."
  type        = map(string)
  default     = {}
}
