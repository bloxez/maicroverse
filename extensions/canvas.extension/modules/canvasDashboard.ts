/*
 * Dashboard business operations: canvasDashboard (query) loads shared
 * samples and the caller's personal dashboard preferences; saveCanvasDashboard
 * (mutation) saves both atomically. Other personal preferences are untouched.
 * Shared and user revisions detect concurrent saves.
 */
import { z } from "zod";
import { defineModule } from "@maicro/module";

// Shared revision helpers: generated from the same setup source for all operations.
const revisionSchema = z.object({ id: z.string(), version: z.number().int().positive() }).nullable();
async function readRevision(maicro, kind) {
  const data = await maicro.graphql(
    "query Revision($where: canvas_revisionWhereInput!) { rows: canvas_revisions(where: $where) { id uid kind version } }",
    { where: { uid: { eq: kind } } }
  );
  if (!Array.isArray(data.rows) || data.rows.length > 1) throw new Error("Invalid revision");
  const row = data.rows[0];
  if (!row) return null;
  if (row.uid !== kind || !Number.isInteger(row.version) || row.version < 1) {
    throw new Error("Invalid revision");
  }
  return { id: String(row.id), version: row.version };
}
async function coherentLoad(maicro, kind, loadRows) {
  for (let attempt = 0; attempt < 3; attempt++) {
    // A changed revision means the row reads may span two commits, so retry the snapshot.
    const before = await readRevision(maicro, kind);
    const loaded = await loadRows();
    const after = await readRevision(maicro, kind);
    if (JSON.stringify(before) === JSON.stringify(after)) {
      loaded.baseline.revision = after;
      return loaded;
    }
  }
  throw new Error("Data changed while loading; retry");
}
function assertBaseline(baseline, actual, tables) {
  // The baseline contains each loaded row's database ID and normalized values.
  // Check it against the stored rows before using its IDs for updates or deletes.
  if (JSON.stringify(baseline.revision) !== JSON.stringify(actual.revision)) throw new Error("Stale or invalid baseline");
  for (const table of tables) {
    if (Object.keys(baseline[table]).length !== Object.keys(actual[table]).length) throw new Error("Stale or invalid baseline: " + table);
    for (const [key, value] of Object.entries(baseline[table])) {
      if (actual[table][key]?.id !== value.id || actual[table][key]?.json !== value.json) {
        throw new Error("Stale or invalid baseline: " + table);
      }
    }
  }
}
function revisionOperation(kind, revision) {
  // Run this first inside the write transaction: one concurrent save wins and
  // a conflict rolls back every document change. A unique UID guards first creation.
  return revision
    ? { as: "revision", table: "canvas_revisions", op: "update", data: {
        id: revision.id, kind, expected_version: revision.version
      } }
    : { as: "revision", table: "canvas_revisions", op: "add", data: {
        uid: kind, kind
      } };
}
function savedRevision(result) {
  const row = result.results.find((item) => item.as === "revision")?.data?.[0];
  if (!row || row.id == null || !Number.isInteger(row.version) || row.version < 1) throw new Error("Missing saved revision");
  return { id: String(row.id), version: row.version };
}


// Shared identity, row mapping, and reads.
function authorize(context) {
  const user = context.session.user_id == null ? "" : String(context.session.user_id);
  if (!user) throw new Error("Access denied: authenticated user is required");
  return { user, preferenceKind: "dashboard-preferences:" + user };
}
const stableJson = (value) => JSON.stringify(value, (_key, item) =>
  item && typeof item === "object" && !Array.isArray(item)
    ? Object.fromEntries(Object.entries(item).sort(([a], [b]) => a.localeCompare(b)))
    : item
);
async function list(maicro, table, fields) {
  const rows = [];
  for (let page = 1; ; page++) {
    const data = await maicro.graphql(
      "query List($page: PaginationInput!) { rows: " + table + "(page: $page) { " + fields + " } }",
      { page: { page, items: 500 } }
    );
    if (!Array.isArray(data.rows)) throw new Error("Invalid " + table + " response");
    rows.push(...data.rows);
    if (data.rows.length < 500) return rows;
  }
}
function sampleRow(sample, measureId) {
  return {
    uid: sample.id, measure_id: measureId,
    canvas_uid: sample.canvasId, card_uid: sample.cardId || null, measure_uid: sample.measureId,
    title: sample.title, value: sample.value, timestamp: sample.timestamp, tags: sample.tags ?? []
  };
}
async function readDashboard(maicro, user) {
  const [samples, prefData] = await Promise.all([
    list(maicro, "measure_samples",
      "id uid measure_id canvas_uid card_uid measure_uid title value timestamp tags"),
    maicro.graphql("query DashboardPref($id: String!) { rows: user_preferences(where: { user_id: { eq: $id } }) { dashboard_config last_snapshot_time } }", { id: user })
  ]);
  if (!Array.isArray(prefData.rows) || prefData.rows.length > 1) throw new Error("Invalid dashboard preferences");
  const pref = prefData.rows[0];
  const preference = { config: pref?.dashboard_config ?? null, lastSnapshotTime: pref?.last_snapshot_time ?? null };
  const baseline = { samples: {}, preference: stableJson(preference) };
  const snapshots = samples.map((row) => {
    const sample = {
      id: row.uid, measureId: row.measure_uid, value: Number(row.value),
      timestamp: row.timestamp, canvasId: row.canvas_uid, cardId: row.card_uid ?? "",
      title: row.title ?? "", tags: Array.isArray(row.tags) ? row.tags : []
    };
    baseline.samples[row.uid] = {
      id: String(row.id), json: JSON.stringify(sampleRow(sample, row.measure_id == null ? null : String(row.measure_id)))
    };
    return sample;
  });
  snapshots.sort((a, b) => a.timestamp.localeCompare(b.timestamp));
  const documents = !samples.length && !preference.config ? null : {
    snapshots, config: preference.config ?? {
      autoRefresh: false, refreshInterval: 5, defaultTimeRange: "30d", visibleMeasures: [], chartConfigs: {}
    }, lastSnapshotTime: preference.lastSnapshotTime
  };
  return { documents, baseline };
}
async function loadDashboard(maicro, identity) {
  for (let attempt = 0; attempt < 3; attempt++) {
    // Both revisions must remain unchanged while sample and preference rows are read.
    const before = await Promise.all([
      readRevision(maicro, "dashboard"),
      readRevision(maicro, identity.preferenceKind)
    ]);
    const loaded = await readDashboard(maicro, identity.user);
    const after = await Promise.all([
      readRevision(maicro, "dashboard"),
      readRevision(maicro, identity.preferenceKind)
    ]);
    if (JSON.stringify(before) === JSON.stringify(after)) {
      loaded.baseline.revision = after[0];
      loaded.baseline.preferenceRevision = after[1];
      return loaded;
    }
  }
  throw new Error("Dashboard changed while loading; retry");
}

