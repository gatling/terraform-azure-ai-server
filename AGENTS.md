# Working in this repository

The Terraform module `gatling/ai-server/azure`: it deploys Gatling AI Server, the MCP server that converts JMeter test
plans into Gatling simulations, on Azure Container Apps. The module is at the root, its example in `example/`, and a
JMeter plan to try a first conversion with in `samples/`. It follows
[terraform-azure-control-plane](https://github.com/gatling/terraform-azure-control-plane).

## Settings

The server's settings are listed in the [configuration reference](https://docs.gatling.io/ai/server/configuration/): check a setting's name there before using it.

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

- Inputs, outputs and the attributes of object inputs are snake_case, as Terraform's style guide names them.
- Commit subjects are conventional, `type: summary` with no scope (`feat: ...`, `fix: ...`, `chore: ...`).
- Each user-visible change adds one `- ` bullet to `CHANGELOG.md` in the same pull request. `CHANGELOG.md` holds the
  unreleased changes only, `No changes` when there are none: it becomes the next release's notes.
- A change to an input or an output updates `variables.tf` or `outputs.tf`, the README's tables and the example.
- Pull request bodies hold the sections Merge Danger, TL;DR, Why, Sketch and Evidence, in that order.
- Dependabot's pull requests are squashed and merged by the `Auto Merge` workflow once their `Build` passes.
- `main` requires signed commits: the `Release` workflow makes its commits through GitHub's API, which signs them
  (`.github/scripts/commit-via-api.sh`), never with `git push`.
- Keep the module to the minimum that works: no input, resource or provider without a user's need.

## Release

Releases are made by hand: run the Release workflow on `main` from the Actions tab, with a bump (`patch`, `minor`,
`major`, or one of their `-milestone` forms). It tags `v<version>`, creates the GitHub release with `CHANGELOG.md` as
its notes and resets `CHANGELOG.md` to `No changes` on `main`; a milestone is only tagged. Versions are semver, and the
first release is `0.1.0`: run it with the bump `minor`, since a `patch` with no earlier tag gives `0.0.1`, the control
plane's first tag. The first time, once `v0.1.0` exists, a person publishes the module on the Terraform Registry by
hand, as its [publishing page](https://developer.hashicorp.com/terraform/registry/modules/publish) says (Upload, sign
in with GitHub, select this repository, Publish Module). The same page says that the first publish registers a webhook
on the repository, which publishes each later `v<version>` tag on the Registry, usually in less than a minute; the
repository can lack that webhook, so check, after each release, that the Registry lists the new version:

```bash
curl -fsS https://registry.terraform.io/v1/modules/gatling/ai-server/azure/versions
```

When it does not, a few minutes after the tag, a Registry owner signs in to the Registry with GitHub, opens the
module's page and clicks Resync Module under Manage Module. HashiCorp's publishing page asks for a resync only then,
since a resync syncs every version of the module again.

## Invariants

A change must keep these true:

1. One replica: `min_replicas = max_replicas = 1` and `revision_mode = "Single"`. The server keeps its conversions,
   uploads and downloads in memory; a second replica would share none of them.
2. `GATLING_SERVER_SYNC_TIMEOUT=PT3M` and `GATLING_MCP_CONTINUE_ON_RETRY=true` are always set, and
   `container.environment` cannot override them, because Container Apps ends every HTTP request at 240 seconds.
3. Secrets come only from Key Vault: the model API key, the request state key and a registry's password are Key Vault
   references read through the user-assigned identity, never values in Terraform or in `container.environment`.
4. The public base URL equals the app's FQDN: `GATLING_SERVER_PUBLIC_BASE_URL` is
   `https://<name>.<environment default_domain>`, which a postcondition checks against `ingress[0].fqdn`.
5. The data is ephemeral: no volume and no storage account, and the README says the server's data resets at each
   restart.
