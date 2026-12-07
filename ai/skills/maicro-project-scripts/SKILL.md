---
name: maicro-project-scripts
description: Work with mAIcro instance project scripts, flows, modules and operations. Use when browsing, creating, editing, running or organizing scripts in the mAIcro IDE.
---

# mAIcro project scripts

mAIcro's IDE project scripts are stored in the instance database, not in the agent's local filesystem. The AI harness
runs outside mAIcro. Use the connected mAIcro MCP tools and GraphQL project-script APIs.

1. Discover files with `PrjFileTree(rootFolder: ...)`, then read the exact target with `PrjFile(folder: ..., path: ...)`.
2. Make changes to the content and persist them with `PrjFileSave`. Create folders with `PrjFileCreate`; use
   `PrjFileRename` or `PrjFileDelete` for moves or deletion.
3. Read the saved file again to verify its content. When appropriate, run the script through mAIcro and check its result.

Use the current instance schema or introspection to check available operations and arguments. Folder names are virtual
instance paths, such as `scripts/chains/register.gql`; split the root folder from the relative path for the API.
Never use local filesystem edits as a substitute for saving an IDE project script.

Project scripts are different from uploaded project files such as images and documents, which use file-storage APIs.
Respect the current user's access and ask before destructive actions. Never place credentials in scripts or skill content;
use the instance's configured credentials and secrets.

For registered chains and signatures, use their dedicated GraphQL registration mutations; their `.gql` scripts are
regular project scripts. Database schema changes use the `Db*` mutations followed by `DbReload`.
