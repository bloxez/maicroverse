# Image Generation Extension

This sample registers an OpenRouter image-generation mutation using the
existing `ApiWrap` API and saves the generated image to file storage. It uses
the Instance's existing `OPENROUTER_API_KEY`; it does not install credentials
or grant additional permissions.

## Prerequisites

1. The target Instance must already have OpenRouter enabled and
   `OPENROUTER_API_KEY` configured, as in the mAIcroverse provider setup.
2. Before installation, check that `MvExtensionImageGeneration` is not already
   registered:

   ```graphql
   query CheckImageGenerationExtension {
     ApiWrappers {
       name
       endpoint
     }
   }
   ```

   `ApiWrap` creates or updates by name, so do not install if another component
   already uses the extension's resolver name.
3. Allow `storage.googleapis.com` in **Project → Settings → Features →
   fetchAllowedHosts**. `FileFetchFromUrl` enforces this host allowlist when it
   saves the generated image.

## Use in the IDE

Import the `extensions` folder into `scripts/extensions`, then open the IDE's
**Extensions** panel. The Extensions panel presents the **Generate an image** action, which opens a
dialog for the prompt, model, and destination folder. The result is shown in
the panel, and the saved image is available in the IDE's **Files** panel.

Right-click `install.gql` in the file explorer and choose **Execute** when
setting up the extension on an Instance. It registers
`MvExtensionImageGeneration` and reloads the schema.

Run `generate.gql` directly with GraphQL variables, for example:

```json
{
  "prompt": "A small greenhouse on a rainy evening, warm light, editorial illustration",
  "path": "generated-images/"
}
```

The script generates the image and immediately saves it under the requested
file-storage folder. It uses `openai/gpt-image-2` by default; override the
`model` variable with another model supported by OpenRouter's Images API. The
destination folder defaults to `generated-images/`, and existing files are
never overwritten. OpenRouter's signed image URLs expire, so the script fetches
the result immediately. If OpenRouter returns base64 instead of a URL (for
example, under zero-data-retention settings), the save step will fail rather
than silently dropping the image.

Right-click `uninstall.gql` and choose **Execute** when you need to remove the
API wrapper. Generated output is not deleted. Do not remove the wrapper if its
name has been reused for another component. The Extensions panel's **Remove**
action removes the extension scripts from the project; it does not uninstall
the API wrapper.

The `extension.json` manifest declares the user-facing workflow and its input
dialog, and shows the extension's PrimeIcon. `install.gql`, `generate.gql`, and
`uninstall.gql` remain ordinary project scripts. The extension entry has one
user-facing **Run** action and one **Remove** action.

## Provider

The wrapper calls OpenRouter's dedicated Images API using the key name from the
existing [provider config](../../config/providers.json). Image models are
chosen separately because the current
[model config](../../config/models.json) does not define an image-generation
model. See the [OpenRouter Image Generation API reference](https://openrouter.ai/docs/guides/overview/multimodal/image-generation).
