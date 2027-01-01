interface Migration {
  version: string;
  path: string;
  retrySafe: true;
  expect: Record<string, unknown>;
}

interface MigrationPackEntry extends Migration {
  content: string;
}

interface GraphQLResult {
  data?: Record<string, unknown>;
  errors?: Array<{ message?: string }>;
}

const MIGRATION_PATH = /^migration-(\d+\.\d+\.\d+)\/[a-zA-Z0-9_.-]+\.gql$/;

function versionParts(version: string): number[] {
  if (!/^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/.test(version)) {
    throw new Error(`Invalid migration version: ${version}`);
  }
  const parts = version.split(".").map(Number);
  if (parts.some((part) => !Number.isSafeInteger(part))) throw new Error(`Invalid migration version: ${version}`);
  return parts;
}

function compareVersions(left: string, right: string): number {
  const a = versionParts(left);
  const b = versionParts(right);
  return a[0] - b[0] || a[1] - b[1] || a[2] - b[2];
}

function matches(actual: unknown, expected: unknown): boolean {
  if (expected && typeof expected === "object" && !Array.isArray(expected)) {
    if (!actual || typeof actual !== "object" || Array.isArray(actual)) return false;
    return Object.entries(expected).every(([key, value]) => matches((actual as Record<string, unknown>)[key], value));
  }
  return Object.is(actual, expected);
}

export async function loadMigrationPack(directory: string): Promise<MigrationPackEntry[]> {
  const parsed: unknown = JSON.parse(await Deno.readTextFile(`${directory}/manifest.json`));
  if (!parsed || typeof parsed !== "object" || !Array.isArray((parsed as { migrations?: unknown }).migrations)) {
    throw new Error("Invalid migration manifest");
  }
  const entries = (parsed as { migrations: unknown[] }).migrations;
  const seen = new Set<string>();
  const result: MigrationPackEntry[] = [];
  for (const entry of entries) {
    if (!entry || typeof entry !== "object") throw new Error("Invalid migration manifest entry");
    const { version, path, retrySafe, expect } = entry as Record<string, unknown>;
    const pathVersion = typeof path === "string" ? MIGRATION_PATH.exec(path)?.[1] : undefined;
    if (
      typeof version !== "string" || typeof path !== "string" || pathVersion !== version ||
      path.includes("..") || retrySafe !== true || !expect || typeof expect !== "object" || Array.isArray(expect) ||
      Object.keys(expect).length === 0 || seen.has(path)
    ) {
      throw new Error("Invalid or duplicate migration manifest entry");
    }
    versionParts(version);
    seen.add(path);
    const content = await Deno.readTextFile(`${directory}/${path}`);
    if (!content.trim()) throw new Error(`Empty migration: ${path}`);
    result.push({ version, path, retrySafe, expect: expect as Record<string, unknown>, content });
  }
  for await (const folder of Deno.readDir(directory)) {
    if (!folder.name.startsWith("migration-")) continue;
    if (!folder.isDirectory) throw new Error(`Invalid migration folder: ${folder.name}`);
    for await (const file of Deno.readDir(`${directory}/${folder.name}`)) {
      const path = `${folder.name}/${file.name}`;
      if (!file.isFile || (file.name.endsWith(".gql") && !seen.has(path))) {
        throw new Error(`Unregistered or invalid migration file: ${path}`);
      }
    }
  }
  return result.sort((a, b) => compareVersions(a.version, b.version) || a.path.localeCompare(b.path));
}

class MigrationApi {
  constructor(private readonly baseUrl: string) {}

