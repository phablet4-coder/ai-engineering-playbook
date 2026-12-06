# MCP servers for a project

Each project chooses the MCP servers it needs. The `.mcp.json` file of the project records the choice. This file is in the repository, so every machine and every Claude Code session in that folder gets the same tools. `scripts/add-mcp.ps1` writes it. Nothing here needs real Python or PHP on the host.

Pick the servers during project setup (`checklists/project-setup.md`, question 4), or later. Run these commands from any folder:

```powershell
pwsh ~/github/ai-playbook/scripts/add-mcp.ps1 -List                                            # what is available
pwsh ~/github/ai-playbook/scripts/add-mcp.ps1 -Target ~/github/<project> -Bundle infrastructure  # the whole bundle
pwsh ~/github/ai-playbook/scripts/add-mcp.ps1 -Target ~/github/<project> -Servers microsoft-learn,azure-pricing
pwsh ~/github/ai-playbook/scripts/add-mcp.ps1 -Target ~/github/<project> -Remove aws-knowledge
```

When Claude Code first opens the project after a change to `.mcp.json`, it asks you to approve the servers of the project. In Claude Code, `/mcp` shows which servers connected.

## The servers

| Name | What it gives | Runs as | Sign-in | Bundle |
|---|---|---|---|---|
| `microsoft-learn` | Microsoft Learn docs and official code samples (Azure, .NET, M365, Windows, Intune, Entra) | Remote, HTTP: `https://learn.microsoft.com/api/mcp` | None | infrastructure |
| `aws-knowledge` | AWS docs, API references, CDK and CloudFormation guides, Well-Architected, What's New, regional availability | Remote, HTTP: `https://knowledge-mcp.global.api.aws` (rate-limited) | None | infrastructure |
| `azure-pricing` | Azure retail prices: SKU, service, region, consumption, reservation, savings plan | Official Azure MCP Server, `pricing` namespace only, read-only, through `npx` | None for prices | infrastructure |
| `docker` | The Docker MCP Toolkit gateway: the servers you enabled in Docker Desktop | Containers, connected one time for each machine | Per server | infrastructure (a check, not a file entry) |
| `aws-pricing` | AWS Price List API: EC2, RDS, S3 and the rest; estimates from Terraform or CDK | Docker MCP catalog server `aws-pricing` through the gateway | AWS credentials, `pricing:*` | Pick only. Not yet tested |

Check on 2026-12-03, on Windows: `microsoft-learn` and `aws-knowledge` answered `initialize` and `tools/list` with no sign-in. `azure-pricing` (Azure MCP Server 4.0.0-beta.13) returned live prices for `Standard_D2s_v5` in `eastus` with no Azure sign-in. The check did not run `aws-pricing`: it needs AWS credentials, and Docker was not on at that time.

### Why each one is set up the way it is
- **`azure-pricing`** starts the full Azure MCP Server with `--namespace pricing --read-only`. If you load every namespace, this adds about 55 tools to every prompt. The pricing namespace still adds three tools (`group_list`, `group_resource_list`, `subscription_list`). These tools need an Azure sign-in, and without one they fail with no harm. It runs through `pwsh -NoProfile -Command npx ...`, so the committed `.mcp.json` works on Windows, macOS and Linux. (Claude Code on Windows cannot start `npx` directly.)
- **`docker`**: you connect the gateway one time for each machine, not for each project: `docker mcp client connect claude-code --global` (`decisions/tool-roles.md`). The script only checks that the `docker mcp` command exists. You select the servers that the gateway serves in Docker Desktop, MCP Toolkit.
- **`aws-pricing`** runs only the `aws-pricing` server through the gateway (`docker mcp gateway run --servers aws-pricing`). Never put the credentials in the repo, `.mcp.json` or `.env`. Give it read-only credentials (an IAM user or role with `pricing:*` only) in Docker Desktop, MCP Toolkit, AWS Pricing, Configuration.

### Considered and left out
- **The full Azure MCP Server** (Storage, Cosmos DB, AKS, Resource Graph and the rest): it changes real resources and needs a sign-in. When a task needs it, add it by hand to that project only. Use `--read-only`, unless the purpose is to write.
- **`msftnadavbh/AzurePricingMCP`** (the community server that `charris-msft` started): its extras are SKU discovery with fuzzy names, part-day usage math, RI break-even, egress, and Spot (Spot needs a sign-in). It is a personal repo, not an official Microsoft server. It has no published image, so it needs a local `docker build`. Its core overlaps `azure-pricing`. If the estimates of the official tool continue to need that math, examine it again.
- **The AWS Documentation server** (`mcp/aws-documentation` in the Docker catalog): a local copy of what `aws-knowledge` gives. Use it only for an agent that cannot connect to a remote HTTP server.

## Rules
- Do not ask about customer data, secrets or private code. These servers send your questions to Microsoft or AWS. Ask about services, SKUs and docs.
- The servers add tools, and the tools use context. Give a project only the servers it uses.
- Aider (the local model) does not use them. They are for Claude Code. Antigravity has its own MCP settings.

## Cost estimates: price every meter
No pricing server combines meters as the web pricing calculators do. One question returns one meter. An estimate for "a Windows VM with 256 GB of disk and 1 TB out" is four lookups, not one:

1. Compute: the exact SKU and region. On Azure, the Windows meter is separate from the Linux meter, and it costs more. Check which meter the result is.
2. The OS or software licence, if the SKU does not include it (Windows, SQL Server, RHEL).
3. Storage: the disk tier and size (for example, a P15 managed disk). Also snapshots or backup, if you use them.
4. Network: egress per GB after the free amount, and any load balancer, NAT gateway or public IP.

Then:
- Monthly = hourly × 730, unless the workload does not run all day (for example, 8 hours × 22 days = 176 hours).
- Show each line, the region, the currency, the price type (pay-as-you-go, reservation, savings plan, Spot), and the date that you read the prices.
- Say what the estimate does not include (support plan, taxes, discounts from the customer's agreement).
- Treat it as an estimate. Before you give a figure to a customer, check it in the pricing calculator of the vendor.