// Query-specific entry point.
const queryModule = defineModule({
  name: "canvasDashboard", version: "1.0.0", operationType: "query",
  description: "Load shared samples and personal dashboard preferences",
  input: z.object({}), output: z.unknown(),
  async execute(_input, { maicro, gql_context }) {
    return await loadDashboard(maicro, authorize(gql_context));
  }
});

// Mutation-specific validation, diffing, and transaction orchestration.
const entry = z.object({ id: z.string(), json: z.string() });
const baselineSchema = z.object({
  samples: z.record(z.string(), entry), preference: z.string(),
  revision: revisionSchema, preferenceRevision: revisionSchema
});
const sampleSchema = z.object({
  id: z.string().min(1), canvasId: z.string().min(1), measureId: z.string().min(1),
  cardId: z.string().optional(), title: z.string(), value: z.number(), timestamp: z.string(),
  tags: z.array(z.string()).optional()
});
const dashboardSchema = z.object({
  snapshots: z.array(sampleSchema), config: z.record(z.string(), z.unknown()), lastSnapshotTime: z.string().nullable()
});
const mutationModule = defineModule({
  name: "saveCanvasDashboard", version: "1.0.0", operationType: "mutation",
  description: "Save dashboard samples and personal preferences atomically",
  input: z.object({ dashboard: z.unknown(), baseline: z.unknown() }), output: z.unknown(),
  async execute({ dashboard, baseline: input }, { maicro, gql_context }) {
    const identity = authorize(gql_context), baseline = baselineSchema.parse(input);
    const current = await loadDashboard(maicro, identity);
    assertBaseline(baseline, current.baseline, ["samples"]);
    if (baseline.preference !== current.baseline.preference ||
        JSON.stringify(baseline.preferenceRevision) !== JSON.stringify(current.baseline.preferenceRevision)) {
      throw new Error("Stale or invalid dashboard preference baseline");
    }
    const data = dashboardSchema.parse(dashboard);
    const measures = await list(maicro, "measures", "id uid");
    const measureIds = new Map(measures.map((row) => [row.uid, String(row.id)]));
    const rows = [], seen = new Set();
    for (const sample of data.snapshots) {
      const measureId = measureIds.get(sample.canvasId + ":" + sample.measureId);
      if (!measureId) throw new Error("Cannot save sample " + sample.id + ": its measure is missing");
      const row = sampleRow(sample, measureId);
      if (seen.has(row.uid)) throw new Error("Duplicate sample id: " + sample.id);
      seen.add(row.uid);
      rows.push(row);
    }
    const changed = rows.filter((row) => baseline.samples[row.uid]?.json !== JSON.stringify(row));
    const removed = Object.entries(baseline.samples).filter(([key]) => !seen.has(key)).map(([, row]) => row.id);
    // Lock both scopes first; the foreign key also rejects a concurrently deleted measure.
    const operations = [
      revisionOperation("dashboard", baseline.revision),
      { ...revisionOperation(identity.preferenceKind, baseline.preferenceRevision), as: "preferenceRevision" }
    ];
    if (changed.length) operations.push({ as: "samples", table: "measure_samples", op: "upsert", data: changed });
    if (removed.length) operations.push({ table: "measure_samples", op: "delete", ids: removed });
    // Only dashboard fields are written, preserving display name and other preferences.
    operations.push({ table: "user_preferences", op: "upsert", data: {
      user_id: identity.user, dashboard_config: data.config, last_snapshot_time: data.lastSnapshotTime
    } });
    const result = await maicro.transaction(operations);
    if (!result.success) throw new Error("Dashboard transaction failed");
    const saved = new Map((result.results.find((item) => item.as === "samples")?.data ?? []).map((row) => [row.uid, String(row.id)]));
    const prefRevision = result.results.find((item) => item.as === "preferenceRevision")?.data?.[0];
    if (!prefRevision || prefRevision.id == null || !Number.isInteger(prefRevision.version)) {
      throw new Error("Missing saved dashboard preference revision");
    }
    const next = {
      samples: {}, revision: savedRevision(result),
      preferenceRevision: { id: String(prefRevision.id), version: prefRevision.version },
      preference: stableJson({ config: data.config, lastSnapshotTime: data.lastSnapshotTime })
    };
    for (const row of rows) {
      const id = saved.get(row.uid) ?? baseline.samples[row.uid]?.id;
      if (!id) throw new Error("Missing saved dashboard sample id: " + row.uid);
      next.samples[row.uid] = { id, json: JSON.stringify(row) };
    }
    return next;
  }
});

export default [queryModule, mutationModule];
