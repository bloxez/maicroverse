---
name: maicro-chains-flows
description: Discover and build mAIcro X4m chains, operations, signatures and flows. Use when transforming data or composing and executing reusable workflows.
---

# Chains, flows and reusable operations

Start with the desired input, output, side effects and error behavior. Inspect the current schema and use the `Operations` query to discover available X4m operations and their metadata; inspect signatures with `Signatures` when relevant. Operation names, argument schemas and available features can vary by instance. Avoid guessing pipeline syntax or nesting.

1. Prefer existing operations and registered chains to a new custom implementation. Distinguish an operation, a named chain, a signature, a `.flow` and a GraphQL script; they have different registration and execution paths.
2. For a one-off GraphQL execution, inspect the current `ExecuteChain(input, chain, context)` signature and `ChainOutput` fields. The MCP convenience tool `ExecuteChain` has its own tool input schema and is not interchangeable with the GraphQL mutation. Use small synthetic inputs first and check the returned output and errors.
3. For reusable content, discover and read existing instance project scripts through `PrjFileTree` and `PrjFile`; follow `maicro-project-scripts` for saving and re-reading. Use dedicated registration mutations such as `RegisterChain` or `RegisterSignature` when appropriate, after checking their live schemas. Saving a script is not the same as registering or executing it.
4. For a flow or multi-step script, read the whole definition and dependencies before execution. Use `FlowValidate` if the current schema supports it. Execute via the appropriate IDE runner or `DbExecute`, checking `success`, `status`, `message`, `error` and `result`. A multi-step execution can have completed side effects before a later step fails; do not assume rollback.
5. Verify the end-to-end result and side effects with a representative, authorized example. Request approval before calling external services, processing private data or running a workflow that changes existing records.

## Discover, then execute

For example, inspect available operation metadata before assembling a chain:

```graphql
query DiscoverOperations { Operations { name group description parameters { name type required description } } }
```

For an already reviewed stored workflow, use variables and inspect the operation result, not just the HTTP status:

```graphql
mutation RunReviewedWorkflow($path: String!) {
  DbExecute(path: $path) { success status message error result }
}
```

Supply the exact instance project path as `path`; inspect its contents and side effects before running it. Do not execute a workflow merely to discover what it does.
