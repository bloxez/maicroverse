# Sample Extensions

This folder contains sample extensions distributed as ordinary project scripts.
In the target Instance's IDE, open **Settings → Extensions → Install Extension**,
select an extension from the public maicroverse catalog, and click **Install**.
The IDE syncs the entire catalog `extensions` folder into `scripts/extensions`,
then executes only the selected extension's `install.gql`. Keep one Git link
on `scripts/extensions`; do not link individual `.extension` subfolders.
Discovery and public imports require no Git credentials or configured Git source.
To publish changes, select a configured Git source with repository write access.
Sync and review conflicts before committing. Trash is not a Git sync or commit target.
Open the IDE's existing right-hand **Extensions** panel to launch workflows declared
in each `extension.json`; use **Run a project script by path** for other `.gql` scripts.

An `.extension` folder is a repository naming convention, not a new script
format or an automatic installer. Imported scripts and manifests remain project
scripts stored in the Instance.

Extensions may include TypeScript or JavaScript module source files alongside
their workflows. These files remain inert project scripts until an installer
copies them into the Instance's `modules` folder and reloads the schema.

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
- [Canvas](canvas.extension/): Collaborative boards, with packaged module sources,
  installation into an empty Instance and data-preserving deactivation.

## Current limitations

The image-generation sample uses the existing OpenRouter configuration and
file-storage APIs. The Extensions panel uses `extension.json` metadata to
launch the sample's workflows. Component names are prefixed to reduce
collisions. Review the existing `ApiWrappers` before installing; `ApiWrap`
updates an existing resolver with the same name.
