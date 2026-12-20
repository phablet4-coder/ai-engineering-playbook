# Use llmfit and Aider benchmarks

Use PowerShell 7.2 or later from this playbook clone.
These optional tools add hardware estimates and code editing tests to the
[local model procedure](local-model-strategy.md).

## Plan with llmfit

Install llmfit from its [official instructions](https://github.com/AlexsJones/llmfit#install).
For Windows, use winget install --exact --id AlexsJones.llmfit.
The adapter uses the documented recommend JSON fields. Record the installed version.

~~~powershell
$fit = ./scripts/get-llmfit-plan.ps1
$fit.Version
$fit.Recommendations | Format-Table
$pick = ./scripts/select-local-model.ps1 -Hardware $fit.Hardware -Task Code -PreferredB 14
$pick
~~~

To import a saved result, run llmfit recommend --json --use-case coding and save stdout
to a local file. Pass its path with -InputFile. Imported reports show imported as
the version. Keep the original version with the report.
The adapter excludes models above 16B from its recommendation view.
Catalogue IDs can differ from LM Studio model keys. The selector still chooses
from the actual installed inventory. Inspect the catalogue quantization and context
estimates before downloading a candidate. This procedure does not download weights.

Shared memory stays in the RAM budget. It is never counted as dedicated VRAM by
the playbook adapter. This conservative rule can underuse Apple unified memory.
Check the detected values before selection. Estimates can change with llmfit releases.

## Prepare Aider's coding benchmark

Aider's [upstream harness](https://github.com/Aider-AI/aider/tree/main/benchmark)
runs the [225 polyglot exercises](https://github.com/Aider-AI/polyglot-benchmark).
It edits source files and executes tests. Run it only in the disposable Docker
container. It needs a Linux Docker engine, disk for the language runtimes and build
dependencies, and a local LM Studio server. The image build downloads dependencies.
Keep this checkout separate from application repositories and credentials.

~~~powershell
git clone https://github.com/Aider-AI/aider.git ../aider-bench
git -C ../aider-bench checkout 5dc9490bb35f9729ef2c95d00a19ccd30c26339c
New-Item -ItemType Directory ../aider-bench/tmp.benchmarks
git clone https://github.com/Aider-AI/polyglot-benchmark.git ../aider-bench/tmp.benchmarks/polyglot-benchmark
git -C ../aider-bench/tmp.benchmarks/polyglot-benchmark rev-parse HEAD
~~~

The Aider revision above was inspected for this integration. Keep a fixed exercise
revision across comparisons. The runner reads both Git revisions. Build dependencies
are supplied by upstream and are not fully locked by this wrapper.

## Run a comparison

Load the chosen model at a fixed context in LM Studio. Enable the server's network
access so the container can reach the host. Restrict the host firewall to the Docker
network and disable network access when finished. The runner uses host.docker.internal
on port 1234, which maps to the host gateway on Linux. Use -Port for another port.
Do not expose the model endpoint to an untrusted network.

~~~powershell
./scripts/run-aider-benchmark.ps1 -AiderPath ../aider-bench -Model qwen2.5-coder-3b -Build -WhatIf
./scripts/run-aider-benchmark.ps1 -AiderPath ../aider-bench -Model qwen2.5-coder-3b -Run qwen-smoke -Build
~~~

The default is three exercises, one worker, two attempts and whole-file edits.
The image build normalizes the upstream benchmark shell scripts to LF so that
Windows Git checkouts work in Linux. The generated Dockerfile is temporary and
the upstream checkout is left intact. Rebuild with -Build after updating the runner.
Use -NumTests 225 for the full set, -EditFormat diff for diff edits and -MemoryGiB
to set the container RAM limit. The default limit is 8 GiB. Leave enough host RAM
for the loaded model. Avoid parallel runs on a laptop.

The container mounts only the scratch benchmark directory. It drops Linux capabilities
and cannot gain new privileges. It has network access to reach LM Studio. Containers
reduce exposure but do not provide a complete boundary against malicious code.
No host Docker socket, project directory, home folder or cloud API key is passed.
Results and generated code stay under the scratch checkout's tmp.benchmarks directory.

Aider prints the dated run directory. To obtain its upstream statistics, pass that
directory name with -Stats. The model parameter remains required for the wrapper.

~~~powershell
./scripts/run-aider-benchmark.ps1 -AiderPath ../aider-bench -Model qwen2.5-coder-3b -Stats YOUR-DATED-RUN-DIRECTORY
~~~

Compare pass_rate_1, pass_rate_2, malformed edits, timeouts and seconds_per_case.
Record the model file digest, quantization, runtime, context, edit format, both upstream
revisions and hardware with the result. Small runs choose random exercise subsets.
Use all 225 for comparable coverage and repeat to assess variation. Do not compare
a smoke subset directly to the published leaderboard.
For a repeated small comparison, pass the same quoted -Keywords filter to each run.
For example, use 'python/exercises/practice/bowling,python/exercises/practice/book-store,python/exercises/practice/connect'
with -NumTests 3. The filter matches path substrings. Use full exercise paths to avoid
matching unintended tests. The upstream harness shuffles the selected paths.

Aider statistics use a different schema from local-v1. Keep their reports separate.
Do not pass Aider YAML to the selector's -Report option. Use coding results to choose
a model key, then pass it to configure-aider.ps1. Use measure-local-work.ps1 to track
independent acceptance, review and rework on actual project tasks.

## Check the adapters

~~~powershell
./scripts/tests/external-benchmarks.ps1
~~~

These offline tests check memory import and container plans. They do not build the
upstream image or establish a coding score. A full run can take hours on a laptop.
