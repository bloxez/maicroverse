import { deepStrictEqual as assertEquals, ok as assert, rejects as assertRejects } from "node:assert/strict";
import { loadMigrationPack, runMigrations } from "./migrate.ts";

const migration = {
  version: "0.1.120",
  path: "migration-0.1.120/01.storage-audit.gql",
  retrySafe: true as const,
  content: "mutation EnableStorageAudit { DbSetTableMetadata }",
  expect: { DbSetTableMetadata: "maicro_sys_files" }
};

function harness() {
  const originalFetch = globalThis.fetch;
  const files = new Map([
    ["alpha", new Map<string, string>()],
    ["beta", new Map<string, string>()]
  ]);
  const executions: string[] = [];
  let failingInstance = "";
  let version = "0.1.120";
  const instanceVersions = new Map<string, string>();
  let instanceIds = ["alpha", "beta"];
  // The mock has no asynchronous I/O but must implement fetch's Promise interface.
  // deno-lint-ignore require-await
  globalThis.fetch = async (input, init) => {
    const url = new URL(String(input));
    const instance = url.pathname.split("/")[2];
    const body = JSON.parse(String(init?.body)) as {
      query?: string;
      variables?: Record<string, string>;
      adminKey?: string;
    };
    if (url.pathname.endsWith("/auth/admin/exchange")) {
      assertEquals(body.adminKey, instance === "root" ? "root:root-secret" : `${instance}-secret`);
      return Response.json({ token: `${instance}-token` });
    }
    assertEquals(new Headers(init?.headers).get("Authorization"), `Bearer ${instance}-token`);
    const query = body.query ?? "";
    const vars = body.variables ?? {};
    if (query.includes("SystemVersion")) {
      if (instance === "root") return Response.json({ errors: [{ message: "Permission denied" }] });
      return Response.json({ data: { SystemVersion: { maicro: instanceVersions.get(instance) ?? version } } });
    }
    if (query.includes("Instances")) return Response.json({ data: { Instances: instanceIds.map((id) => ({ id })) } });
    if (query.includes("InstanceAdminKey")) return Response.json({ data: { InstanceAdminKey: `${vars.id}-secret` } });
    const store = files.get(instance);
    if (!store) throw new Error(`Unexpected instance ${instance}`);
    if (query.includes("PrjFile(")) {
      if (!store.has(vars.path)) {
        return Response.json({ errors: [{ message: `File not found: migrations/${vars.path}` }] });
      }
      return Response.json({ data: { PrjFile: store.get(vars.path) } });
    }
    if (query.includes("PrjFileSave")) {
      store.set(vars.path, vars.content);
      return Response.json({ data: { PrjFileSave: { success: true } } });
    }
    if (query.includes("PrjFileRename")) {
      const content = store.get(vars.oldPath);
      if (content === undefined || store.has(vars.newPath)) throw new Error("Invalid rename");
      store.delete(vars.oldPath);
      store.set(vars.newPath, content);
      return Response.json({ data: { PrjFileRename: { success: true } } });
    }
    if (query === migration.content) {
      executions.push(instance);
      if (instance === failingInstance) return Response.json({ errors: [{ message: "Migration failed" }] });
      return Response.json({ data: { DbSetTableMetadata: "maicro_sys_files" } });
    }
    throw new Error(`Unexpected query: ${query}`);
  };
  return {
    files,
    executions,
    fail(instance: string) {
      failingInstance = instance;
    },
    setVersion(value: string) {
      version = value;
    },
    setInstanceVersion(instance: string, value: string) {
      instanceVersions.set(instance, value);
    },
    setInstances(ids: string[]) {
      instanceIds = ids;
    },
    close() {
      globalThis.fetch = originalFetch;
    }
  };
}

Deno.test("migration runner gates versions, tracks each Instance, and skips applied scripts", async () => {
  const h = harness();
  try {
    const future = { ...migration, version: "0.1.121", path: "migration-0.1.121/01.future.gql" };
    const options = {
      baseUrl: "http://localhost:3456",
      rootInstance: "root",
      rootKey: "root-secret",
      migrations: [migration, future]
    };
    await runMigrations(options);
    await runMigrations(options);
    assertEquals(h.executions, ["alpha", "beta"]);
    for (const files of h.files.values()) {
      assertEquals(files.get(`applied/${migration.path}`), migration.content);
      assertEquals(files.has(migration.path), false);
      assertEquals(files.has(future.path), false);
    }
    h.setVersion("0.1.119");
    await runMigrations(options);
    assertEquals(h.executions, ["alpha", "beta"]);
  } finally {
    h.close();
  }
});

Deno.test("migration versions are checked independently for each Instance", async () => {
  const h = harness();
  try {
    h.setInstanceVersion("alpha", "0.1.119");
    const options = {
      baseUrl: "http://localhost:3456",
      rootInstance: "root",
      rootKey: "root-secret",
      migrations: [migration]
    };
    await runMigrations(options);
    assertEquals(h.executions, ["beta"]);
    assertEquals(h.files.get("alpha")?.size, 0);
    h.setInstanceVersion("alpha", "invalid");
    await assertRejects(() => runMigrations(options), /Migrations failed for 1 Instance/);
    assertEquals(h.executions, ["beta"]);
    h.setInstances([]);
    await runMigrations(options);
  } finally {
    h.close();
  }
});

