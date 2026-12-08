---
name: maicro-ai-processing
description: Work with configured mAIcro AI models, tasks, decisions and uploaded assets. Use when selecting or testing AI processing, extraction, classification, OCR or transcription.
---

# AI processing and assets

First identify the user's desired output, input modality, privacy constraints and acceptable cost. Inspect the live schema, configured tasks via `AiTasks` / `AiTask`, relevant model/provider configuration available to the user, and the actual file or task metadata. Never expose API keys or copy sensitive source content into examples. Calling a provider can send data outside the instance and incur cost; obtain appropriate permission first.

- **Choose the mechanism:** use an existing task when it fits. A task consumes a configured model; a model key is an arbitrary label, not a capability guarantee. Use schema introspection and available operation metadata for the live instance, not assumptions from an example.
- **Decision/classification:** where supported, a model with `api_type: openrouter_decisions` uses the OpenRouter Decisions API, not normal chat. Tasks using it need JSON output and named decision questions. The `DECIDE` X4m operation is another route. Inspect answers for type, refusal and provider errors before acting; model question/media support and the upstream API may vary.
- **Modalities:** for a decision task, text and supported images can be used directly; use OCR text for PDFs and transcription for audio where required. Check the actual task/model support instead of assuming every provider accepts every format.
- **Uploaded assets:** `File`, `Files`, `FileAnalyze` and `FileAnalyzeDocument` operate on file-storage assets; `PrjFile` operates on IDE project scripts. Discover the current arguments and result fields. Inspect task status and output, including any queued job, before reporting success.
- **Configuration:** inspect existing definitions before adding or updating. `MaiqlEnsureDefinitions`, when available, adds missing models/tasks and preserves existing definitions; inspect its result and any compatibility error. Do not run `ai/default_tasks.gql` casually: it deletes and recreates named tasks and a document type. Existing example courses are optional and their scripts should be read before execution.

Test with non-sensitive synthetic input, verify output shape and handling of missing/uncertain results, and report provider, model, cost or processing limitations when known. Do not substitute invented classifications for failed or refused responses.

## Inspect task definitions

This read-only query lists task metadata without fetching task prompts or file contents:

```graphql
query DiscoverAiTasks { AiTasks { key label model sources output_mode } }
```

Inspect the specific task and its required configuration only when needed. A configured task or model is not proof its provider is reachable or its credentials are valid.
