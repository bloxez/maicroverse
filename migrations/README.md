# Instance migrations

Each release image includes a snapshot of this folder and the migration runner. The updater validates that pack
before stopping the old container. After startup, migrations at or below the running mAIcro version are applied to
each Instance in version and path order. Startup also runs migrations so existing installations whose updater does
not yet know about migrations can receive them. The image contains everything needed to run migrations: once it is
available on the device, startup does not need to contact maicroverse or another Git server.

Scripts are copied into each Instance's `migrations` project-script folder, then moved under `migrations/applied`
after successful execution. Errors remain under `migrations/errors`; failures affecting an unavailable Instance
are also reported in the container log and `/app/data/migrations.log`. A failure in one Instance does not prevent
other Instances from being processed, but makes the update fail. Running the updater again retries pending work,
including when the image is unchanged.

If startup migrations fail, the backend is stopped and the container exits with an error. A container restart policy
may retry startup; inspect `/app/data/migrations.log` and the container logs to resolve the underlying failure.
During container startup, public HTTP and HTTPS requests receive a temporary 503 response until migrations complete.
CRON and queued jobs are also deferred until then. Startup migrations must execute synchronously and must not wait
for queued jobs.

Applied and pending scripts must match the release pack; locally modified scripts are never replaced. Investigate
and resolve differences before retrying. Migration execution and recording are separate requests, so a connection
failure after execution can leave the outcome uncertain. Scripts must therefore be safe to run again.

Older Windows installations have a locally generated updater that cannot report migration errors from the new
image. Check the container log or run `docker exec maicro maicro-migrate` after upgrading; the newer updater reports
failures and retries them directly.

## Authoring

Distribute changes to existing Instances as shared migrations here, not as changes made only to a local Instance.
Put each script in `migration-<image-version>/`, using the first compatible mAIcro image version, for example
`migration-0.1.120/01.storage-audit.gql`. Number scripts within a folder to establish execution order. Versions
are compared numerically, then scripts are ordered by path.

Add an entry to `manifest.json` with the same version as the folder, the relative path, `retrySafe: true`, and
expected GraphQL response fields. The runner rejects version and folder mismatches and checks the expected response
before recording success. Every `.gql` script in a migration folder must appear in the manifest; an unregistered
script makes pack validation fail. Use only idempotent scripts: interrupted execution can be retried before its
applied state is recorded. The full path identifies applied migrations; never rename or alter a released migration.
Add another versioned script instead.

## migration-0.1.120

`01.storage-audit.gql` enables platform-managed Storage audit fields. Existing
non-managed fields named `created_at`, `created_by`, `updated_at`, or `updated_by` must be renamed or removed first.
The migration does not invent audit history for existing files.
