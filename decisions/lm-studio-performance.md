# LM Studio settings for a laptop

These are starting recommendations for one local coding assistant. They were not
performance-tested on the next laptop. Its GPU, memory bandwidth, RAM and cooling
determine the useful model size. Faster token generation cannot repair incorrect
code. The completed results are in [the handoff](local-ai-handoff.md).

## Save settings per model

In My Models, open the model's gear icon and save its load defaults. These defaults
also apply when loading through the CLI. Update the installed runtime through
LM Studio's runtime manager when it supports the hardware. On Windows, use the
compatible CUDA backend for NVIDIA or the available supported GPU backend for
other adapters. Apple Silicon also has an MLX runtime option. The exact controls
vary by runtime and version. See [per-model defaults](https://lmstudio.ai/docs/app/advanced/per-model)
and [runtime support](https://lmstudio.ai/docs/app).

| Setting | Initial choice for one coding client | Reason and adjustment |
|---|---|---|
| Model quantization | Q4_K_M GGUF | A practical weight-size and quality starting point. Use a larger quant only when memory permits. |
| GPU offload | Auto, or as many layers as fit with working memory headroom | Prefer a fully GPU-resident smaller model when latency is the priority. Partial offload can run larger models but may slow generation. |
| Context length | 8192 for bounded coding tasks | Lower context for short tasks to reduce cache needs. Long test feedback may need 16384 if memory permits. Avoid selecting the advertised maximum by default. |
| Max Concurrent Predictions | 1 for one Aider client | Queue work for predictable single-request latency. Increase only for a deliberate throughput workload. This differs from the completed runs, which used the default 4. |
| Unified KV Cache | Leave enabled where supported | It avoids hard-partitioning the preallocated cache among request slots. |
| Flash Attention | Enable when the runtime and model support it | Useful with longer context. Revert if the runtime reports incompatibility. |
| GPU KV-cache offload | Enable when dedicated VRAM has room | Context uses GPU memory too. Use CPU cache or less context if the GPU cannot hold the working set. |
| KV-cache quantization | Start at runtime default | Q8 can reduce cache memory where supported. More aggressive cache quantization can change quality and compatibility. |
| CPU threads | Start at runtime Auto | More threads do not guarantee more speed. Avoid committing every logical thread while the OS and Docker also need CPU time. |
| Evaluation batch size | Start at runtime default | Larger prompt batches need more working memory. Avoid forcing a large value on a small GPU. |
| Keep model in memory / memory mapping | Keep the active model warm; retain mapping defaults | Avoid repeated reloads. Unload unused models instead of keeping several large working sets resident. |
| Speculative decoding | Off initially on memory-limited laptops | A draft model consumes additional resources. Use a vocabulary-compatible draft only when the workload benefits. |

Parallel serving improves aggregate throughput, which is a different objective
from the latency of one coding request. The documented default concurrency is 4.
Unified KV Cache means this does not automatically multiply cache memory by four.
See [parallel requests](https://lmstudio.ai/docs/app/advanced/parallel-requests) and
[the cache explanation](https://lmstudio.ai/blog/0.4.0).

Flash Attention, context, batch and GPU cache choices are load parameters.
Availability depends on the runtime. Refer to [load parameters](https://lmstudio.ai/docs/developer/rest/load).
Speculative decoding requires compatible model vocabularies and workload-dependent
acceptance of draft tokens. See [the official guide](https://lmstudio.ai/docs/app/advanced/speculative-decoding).

## Choose weights for the next machine

| Available hardware | Starting coding-model size | Larger-model option |
|---|---|---|
| Shared graphics, 16-32 GiB RAM | 3-4B Q4 | Larger models can run in system RAM, with potentially high latency. |
| 4 GiB dedicated VRAM | 3-4B Q4 | 7-8B usually needs some CPU offload and more system RAM. |
| 6 GiB dedicated VRAM | 7-8B Q4 if the complete working set fits | 14B with partial CPU offload and preferably 32 GiB RAM. |
| 8 GiB dedicated VRAM | 7-8B Q4 with context headroom | 14B Q4 is a hybrid candidate. Roughly 9 GB of weights alone exceeds 8 GiB once cache and overhead are included. |
| 12-16 GiB dedicated VRAM | 14-16B Q4 | Check context/cache and actual free memory before full offload. |
| Apple unified memory | Use the shared pool once | Leave RAM for the OS and applications. Treat the dedicated-VRAM table as inapplicable. |

These are capacity guidelines. The playbook's profiles permit hybrid candidates,
so a recommendation from select-local-model.ps1 is not a promise of full GPU fit
or low latency. The new laptop's hardware is not known at the time of this handoff.

## Host and inference choices

Use mains power and the laptop vendor's performance mode when sustained speed is
needed. Keep cooling unobstructed. Thermal limits can reduce speed during a long
run. Close unnecessary GPU-heavy apps and avoid memory pressure from oversized
Docker allocations. A Windows page file is a fallback, not a way to make a model
that actively swaps run quickly. On integrated graphics, GPU and CPU compete for
system bandwidth. Do not assume maximum GPU offload is always fastest there.

For deterministic coding work, start with temperature 0 to 0.2 and leave other
sampling controls at the model's recommended defaults. Sampling settings affect
answers, not weight residency. Bound requested output to the task, for example
2048 tokens for a small function. Leave enough total context for the system prompt,
files, test feedback and answer. Trim repetitive test logs before sending them.
The benchmark used the upstream harness defaults, not these proposed output limits.

## Server and Aider setup

Keep the server on localhost for a host-side Aider process. Enable network access
only when a container or another authorized machine needs it, and restore localhost
afterward. Keep one intended model loaded and use its exact API identifier. Save
the model defaults in the UI first, then load with an explicit context.

~~~powershell
lms load YOUR-MODEL-KEY --context-length 8192 -y
lms server start --bind 127.0.0.1 --port 1234
~~~

The Aider configuration points to http://localhost:1234/v1 and uses
lm_studio/YOUR-MODEL-KEY. Keep the context, runtime, weight quantization and
concurrency choices with the machine's configuration. Do not copy another laptop's
GPU layer count or assume this guide guarantees maximum performance on new hardware.
