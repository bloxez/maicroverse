# Canvas

In the target Instance's IDE, open **Settings → Extensions → Install Extension**, select **Canvas**, and click
**Install**. The IDE pulls this folder from the public maicroverse repository into
`scripts/extensions/canvas.extension`, runs `install.gql`, installs the packaged TypeScript sources into `modules`,
and reloads the schema. No server restart or local command is required.

The installer refuses conflicting tables, roles or operations rather than overwrite an existing installation.
Failures are shown in the dialog; imported scripts and completed steps remain available for inspection.
Do not reset the Instance to retry an installation.

Everyone with Canvas access in an Instance shares the same boards, workbooks and dashboard data; use separate
Instances to segregate work.

For mAIcro Apps access, enable SSO for the Instance and add members with the `canvas_user` role. Then open
`/canvas/?instance=<instance-id>`. Installing the extension does not change sign-in settings or grant membership.

**Uninstall** in the Extensions panel removes the Canvas operations. Tables, roles and data are retained.
Reinstallation into an Instance with retained Canvas tables requires a separate upgrade workflow; the fresh
installer deliberately refuses those conflicts.

Maintainers regenerate `install.gql` and the packaged module sources from the Canvas source repository with
`node scripts/setup-maicro.ts --write-extension` in `maicro-apps/maicro-canvas`.
