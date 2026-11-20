# Working in this repository

The Terraform module `gatling/ai-server/azure`: it deploys Gatling AI Server, the MCP server that converts JMeter test
plans into Gatling simulations, on Azure Container Apps. The module is at the root, its example in `example/`, and a
JMeter plan to try a first conversion with in `samples/`. It follows
[terraform-azure-control-plane](https://github.com/gatling/terraform-azure-control-plane).

## Design

The design is recorded in the vault task
[Deploy gatling-ai-server on Azure with a Terraform module (2026-11-19)](https://github.com/gatling/gatling-agent-vault/blob/main/Tasks/2026/11/Deploy%20gatling-ai-server%20on%20Azure%20with%20a%20Terraform%20module%20%282026-11-19%29.md)
of `gatling/gatling-agent-vault`, and its journal. The server's settings are listed in the
[configuration reference](https://docs.gatling.io/ai/server/configuration/) and in `gatling-agent-poc`'s
`gatling-mcp-quarkus/application/gatling-ai-server/src/main/docker/README.md`: check a setting's name there before
using it.

## Check a change

From the repository root:

```bash
terraform fmt -check -recursive
terraform init -backend=false && terraform validate
(cd example && terraform init -backend=false && terraform validate)
rm -rf .terraform .terraform.lock.hcl example/.terraform example/.terraform.lock.hcl
```

The Build workflow runs the same checks on every pull request to `main`, as the check `build` that the organization's
ruleset requires. `example/` calls the module with `source = "../"`; the README shows the registry source.

## Conventions

- Inputs and outputs are kebab-case, as in the control plane's modules.
- Commit subjects are conventional, `type: summary` with no scope (`feat: ...`, `fix: ...`, `chore: ...`).
- Each user-visible change adds one `- ` bullet to `CHANGELOG.md` in the same pull request. `CHANGELOG.md` holds the
  unreleased changes only, `No changes` when there are none: it becomes the next release's notes.
- A change to an input or an output updates `variables.tf` or `outputs.tf`, the README's tables and the example.
- Pull request bodies use the template of `gatling-agent-poc`'s `pr` skill: the vault task line (`Closes:` or `Task:`,
  a link to the task's note), then Merge Danger, TL;DR, Why, Sketch and Evidence.
- Dependabot's pull requests are squashed and merged by the `Auto Merge` workflow once their `Build` passes.
- `main` requires signed commits: the `Release` workflow makes its commits through GitHub's API, which signs them
  (`.github/scripts/commit-via-api.sh`), never with `git push`.
- Keep the module to the minimum that works: no input, resource or provider without a user's need.

## Release

Releases are made by hand: run the Release workflow on `main` from the Actions tab, with a bump (`patch`, `minor`,
`major`, or one of their `-milestone` forms). It tags `v<version>`, creates the GitHub release with `CHANGELOG.md` as
its notes and resets `CHANGELOG.md` to `No changes` on `main`; a milestone is only tagged. Versions are semver, and the
first release is `0.1.0`: run it with the bump `minor`, since a `patch` with no earlier tag gives `0.0.1`, the control
plane's first tag.

## Invariants

A change must keep these true:

1. One replica: `min_replicas = max_replicas = 1` and `revision_mode = "Single"`. The server keeps its conversions,
   uploads and downloads in memory; a second replica would share none of them.
2. `GATLING_SERVER_SYNC_TIMEOUT=PT3M30S` and `GATLING_MCP_CONTINUE_ON_RETRY=true` are always set, and
   `container.environment` cannot override them, because Container Apps ends every HTTP request at 240 seconds.
3. Secrets come only from Key Vault: the model API key and the request state key are Key Vault references read through
   the user-assigned identity, never values in Terraform or in `container.environment`.
4. The public base URL equals the app's FQDN: `GATLING_SERVER_PUBLIC_BASE_URL` is
   `https://<name>.<environment default_domain>`, which a postcondition checks against `ingress[0].fqdn`.
5. The data is ephemeral: no volume and no storage account, and the README says the server's data resets at each
   restart.
