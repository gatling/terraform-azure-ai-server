output "url" {
  description = "The server's HTTPS URL, its GATLING_SERVER_PUBLIC_BASE_URL. MCP clients connect to <url>/mcp."
  value       = "https://${azurerm_container_app.gatling_container.ingress[0].fqdn}"
}

output "container_app_id" {
  description = "Resource ID of the container app."
  value       = azurerm_container_app.gatling_container.id
}
