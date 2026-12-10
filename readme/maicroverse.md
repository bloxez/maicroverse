# Set Up mAIcroverse

mAIcroverse is an isolated mAIcro instance for learning and experimentation. Its courses create a clean, documented starting point, so you can rerun a setup whenever you want to reset an exercise without affecting your prototype projects.

Before continuing, complete [Install mAIcro](install.md).

## Create the Learning Instance

Run this command from your host terminal:

```bash
docker exec -it maicro bash -lc 'curl -fsSL https://raw.githubusercontent.com/bloxez/maicroverse/main/create-mv.sh | bash'
```

The setup script:

1. Creates the `maicroverse` instance when needed.
2. Installs the courses, sample extensions, scripts, and data files.
3. Configures mAIql with suitable OpenRouter models.
4. If `OPENROUTER_API_KEY` is in the container environment, registers an environment-backed API key in the instance.

The key is optional. Configure it in the container environment before running the script; the script cannot change the running server's environment. Without it, the instance is still created, but OpenRouter models need a key before they can be used. See [installer configuration](../maicro-install/README.md#environment-variables).

## Install It Later

If you skipped mAIcroverse during the initial mAIcro installation, run the same command whenever you are ready:

```bash
docker exec -it maicro bash -lc 'curl -fsSL https://raw.githubusercontent.com/bloxez/maicroverse/main/create-mv.sh | bash'
```

The command works from PowerShell, Command Prompt, macOS, Linux, and WSL as long as Docker Desktop or Docker Engine is running and the `maicro` container is available. It can be run again safely if the instance already exists.

![mAIcroverse content installed in the IDE](maicroverse-ide-content.png)

## Connect

Open the mAIcro settings dialog. If you are connected to another instance, select **Disconnect**, then connect with:

| Setting | Value |
| --- | --- |
| Instance ID | `maicroverse` |
| Admin key | `maicrog2a` |

Change the default admin key after connecting. The `maicroverse` instance is separate from the default `maicro` instance, so its training data and exercises do not affect your active projects.

![Connect to mAIcroverse](maicroverse-connect.png)

Use the same settings dialog to switch back to the `maicro` instance when you are finished learning.
