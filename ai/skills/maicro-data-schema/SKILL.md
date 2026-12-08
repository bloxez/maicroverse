---
name: maicro-data-schema
description: Design or inspect mAIcro tables, relationships, generated GraphQL CRUD and user-defined types. Use for database schema or data changes and verifying their effects.
---

# Data and schema work

Start with `maicro-agent-workflow` and inspect the live GraphQL schema and current table definitions. `DbTables` and `DbTable` help discover existing structure; use introspection for their selection sets and for actual generated query/mutation names, arguments, filters and return types. Names and permissions are instance-specific: never invent CRUD fields or assume a table exists.

1. Clarify the entities, fields, relationships, constraints, ownership and intended access. Check for an existing table or type before creating another. Use a test instance or synthetic data where possible; avoid copying private rows into the conversation.
2. Inspect the current schema's database operations and input types. Use the supported GraphQL database APIs, not direct database access or raw SQL as a shortcut. Do not specify system-managed `id`, `created_at` or `updated_at` fields when creating a table.
3. Before deleting, renaming or changing data or a field, explain the affected records and dependencies and get explicit approval. Do not use global resets to fix a local problem. Plan for partial failure and recovery.
4. After database table, field or relationship changes, call `DbReload` when required, then re-inspect the schema. `RegisterType` and `DeleteType` are a separate dynamic type workflow and update their schema without a reload; verify that those operations exist in this instance first.
5. Query the newly generated operations and check a small, authorized example. Verify intended behavior and access with appropriate user/team roles, not only an administrator. Report schema or permission limitations explicitly.

Use variables for data values and select only the fields needed. A GraphQL operation may return a domain-level failure even when transport succeeds; inspect the actual response and re-read the affected resource.

## Read-only starting point

After confirming these fields exist in the current schema, list definitions without reading rows:

```graphql
query DiscoverTables { DbTables { name description } }
```

Then inspect the relevant table and generated operations before proposing a change. GraphQL type registration and table creation are distinct; choose the one that matches the requested outcome.
