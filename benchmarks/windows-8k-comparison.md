# Three-model coding comparison at 8K

Runs completed on 2026-12-20 UTC. Each model ran the same named Python subset
of Aider's polyglot benchmark. This is a three-exercise smoke comparison. It is
not a full 225-exercise benchmark or a ranking of the model families.

## Results

| Model | First attempt | After retry | Average seconds per exercise | Context exhaustions |
|---|---|---|---|---|
| Qwen2.5 Coder 3B | 0/3 | 0/3 | 274.1 | 1 |
| Granite 4 Micro 3B | 0/3 | 0/3 | 823.5 | 0 |
| Phi-4 Mini 3.8B | 0/3 | 0/3 | 1383.4 | 1 |

| Exercise | Qwen seconds | Granite seconds | Phi seconds |
|---|---|---|---|
| Connect | 329.3 | 193.7 | 1290.8 |
| Bowling | 112.6 | 249.7 | 2051.2 |
| Book Store | 380.3 | 2027.2 | 808.0 |

All nine exercises failed both test-feedback attempts. All three summaries reported
zero malformed edit responses and zero unit-test timeouts. Qwen reported two error
outputs, Granite one and Phi one. Automatic lint repairs and conversation
summarization can add model calls beyond the two test-feedback attempts.

Compared with [Qwen's earlier 4K run](windows-qwen-3b-smoke.md), Qwen's score stayed
at zero and its average exercise time increased from 193.3 to 274.1 seconds.
Its test-feedback prompt exceeded even 8K once. Aider reduced the conversation
and continued. More context alone did not produce passing solutions here.

Qwen was fastest in total on this subset. Granite was fastest on Connect but its
Book Store lint-repair cycle took about 34 minutes. Phi spent about 34 minutes on
Bowling. These single-run timings include repairs and model scheduling overhead.
They exclude image building and initial exercise copying. They do not measure
accepted production tasks per hour.

## Test integrity and process limits

Phi attempted to rewrite Book Store's tests during repairs. The upstream harness
restores original test files immediately before each test invocation. Final SHA-256
checks matched the originals for all nine exercise test files. An independent
container check of Phi's final Book Store source against original tests also failed
because the required total function was absent. The temporary edit did not create
a passing score.

Qwen saved all three results and printed its summary but hung during shutdown.
Its container was stopped after confirming all results were complete. Granite
finished and emitted background-summarizer shutdown warnings. These process issues
are separate from the saved unit-test outcomes. Phi exited normally. Such warnings
and context events limit conclusions about intrinsic model ability.

## Reproduction settings

- Windows host, 31.78 GiB RAM, 12 logical processors, shared graphics.
- LM Studio context 8192, default parallel capacity 4. Models loaded sequentially.
- All three models used Ollama's Q4_K_M GGUF weights.
- Aider source 5dc9490bb35f9729ef2c95d00a19ccd30c26339c.
- Exercise source 7e0611e77b54e2dea774cdc0aa00cf9f7ed6144f.
- Aider version 0.86.3.dev. Its summary identified the image source as 5dc9490-dirty.
- Same LF-normalized Docker image, 8 GiB container RAM, one benchmark worker,
  whole-file edits, two test-feedback attempts and default automatic lint repairs.
- Exercise order shuffled by upstream. One run per model, with no statistical repeats.

Use [the external benchmark guide](../decisions/external-benchmarks.md) and load
each model with --context-length 8192. Run the following once per model key.

~~~powershell
./scripts/run-aider-benchmark.ps1 -AiderPath ../aider-bench -Model qwen2.5-coder-3b -Run compare8k-qwen -NumTests 3 -Keywords 'python/exercises/practice/bowling,python/exercises/practice/book-store,python/exercises/practice/connect'
~~~

Use granite4-3b and phi4-mini-3.8b for the other runs. Record each model's exact
weight digest when repeating this comparison.

| Model | Weight SHA-256 |
|---|---|
| Qwen2.5 Coder 3B | 4a188102020e9c9530b687fd6400f775c45e90a0d7baafe65bd0a36963fbb7ba |
| Granite 4 Micro 3B | 6c02683809a8dc4eb05c78d44bc63bcd707703b078998fa58829c858ab337bb0 |
| Phi-4 Mini 3.8B | 3c168af1dea0a414299c7d9077e100ac763370e5a98b3c53801a958a47f0a5db |

Qwen3 4B was temporarily unloaded before testing and restored at 8192 tokens
afterward. LM Studio's server was restored to localhost. Raw transcripts and
generated code stay in the local scratch checkout.
