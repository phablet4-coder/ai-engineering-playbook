# MCP servers for a project

Each project chooses the MCP servers it needs. The choice lives in the project's `.mcp.json`, which is committed, so every machine and every Claude Code session in that folder gets the same tools. `scripts/add-mcp.ps1` writes it. Nothing here needs real Python or PHP on the host.

Pick at setup (`checklists/project-setup.md`, question 4), or later. From any folder:

```powershell
pwsh ~/github/ai-playbook/scripts/add-mcp.ps1 -List                                            # what is available
pwsh ~/github/ai-playbook/scripts/add-mcp.ps1 -Target ~/github/<project> -Bundle infrastructure  # the whole bundle
pwsh ~/github/ai-playbook/scripts/add-mcp.ps1 -Target ~/github/<project> -Servers microsoft-learn,azure-pricing
pwsh ~/github/ai-playbook/scripts/add-mcp.ps1 -Target ~/github/<project> -Remove aws-knowledge
```

The first time Claude Code opens the project after `.mcp.json` changes, it asks you to approve the project's servers. `/mcp` in Claude Code shows which ones connected.

## The servers

| Name | What it gives | Runs as | Sign-in | Bundle |
|---|---|---|---|---|
| `microsoft-learn` | Microsoft Learn docs and official code samples (Azure, .NET, M365, Windows, Intune, Entra) | Remote, HTTP: `https://learn.microsoft.com/api/mcp` | None | infrastructure |
| `aws-knowledge` | AWS docs, API references, CDK and CloudFormation guides, Well-Architected, What's New, regional availability | Remote, HTTP: `https://knowledge-mcp.global.api.aws` (rate-limited) | None | infrastructure |
| `azure-pricing` | Azure retail prices: SKU, service, region, consumption, reservation, savings plan | Official Azure MCP Server, `pricing` namespace only, read-only, through `npx` | None for prices | infrastructure |
| `docker` | The Docker MCP Toolkit gateway: the servers you enabled in Docker Desktop | Containers, connected once per machine | Per server | infrastructure (a check, not a file entry) |
| `aws-pricing` | AWS Price List API: EC2, RDS, S3 and the rest; estimates from Terraform or CDK | Docker MCP catalog server `aws-pricing` through the gateway | AWS credentials, `pricing:*` | Pick only. Not yet tested |

Checked on 2026-12-03 on Windows: `microsoft-learn` and `aws-knowledge` answered `initialize` and `tools/list` with no sign-in. `azure-pricing` (Azure MCP Server 4.0.0-beta.13) returned live prices for `Standard_D2s_v5` in `eastus` with no Azure sign-in. `aws-pricing` was not run: it needs AWS credentials, and Docker was not running.

### Why each one is set up the way it is
- **`azure-pricing`** starts the full Azure MCP Server with `--namespace pricing --read-only`. Loading every namespace adds about 55 tools to every prompt. The pricing namespace still adds three tools (`group_list`, `group_resource_list`, `subscription_list`), which need an Azure sign-in and fail harmlessly without one. It runs through `pwsh -NoProfile -Command npx ...`, so the committed `.mcp.json` works on Windows, macOS and Linux (Claude Code on Windows cannot start `npx` directly).
- **`docker`**: the gateway is connected once per machine, not per project: `docker mcp client connect claude-code --global` (`decisions/tool-roles.md`). The script only checks that the `docker mcp` command exists. Which servers it serves is set in Docker Desktop, MCP Toolkit.
- **`aws-pricing`** runs only the `aws-pricing` server through the gateway (`docker mcp gateway run --servers aws-pricing`). Give it read-only credentials (an IAM user or role with `pricing:*` only) in Docker Desktop, MCP Toolkit, AWS Pricing, Configuration. Never in the repo, `.mcp.json` or `.env`.

### Considered and left out
- **The full Azure MCP Server** (Storage, Cosmos DB, AKS, Resource Graph and the rest): it changes real resources and needs a sign-in. Add it by hand, per project, when a task needs it, with `--read-only` unless writes are the point.
- **`msftnadavbh/AzurePricingMCP`** (the community server started by `charris-msft`): its extras are SKU discovery with fuzzy names, part-day usage math, RI break-even, egress, and Spot (Spot needs a sign-in). It is a personal repo, not an official Microsoft server. It has no published image, so it needs a local `docker build`. Its core overlaps `azure-pricing`. Revisit it if the official tool's estimates keep needing that math.
- **The AWS Documentation server** (`mcp/aws-documentation` in the Docker catalog): a local copy of what `aws-knowledge` gives. Use it only for an agent that cannot reach a remote HTTP server.

## Rules
- These servers send your questions to Microsoft or AWS. Ask about services, SKUs and docs, never about customer data, secrets or private code.
- The servers add tools, and the tools take context. Give a project only the servers it uses.
- Aider (the local model) does not use them. They are for Claude Code. Antigravity has its own MCP settings.

## Cost estimates: price every meter
No pricing server bundles meters the way the web pricing calculators do. One question returns one meter. An estimate for "a Windows VM with 256 GB of disk and 1 TB out" is four lookups, not one:

1. Compute: the exact SKU and region. On Azure the Windows meter is separate from the Linux one and costs more; check which one the result is.
2. The OS or software licence, if the SKU does not include it (Windows, SQL Server, RHEL).
3. Storage: the disk tier and size (for example, a P15 managed disk), and snapshots or backup if used.
4. Network: egress per GB after the free amount, and any load balancer, NAT gateway or public IP.

Then:
- Monthly = hourly × 730, unless the workload does not run all day (say 8 hours × 22 days = 176 hours).
- Show each line, the region, the currency, the price type (pay-as-you-go, reservation, savings plan, Spot), and the date the prices were read.
- Say what is left out (support plan, taxes, discounts from the customer's agreement).
- Treat it as an estimate. Before a figure goes to a customer, check it in the vendor's pricing calculator.