  async exchange(instance: string, adminKey: string): Promise<string> {
    const response = await fetch(`${this.baseUrl}/instance/${encodeURIComponent(instance)}/auth/admin/exchange`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ instanceId: instance, adminKey })
    });
    if (!response.ok) throw new Error(`Admin authentication failed for ${instance} (HTTP ${response.status})`);
    const body: { token?: unknown } = await response.json();
    if (typeof body.token !== "string" || !body.token) throw new Error(`No admin token returned for ${instance}`);
    return body.token;
  }

  async gql(instance: string, token: string, query: string, variables: Record<string, unknown> = {}) {
    const response = await fetch(`${this.baseUrl}/instance/${encodeURIComponent(instance)}/graphql`, {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}` },
      body: JSON.stringify({ query, variables })
    });
    if (!response.ok) throw new Error(`GraphQL request failed for ${instance} (HTTP ${response.status})`);
    const result: GraphQLResult = await response.json();
    if (result.errors?.length) {
      throw new Error(result.errors.map((error) => error.message || "GraphQL error").join("; "));
    }
    if (!result.data || typeof result.data !== "object") {
      throw new Error(`GraphQL response missing data for ${instance}`);
    }
    return result.data;
  }

  async file(instance: string, token: string, path: string): Promise<string | null> {
    try {
      const data = await this.gql(
        instance,
        token,
        'query($path: String!) { PrjFile(folder: "migrations", path: $path) }',
        { path }
      );
      if (typeof data.PrjFile !== "string") throw new Error(`Invalid project script content: ${path}`);
      return data.PrjFile;
    } catch (error) {
      if (error instanceof Error && error.message === `File not found: migrations/${path}`) return null;
      throw error;
    }
  }

  async save(instance: string, token: string, path: string, content: string): Promise<void> {
    const data = await this.gql(
      instance,
      token,
      `mutation($path: String!, $content: String!) {
        PrjFileSave(folder: "migrations", path: $path, content: $content) { success message }
      }`,
      { path, content }
    );
    if (!matches(data, { PrjFileSave: { success: true } })) throw new Error(`Could not save project script: ${path}`);
  }

  async move(instance: string, token: string, oldPath: string, newPath: string): Promise<void> {
    const data = await this.gql(
      instance,
      token,
      `mutation($oldPath: String!, $newPath: String!) {
        PrjFileRename(folder: "migrations", oldPath: $oldPath, newPath: $newPath) { success message }
      }`,
      { oldPath, newPath }
    );
    if (!matches(data, { PrjFileRename: { success: true } })) {
      throw new Error(`Could not mark migration applied: ${oldPath}`);
    }
  }
}

async function applyToInstance(api: MigrationApi, instance: string, token: string, migrations: MigrationPackEntry[]) {
  for (const migration of migrations) {
    try {
      const appliedPath = `applied/${migration.path}`;
      const applied = await api.file(instance, token, appliedPath);
      if (applied !== null) {
        if (applied !== migration.content) {
          throw new Error(`Applied migration differs from release pack: ${migration.path}`);
        }
        continue;
      }
      const pending = await api.file(instance, token, migration.path);
      if (pending !== null && pending !== migration.content) {
        throw new Error(`Pending migration differs from release pack: ${migration.path}`);
      }
      if (pending === null) await api.save(instance, token, migration.path, migration.content);
      const result = await api.gql(instance, token, migration.content);
      if (!matches(result, migration.expect)) {
        throw new Error(`Migration returned an unexpected result: ${migration.path}`);
      }
      await api.move(instance, token, migration.path, appliedPath);
      console.log(`Applied ${migration.path} to ${instance}`);
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      const errorPath = `errors/${migration.path}.md`;
      try {
        const previous = await api.file(instance, token, errorPath);
        await api.save(instance, token, errorPath, `${previous ?? ""}${new Date().toISOString()} ${message}\n`);
      } catch (recordError) {
        const detail = recordError instanceof Error ? recordError.message : String(recordError);
        throw new Error(`${message}; could not record migration error: ${detail}`, { cause: error });
      }
      throw error;
    }
  }
}

export async function runMigrations(options: {
  baseUrl: string;
  rootInstance: string;
  rootKey: string;
  migrations: MigrationPackEntry[];
}): Promise<void> {
  if (!options.rootInstance || !options.rootKey) throw new Error("Root Instance and key are required");
  const api = new MigrationApi(options.baseUrl.replace(/\/+$/, ""));
  const rootToken = await api.exchange(options.rootInstance, `${options.rootInstance}:${options.rootKey}`);
  const root = await api.gql(options.rootInstance, rootToken, "{ Instances { id } }");
  if (!Array.isArray(root.Instances)) throw new Error("Invalid root Instance metadata");
  const failures: string[] = [];
  for (const row of root.Instances) {
    const id = (row as { id?: unknown } | null)?.id;
    if (typeof id !== "string" || !/^[a-z][a-z0-9_]*$/.test(id)) throw new Error("Invalid Instance ID in root listing");
    try {
      const keyData = await api.gql(
        options.rootInstance,
        rootToken,
        "query($id: String!) { InstanceAdminKey(id: $id) }",
        { id }
      );
      if (typeof keyData.InstanceAdminKey !== "string" || !keyData.InstanceAdminKey) {
        throw new Error(`No administrator key returned for ${id}`);
      }
      const token = await api.exchange(id, keyData.InstanceAdminKey);
      const versionData = await api.gql(id, token, "{ SystemVersion { maicro } }");
      const version = (versionData.SystemVersion as { maicro?: unknown } | undefined)?.maicro;
      if (typeof version !== "string") throw new Error(`Invalid mAIcro version for ${id}`);
      versionParts(version);
      const eligible = options.migrations.filter((migration) => compareVersions(migration.version, version) <= 0);
      await applyToInstance(api, id, token, eligible);
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      failures.push(`${id}: ${message}`);
      console.error(`Migration failed for ${id}: ${message}`);
    }
  }
  if (failures.length) throw new Error(`Migrations failed for ${failures.length} Instance(s)`);
}

if (import.meta.main) {
  try {
    if (Deno.args[0] === "--check") {
      const migrations = await loadMigrationPack(Deno.args[1] || "/app/migrations");
      console.log(`Validated ${migrations.length} migration(s)`);
      Deno.exit(0);
    }
    await runMigrations({
      baseUrl: Deno.env.get("MAICRO_MIGRATION_URL") || "http://127.0.0.1:3456",
      rootInstance: Deno.env.get("ROOT_INSTANCE") || "",
      rootKey: Deno.env.get("ROOT_KEY") || "",
      migrations: await loadMigrationPack(Deno.args[0] || "/app/migrations")
    });
  } catch (error) {
    console.error(`Migration run failed: ${error instanceof Error ? error.message : String(error)}`);
    Deno.exitCode = 1;
  }
}
