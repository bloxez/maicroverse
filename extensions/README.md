# Sample Extensions

This folder contains sample extensions distributed as ordinary project scripts.
Import an extension folder into an Instance under `scripts/extensions`, then
right-click that `.extension` folder and choose **Install Extension**. The IDE
runs its `install.gql` lifecycle script and lists it in the single **Extensions**
panel. The panel runs user-facing workflows and its **Uninstall** action runs
`uninstall.gql` without deleting the source folder. To save an individual
`.gql` script for quick execution, use **Add to Extensions** in the file
explorer's context menu.

An `.extension` folder with an `extension.json` manifest is the installable
unit. Its lifecycle scripts are reserved for installation and uninstallation;
only other scripts declared in `workflows` appear as **Run** actions.

## Workflow manifests

Each extension may include an `extension.json` file with a name, description,
an optional PrimeIcon class such as `pi-image`, and a list of workflows. A
workflow points to a relative `.gql` script and may declare text inputs that
the IDE collects in a dialog and passes as `ExecuteMaipad` variables. Supported
input types are `text` and `textarea`. The optional `confirmation` field asks
for confirmation before a no-input workflow runs. Workflow script paths must
stay inside their `.extension` folder.

Saved scripts appear with **Run** and **Remove** actions. Removing a saved
script only removes its shortcut; it does not delete the project script.

## Samples

- [Image Generation](image-generation.extension/): OpenRouter image generation
  API wrapper, with one user-facing generate workflow and separate lifecycle
  scripts.

## Current limitations

The image-generation sample uses the existing OpenRouter configuration and
file-storage APIs. The Extensions panel uses `extension.json` metadata to
launch the sample's user-facing workflow. Installed-extension selections are
stored in the IDE browser per active Instance. Component names are prefixed to
reduce collisions. Review the existing `ApiWrappers` before installing;
`ApiWrap` updates an existing resolver with the same name.