Deno.test("migration failures remain pending, are recorded, and retry independently", async () => {
  const h = harness();
  try {
    const options = {
      baseUrl: "http://localhost:3456",
      rootInstance: "root",
      rootKey: "root-secret",
      migrations: [migration]
    };
    h.fail("alpha");
    await assertRejects(() => runMigrations(options), /Migrations failed for 1 Instance/);
    assertEquals(h.files.get("alpha")?.get(migration.path), migration.content);
    assert((h.files.get("alpha")?.get(`errors/${migration.path}.md`) ?? "").includes("Migration failed"));
    assertEquals(h.files.get("beta")?.get(`applied/${migration.path}`), migration.content);
    h.fail("");
    await runMigrations(options);
    assertEquals(h.executions, ["alpha", "beta", "alpha"]);
    assertEquals(h.files.get("alpha")?.get(`applied/${migration.path}`), migration.content);
  } finally {
    h.close();
  }
});

Deno.test("migration runner refuses to overwrite a locally modified pending or applied script", async () => {
  const h = harness();
  try {
    h.files.get("alpha")?.set(migration.path, "user content");
    h.files.get("beta")?.set(`applied/${migration.path}`, "different history");
    await assertRejects(
      () =>
        runMigrations({
          baseUrl: "http://localhost:3456",
          rootInstance: "root",
          rootKey: "root-secret",
          migrations: [migration]
        }),
      /Migrations failed for 2 Instance/
    );
    assertEquals(h.executions, []);
    assertEquals(h.files.get("alpha")?.get(migration.path), "user content");
    assertEquals(h.files.get("beta")?.get(`applied/${migration.path}`), "different history");
  } finally {
    h.close();
  }
});

Deno.test("migration manifest rejects traversal and duplicate paths", async () => {
  const dir = await Deno.makeTempDir({ prefix: "maicro-migration-test-" });
  try {
    await Deno.writeTextFile(
      `${dir}/manifest.json`,
      JSON.stringify({
        migrations: [{
          version: "0.1.120",
          path: "migration-0.1.120/../secret.gql",
          retrySafe: true,
          expect: { ok: true }
        }]
      })
    );
    await assertRejects(() => loadMigrationPack(dir), /Invalid or duplicate/);
    await Deno.mkdir(`${dir}/migration-0.1.120`);
    await Deno.writeTextFile(`${dir}/migration-0.1.120/test.gql`, "mutation { ok }");
    const item = { version: "0.1.120", path: "migration-0.1.120/test.gql", retrySafe: true, expect: { ok: true } };
    await Deno.writeTextFile(`${dir}/manifest.json`, JSON.stringify({ migrations: [item, item] }));
    await assertRejects(() => loadMigrationPack(dir), /Invalid or duplicate/);
  } finally {
    await Deno.remove(dir, { recursive: true });
  }
});

Deno.test("migration folders match manifest versions and execute in version and filename order", async () => {
  const dir = await Deno.makeTempDir({ prefix: "maicro-migration-versions-" });
  try {
    const entries = [
      { version: "0.1.10", path: "migration-0.1.10/02.second.gql", retrySafe: true, expect: { ok: true } },
      { version: "0.1.9", path: "migration-0.1.9/01.first.gql", retrySafe: true, expect: { ok: true } },
      { version: "0.1.10", path: "migration-0.1.10/01.first.gql", retrySafe: true, expect: { ok: true } }
    ];
    await Deno.mkdir(`${dir}/migration-0.1.9`);
    await Deno.mkdir(`${dir}/migration-0.1.10`);
    for (const entry of entries) await Deno.writeTextFile(`${dir}/${entry.path}`, "mutation { ok }");
    await Deno.writeTextFile(`${dir}/manifest.json`, JSON.stringify({ migrations: entries }));
    assertEquals((await loadMigrationPack(dir)).map((item) => item.path), [
      entries[1].path,
      entries[2].path,
      entries[0].path
    ]);

    for (const path of ["migration-0.1.9/01.first.gql", "migration-0001/01.first.gql"]) {
      await Deno.writeTextFile(
        `${dir}/manifest.json`,
        JSON.stringify({ migrations: [{ ...entries[0], path }] })
      );
      await assertRejects(() => loadMigrationPack(dir), /Invalid or duplicate/);
    }
  } finally {
    await Deno.remove(dir, { recursive: true });
  }
});

Deno.test("migration pack rejects scripts missing from the manifest", async () => {
  const dir = await Deno.makeTempDir({ prefix: "maicro-migration-unregistered-" });
  try {
    await Deno.mkdir(`${dir}/migration-0.1.120`);
    await Deno.writeTextFile(`${dir}/migration-0.1.120/01.unregistered.gql`, "mutation { ok }");
    await Deno.writeTextFile(`${dir}/manifest.json`, JSON.stringify({ migrations: [] }));
    await assertRejects(() => loadMigrationPack(dir), /Unregistered or invalid migration file/);
  } finally {
    await Deno.remove(dir, { recursive: true });
  }
});
