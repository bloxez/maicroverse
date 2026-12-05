# Sample Extensions

This folder contains sample extensions distributed as ordinary project scripts.
Import an extension folder into an Instance under `scripts/extensions`. Open the
IDE's single **Extensions** panel to launch workflows declared in each
`extension.json`; use **Run a project script by path** for other `.gql` scripts.

An `.extension` folder is a repository naming convention, not a new script
format or an automatic installer. Imported scripts and manifests remain project
scripts stored in the Instance.

## Workflow manifests

Each extension may include an `extension.json` file with a name, description,
an optional PrimeIcon class such as `pi-image`, and a list of workflows. A
workflow points to a relative `.gql` script and may declare text inputs that
the IDE collects in a dialog and passes as `ExecuteMaipad` variables. Supported
input types are `text` and `textarea`. The optional `confirmation` field asks
for confirmation before a no-input workflow runs. Workflow script paths must
stay inside their `.extension` folder.

The Extensions panel also supports running any `scripts/**/*.gql` path directly
with a JSON object of variables. It can move a workflow script or an entire
extension folder to Trash.

## Samples

- [Image Generation](image-generation.extension/): OpenRouter image generation
  API wrapper, with install, generate, and uninstall workflows.

## Current limitations

The image-generation sample uses the existing OpenRouter configuration and
file-storage APIs. The Extensions panel uses `extension.json` metadata to
launch the sample's workflows. Component names are prefixed to reduce
collisions. Review the existing `ApiWrappers` before installing; `ApiWrap`
updates an existing resolver with the same name.
