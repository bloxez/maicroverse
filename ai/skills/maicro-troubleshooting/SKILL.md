---
name: maicro-troubleshooting
description: Diagnose mAIcro GraphQL, script, flow, AI task or background-job failures. Use when an operation fails, behaves unexpectedly or its outcome is uncertain.
---

# Troubleshooting

1. Confirm the instance, operation, intended result and relevant time. Capture the exact error and whether the failure is transport, authentication/authorization, GraphQL validation, operation result, provider response or asynchronous execution. Redact credentials and private data.
2. Inspect the current schema and relevant configuration/definition before changing anything. An absent operation, stale schema, missing prerequisite, disabled feature, wrong instance or insufficient access can look similar. Do not assume a restart, schema reload or reset is the solution.
3. For project scripts, read the stored content and dependencies, and inspect `DbExecute` status, error and result. For chains, examine operation inputs and outputs. For jobs and CRON, check the specific job state and scoped logs. For AI tasks, check task/model compatibility, provider availability, input modality and refusals without revealing keys or sending private data to a new provider.
4. Reproduce with the smallest safe, synthetic input where possible. Identify whether a previous step already had side effects before retrying. Do not run destructive cleanup, broadly clear logs, change permissions or resend sensitive data without explicit authorization.
5. Verify the root cause and result after a narrowly scoped fix. If evidence is insufficient, report what is known, what remains uncertain and the safest next diagnostic step rather than inventing a success or suppressing an error.
