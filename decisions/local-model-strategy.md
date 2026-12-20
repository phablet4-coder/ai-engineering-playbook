# Choose a local model for a machine

Use this optional procedure from the playbook clone in PowerShell 7.2 or later.
It leaves the 14B Aider template in place. The scripts do not download models.
Use the LM Studio CLI (lms) with an installed model. Run one model at a time.

## 1. Set the task limits

Follow [the tool roles](tool-roles.md). The reviewer assigns the risk. Keep authentication,
money calculations, privacy boundaries and schema design with the designated reviewers.
Give the local model only the permitted files. After two failures on the same issue, stop
and complete the handoff. A benchmark score cannot change these rules.

Use Code for a small isolated implementation. Use Fixtures for synthetic examples,
Summarize for a test failure and Handoff for a draft. Check each claim against test output.
Give each role a separate task. Pass the limits from the task to the selector.

## 2. Inspect the machine

~~~powershell
$hw = ./scripts/detect-hardware.ps1
$hw
$pick = ./scripts/select-local-model.ps1 -Hardware $hw -Task Code -Risk Low -MinimumB 3 -PreferredB 14 -ContextBudget 8192
$pick
~~~

The [profiles](../profiles/local.json) are starting estimates. The last matching row wins.
They allow up to 4B on shared memory, 7B on 4 GiB, 8B on 6 GiB, 14B on 6 GiB with
32 GiB RAM or on 8 GiB, and 16B on 12 GiB. The detector rounds RAM for profile matching.
It allows 0.25 GiB for GPU reporting differences. Below 8 GiB RAM it stops.

Windows uses the display driver and NVIDIA tools. Linux uses NVIDIA tools and DRM.
The detector takes the largest value. It never adds adapter sizes. On macOS and when
it cannot measure VRAM, it uses system memory alone. Integrated adapters can report
reserved or shared memory. Check the result. To correct it, use the verified capacities
with ./scripts/detect-hardware.ps1 -VramGiB 0 -RamGiB 16.

The selector reads lms ls --json. It requires a parameter count in billions, a positive
file size and enough declared context. It reserves 1.5 GiB of VRAM and allows half of
system RAM for weights. EstimatedCpuWeightsGiB describes weights outside that GPU budget.
It cannot predict actual layer placement, free memory, cache size or speed. Close unused
models and verify a load. Use a smaller context or model if memory is tight.

Without a report, Code prefers coder names and then the nearest preferred size.
Other tasks prefer about 3B. Use -Risk Sensitive to reject local routing.
The risk flag is a manual classification. It does not inspect source files.

## 3. Compare two installed models

Start the LM Studio server on loopback. Use the exact installed keys from lms ls.
Use the same context, runtime settings and idle machine for each run. Load a fresh
instance with its model key. Do not unload someone else's instance.

~~~powershell
lms server start
$runs = foreach ($key in 'qwen2.5-coder-3b','granite4-3b') {
    lms load $key --context-length 4096 --identifier $key -y | Out-Host
    if ($LASTEXITCODE) { throw "Load failed for $key" }
    try {
        ./scripts/benchmark-model.ps1 -Model $key
    } finally {
        lms unload $key | Out-Host
    }
}
$runs | Select-Object model,firstPass,passed,total,errors,seconds,completionTokens
$report = Join-Path ([IO.Path]::GetTempPath()) 'model-runs.json'
$runs | ConvertTo-Json -Depth 6 | Set-Content $report
$pick = ./scripts/select-local-model.ps1 -Hardware $hw -Task Code -ContextBudget 4096 -Report $report
~~~

The [30 checks](../benchmarks/local-v1.json) cover PowerShell, Docker, PHP, TypeScript,
validation and workflow rules. Use -Limit 3 for a smoke test. The client sends synthetic
prompts to 127.0.0.1 on port 1234. Use -Port to change the port. It bypasses proxies,
rejects redirects and never executes or saves the answers. Use a trusted local server.
Each answer gets one retry after a mismatch. The comparison trims outer whitespace and
requires the exact case and text. Equivalent code or extra formatting can fail.
A request error stops the run. Inspect errors before you use a report.

With -Report, selection requires a complete run and at least one pass for a candidate.
It ranks by total passes, then lower wall time, then the usual role preferences.
Use one run per key. For duplicates it uses the last run. Keep reports local to the
machine and repeat after runtime or model changes. Model keys do not identify a file hash.
Timing includes retries and request overhead. The checks do not measure feature delivery.

## 4. Apply a recommendation

~~~powershell
lms load $pick.Model --context-length $pick.Context -y
$config = '../my-project/.aider.conf.yml'
./scripts/configure-aider.ps1 -Path $config -Model $pick.Model -WhatIf
./scripts/configure-aider.ps1 -Path $config -Model $pick.Model
~~~

Inspect the project diff. Only the plain LM Studio model line should change.
Keep the machine choice local. For a shared config, use the session option
`aider --model "lm_studio/$($pick.Model)" --read .ai/tasks/001-name.md path/to/file`
from the project instead. Aider does not apply the LM Studio context size.

## 5. Measure real delivery

Copy [the example CSV](../benchmarks/outcomes.example.csv) outside the repo.
Replace both example rows. Use the same task set and acceptance tests for each model.
Enter one row per model and task. Include rejected work. Record nonoverlapping whole
seconds for implementation with retries, review and corrections. Use 1 only after
independent acceptance and 0 otherwise. Use task IDs without customer data.

~~~powershell
./scripts/measure-local-work.ps1 -Path ../outcomes.csv
./scripts/tests/local-models.ps1
~~~

Compare accepted tasks per hour including rejected attempts. Use this result to decide
whether a larger model saves reviewer time. Keep the security check and independent review.

Use the [llmfit and Aider integration](external-benchmarks.md) for catalogue estimates and executable coding exercises.
