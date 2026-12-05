# Sample Extensions

This folder contains sample extensions distributed as ordinary project scripts.
Import an extension folder into an Instance, then run its `create.gql` script to
install its components. Run `remove.gql` to remove those components.

An `.extension` folder is a repository naming convention, not a new script
format or an automatic installer. Imported scripts remain project scripts stored
in the Instance.

## Samples

- [Image Generation](image-generation.extension/): OpenRouter image generation
  API wrapper, with create, use, and remove scripts.

## Current limitations

The image-generation sample uses the existing OpenRouter configuration and
file-storage APIs. A reusable generation dialog and the extension
installation/ownership contract are still being developed. Component names are
prefixed to reduce collisions. Review the existing `ApiWrappers` before
installing; `ApiWrap` updates an existing resolver with the same name.
