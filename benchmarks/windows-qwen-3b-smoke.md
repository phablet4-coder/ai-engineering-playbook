# Windows coding benchmark smoke result

Date recorded in the container was 2026-12-20 UTC. This is a three-exercise smoke
run. It is not a full polyglot leaderboard result.

## Environment

- Windows host with 31.78 GiB RAM, 12 logical processors and shared graphics.
- LM Studio model key qwen2.5-coder-3b, context 4096, one benchmark worker.
- Ollama qwen2.5-coder:3b GGUF weights, Q4_K_M, 1,929,903,072 bytes.
- Weight SHA-256 4a188102020e9c9530b687fd6400f775c45e90a0d7baafe65bd0a36963fbb7ba.
- Aider source 5dc9490bb35f9729ef2c95d00a19ccd30c26339c.
- Exercise source 7e0611e77b54e2dea774cdc0aa00cf9f7ed6144f.
- Upstream reports Aider 0.86.3.dev and source 5dc9490-dirty. The image
  normalizes shell-script line endings from the Windows checkout.
- Linux Docker container with an 8 GiB memory limit. Whole-file edits, two attempts.
- Run directory 2026-12-20-03-23-14--qwen-lf.

## Results

| Python exercise | First attempt | After retry | Seconds |
|---|---|---|---|
| Connect | Fail | Fail | 230.3 |
| Bowling | Fail | Fail | 119.4 |
| Book Store | Fail | Fail | 230.3 |

The upstream summary reported 0/3 on the first attempt and 0/3 after retries,
100% well-formed edit cases, zero malformed responses and zero test timeouts.
It counted one exhausted context window and two error outputs. Average task
time was 193.3 seconds. Exercise time totaled about 580 seconds, excluding
image construction and exercise copying.

The model changed expected class interfaces in Connect and Bowling. Book Store
failed to provide the imported total function. The container executed the generated
source and tests. This supports the harness integration. It does not establish
coding suitability across other tasks, larger contexts or models. Repeat with more
context before using this result to choose an implementation model.

## Runner issue found and fixed

The first run stopped being useful when Linux could not launch a benchmark shell
script from the Windows checkout. Its CRLF shebang was the cause. That run was
aborted and excluded. The runner now normalizes benchmark shell scripts to LF in
the built image, streams Python output and accepts a repeatable keyword subset.

## Reproduce

Follow the setup in [the external benchmark guide](../decisions/external-benchmarks.md).
Load the same GGUF with context 4096. From the playbook, use the following command.

~~~powershell
./scripts/run-aider-benchmark.ps1 -AiderPath ../aider-bench -Model qwen2.5-coder-3b -Run qwen-lf -NumTests 3 -Keywords 'python/exercises/practice/bowling,python/exercises/practice/book-store,python/exercises/practice/connect' -Build
~~~

Sampling order can vary. Dependencies and model output are not fully deterministic.
Keep raw transcripts local. This report includes synthetic task names and aggregate
results.

## Playbook validation

The full regression suite completed with 154 passed and zero failed while Docker
was available, including worktree scanning, SQL fixtures and HTTP probe tests.
The model-selection, external-adapter and review-workflow checks passed after the
runner changes. The full security gate passed with seven nonblocking warnings in
unchanged files. No finding was accepted or suppressed.
