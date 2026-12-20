# Local AI engineering handoff

## What this project is

Passing the AI Baton is an engineering playbook for local and cloud AI tools.
It supplies rules, tasks, handoffs, scripts and review gates. Projects receive the
shared rules through the playbook installer and sync procedure. Git branches,
pull requests and .ai/HANDOFF.md carry work between tools.

Claude Code writes tasks and acceptance tests. Codex reviews risky designs and
acceptance criteria. Aider drives a local LM Studio model for small, low-risk
implementations. Antigravity refines the changes. An independent tool reviews the
implementation, Docker supplies repeatable execution, and the owner approves work.
Use [the current tool roles](tool-roles.md) as the authority for assignments.

This change adds an optional way to choose and evaluate local models on ordinary
laptops. It supports the existing engineering process. Model estimates and scores
do not change file allowlists, sensitive-code restrictions or review requirements.

## What was implemented

| File or directory | Purpose |
|---|---|
| scripts/detect-hardware.ps1 | Inspect system RAM, CPU threads and available GPU-memory sources. Accept explicit capacity overrides. |
| profiles/local.json | Initial shared-memory and 4, 6, 8 and 12 GiB GPU profiles. |
| scripts/select-local-model.ps1 | Choose an eligible installed LM Studio model by role, capacity and optional local-v1 results. Reject Sensitive routing. |
| scripts/configure-aider.ps1 | Preview or update the plain LM Studio model line in an Aider configuration. |
| scripts/benchmark-model.ps1 | Run 30 synthetic short-answer checks with one retry through the loopback API. |
| benchmarks/local-v1.json | Versioned short-answer cases for the engineering stack and workflow rules. |
| scripts/measure-local-work.ps1 | Calculate accepted tasks per hour including review, rework and rejected work. |
| scripts/get-llmfit-plan.ps1 | Import llmfit hardware and coding recommendations. Keep shared RAM out of the dedicated VRAM budget. |
| scripts/run-aider-benchmark.ps1 | Build and run the upstream polyglot harness in Docker, select exercise subsets and print upstream statistics. |
| scripts/tests/local-models.ps1 | Check profile boundaries, selection, configuration previews and scoring. |
| scripts/tests/external-benchmarks.ps1 | Check llmfit imports and Docker command construction. |
| templates/TASK.md and templates/HANDOFF.md | Record task size, risk, context, model and reviewer outcomes. |

The Aider image build normalizes shell scripts to LF for Windows checkouts.
The runner streams Python output and permits a fixed keyword subset. Existing
CI includes the new adapter checks. The original 14B Aider template remains available.

Use [local model selection](local-model-strategy.md) and [external tools](external-benchmarks.md)
for command details. llmfit catalogue names can differ from installed LM Studio
keys. Catalogue recommendations do not automatically select or download weights.
Aider's YAML statistics cannot be passed as a local-v1 selector report.

## Related setup work

Five official Ollama-library models were downloaded and linked into LM Studio on
the first Windows laptop. They were Gemma 3 1B, Qwen3 4B, Qwen2.5 Coder 3B,
Granite 4 Micro 3B and Phi-4 Mini 3.8B. Each passed a basic load check.
Model files and machine settings are not stored in this repository.

The separate [ollama-lmstudio-link repository](https://github.com/phablet4-coder/ollama-lmstudio-link)
contains the reusable PowerShell linker and instructions. It verifies GGUF size,
header and SHA-256, supports previews and JSON output, and preserves conflicts.
It creates hard links without duplicating weights on the same NTFS volume.
The upstream bridge examined during setup deleted the destination model directory.
That destructive behavior was excluded from the replacement. Access to the private
linker repository requires the owner's GitHub credentials.

## Completed validation and findings

The first laptop reported Intel UHD shared graphics, 31.78 GiB RAM and 12 logical
processors. It did not confirm a dedicated 4 GiB GPU. Dedicated GPU tiers were
checked with synthetic profiles. Linux and macOS detection still need live checks.

The 30 exact-answer local-v1 checks at 4096 context gave Qwen2.5 Coder 3B 10 first
passes and 11 after retry in 39.1 seconds. Granite gave 12 and 13 in 43.8 seconds.
The optional report selected Granite. This measured short-answer compliance,
not whether a model could deliver a feature.

| Coding run | First attempt | After retries | Average seconds per exercise |
|---|---|---|---|
| Qwen2.5 Coder 3B at 4096 | 0/3 | 0/3 | 193.3 |
| Qwen2.5 Coder 3B at 8192 | 0/3 | 0/3 | 274.1 |
| Granite 4 Micro 3B at 8192 | 0/3 | 0/3 | 823.5 |
| Phi-4 Mini 3.8B at 8192 | 0/3 | 0/3 | 1383.4 |

These coding runs used Connect, Bowling and Book Store from Aider's polyglot set,
Q4_K_M weights, whole-file edits, one benchmark worker and two test-feedback
attempts. Automatic lint repair and summarization added calls. Long failure reports
exceeded context for Qwen and Phi even at 8K. Granite avoided context exhaustion
but had an expensive repair cycle. Phi attempted to edit a test file. The harness
restores original tests before each execution, and final hashes matched all nine
original test files. An independent original-test check also rejected Phi's Book
Store source. No passing score depended on modified tests.

Qwen's completed 8K container hung during shutdown and was stopped after all
results were saved. Granite printed background-summarizer shutdown warnings.
The first 4K run with CRLF test launchers was excluded and rerun after the image fix.
Raw transcripts remain in the scratch checkout. Aggregate reports are committed
in [the 4K report](../benchmarks/windows-qwen-3b-smoke.md) and
[the 8K comparison](../benchmarks/windows-8k-comparison.md).

The full Docker regression suite completed with 154 passes and zero failures,
including the previously interrupted worktree scanner and HTTP probe fixtures.
Model selection, adapter and review-workflow checks passed. The security gate and
CI passed with seven nonblocking findings in unchanged files. llmfit 1.1.26 was
checked live after verifying the release checksum. The final documentation update
does not add another benchmark or test run, as requested by the owner.

## Limits and next-laptop handoff

The profiles estimate fit. They do not predict measured speed or implement a
production scheduler. They do not assess free memory, thermal throttling or all
model cache architectures. The selector uses installed metadata and name-based
coding preferences. Human risk classification remains necessary.

No tested model completed one of these three coding exercises. The sample is small
and cannot establish general rankings, cloud-cost savings or production autonomy.
The work supports using small models for bounded tasks with external validation.
It also shows why a coding benchmark and review-time accounting matter.

On the next laptop, clone this repository and use its current machine setup
procedure. Install PowerShell 7, Git, GitHub CLI and the AI tools needed for the
chosen workflow. Install Docker only for the parts that require containers.
Install LM Studio and the appropriate runtime, then move or download the weights.
Do not copy Windows hard links to another volume as a substitute for the weights.
Recreate links locally when sharing an Ollama store. Reinstall llmfit on the new
machine rather than copying the old machine's hardware report.

Follow [the LM Studio performance guide](lm-studio-performance.md) for initial
settings. Use the new machine's capacities when choosing a model. Keep these old
reports as historical evidence. No benchmark is required merely to read this
handoff or complete the documentation migration.
