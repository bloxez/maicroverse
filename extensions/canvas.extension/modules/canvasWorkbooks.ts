/*
 * Workbook business operations: canvasWorkbooks (query) loads workbooks and pages;
 * saveCanvasWorkbooks (mutation) saves the complete collection.
 * Shared helpers map rows and check revision before and after each load.
 * Save validates the baseline and commits revision CAS, upserts, and
 * removed page/book deletions together. Reload and retry on conflict.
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


// Shared workbook mapping, validation, and reads.
const pageSchema = z.object({
  pageNumber: z.number(), title: z.string(), description: z.string(),
  leftContent: z.string(), rightContent: z.string(), videoUrl: z.string().optional()
});
const workbookSchema = z.object({
  id: z.string(), title: z.string(), author: z.string(),
  description: z.string().optional(), publishedYear: z.number().optional(),
  publishedDate: z.string().optional(), version: z.string().optional(),
  level: z.enum(["beginner", "intermediate", "advanced"]).optional(),
  estimatedMinutes: z.number().optional(), sourceUrl: z.string().optional(),
  archived: z.boolean().optional(), tags: z.array(z.string()).optional(),
  series: z.string().optional(), videoUrl: z.string().optional(), canvasId: z.string().optional(),
  seedKey: z.string().optional(), pages: z.array(pageSchema)
}).passthrough();

function bookRow(book) {
  return {
    uid: book.id, title: book.title,
    description: book.description ?? "", author: book.author ?? "",
    published_year: book.publishedYear ?? null, published_date: book.publishedDate ?? null,
    version: book.version ?? null, level: book.level ?? null, estimated_minutes: book.estimatedMinutes ?? null,
    source_url: book.sourceUrl ?? null, archived: book.archived ?? false, tags: book.tags ?? [],
    series: book.series ?? null, video_url: book.videoUrl ?? null, canvas_uid: book.canvasId ?? null,
    seed_key: book.seedKey ?? null
  };
}
function pageRow(book, page, bookId) {
  return {
    uid: book.id + ":" + page.pageNumber, workbook_id: bookId,
    workbook_uid: book.id, page_number: page.pageNumber, title: page.title ?? "",
    description: page.description ?? "", left_content: page.leftContent ?? "",
    right_content: page.rightContent ?? "", video_url: page.videoUrl ?? null
  };
}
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
async function load(maicro) {
  const [books, pages] = await Promise.all([
    list(maicro, "workbooks",
      "id uid title description author published_year published_date version level estimated_minutes source_url archived tags series video_url canvas_uid seed_key"),
    list(maicro, "workbook_pages",
      "id uid workbook_uid page_number title description left_content right_content video_url")
  ]);
  const byId = new Map();
  const dbIds = new Map();
  const documents = books.map((row) => {
    const id = row.uid;
    dbIds.set(id, row.id);
    const book = {
      id, title: row.title, description: row.description ?? "", author: row.author ?? "",
      ...(row.published_year != null ? { publishedYear: row.published_year } : {}),
      ...(row.published_date ? { publishedDate: row.published_date } : {}),
      ...(row.version ? { version: row.version } : {}),
      ...(["beginner", "intermediate", "advanced"].includes(row.level) ? { level: row.level } : {}),
      ...(row.estimated_minutes != null ? { estimatedMinutes: row.estimated_minutes } : {}),
      ...(row.source_url ? { sourceUrl: row.source_url } : {}),
      ...(row.archived ? { archived: true } : {}),
      ...(Array.isArray(row.tags) && row.tags.length ? { tags: row.tags } : {}),
      ...(row.series ? { series: row.series } : {}),
      ...(row.video_url ? { videoUrl: row.video_url } : {}),
      ...(row.canvas_uid ? { canvasId: row.canvas_uid } : {}),
      ...(row.seed_key ? { seedSet: "workbook-demo", seedKey: row.seed_key, seedVersion: 1 } : {}),
      pages: []
    };
    byId.set(id, book);
    return book;
  });
  for (const row of pages) {
    const book = byId.get(row.workbook_uid);
    if (!book) continue;
    book.pages.push({
      pageNumber: row.page_number, title: row.title ?? "", description: row.description ?? "",
      leftContent: row.left_content ?? "", rightContent: row.right_content ?? "",
      ...(row.video_url ? { videoUrl: row.video_url } : {})
    });
  }
  for (const book of documents) book.pages.sort((a, b) => a.pageNumber - b.pageNumber);
  const baseline = { books: {}, pages: {} };
  for (const row of books) {
    const book = byId.get(row.uid);
    baseline.books[row.uid] = { id: String(row.id), json: JSON.stringify(bookRow(book)) };
  }
  for (const row of pages) {
    const book = byId.get(row.workbook_uid);
    const page = book?.pages.find((item) => item.pageNumber === row.page_number);
    if (page) baseline.pages[row.uid] = {
      id: String(row.id), json: JSON.stringify(pageRow(book, page, dbIds.get(book.id)))
    };
  }
  return { documents: documents.length ? documents : null, baseline };
}

// Query-specific entry point.
const queryModule = defineModule({
  name: "canvasWorkbooks", version: "1.0.0", operationType: "query",
  description: "Load all workbooks and their pages",
  input: z.object({}), output: z.unknown(),
  async execute(_input, { maicro }) {
    return await coherentLoad(maicro, "workbooks", () => load(maicro));
  }
});

// Mutation-specific validation and transaction orchestration.
const entrySchema = z.object({ id: z.string(), json: z.string() });
const baselineSchema = z.object({ books: z.record(z.string(), entrySchema), pages: z.record(z.string(), entrySchema), revision: revisionSchema });
const mutationModule = defineModule({
  name: "saveCanvasWorkbooks", version: "1.0.0", operationType: "mutation",
  description: "Save workbook and page changes atomically",
  input: z.object({ workbooks: z.unknown(), baseline: z.unknown() }),
  output: z.unknown(),
  async execute({ workbooks, baseline: baselineInput }, { maicro }) {
    const baseline = baselineSchema.parse(baselineInput);
    const current = await coherentLoad(maicro, "workbooks", () => load(maicro));
    assertBaseline(baseline, current.baseline, ["books", "pages"]);
    const operations = [revisionOperation("workbooks", baseline.revision)], bookRows = [], pageRows = [];
    const bookUids = new Set(), pageUids = new Set();
    for (const [index, book] of z.array(workbookSchema).parse(workbooks).entries()) {
      const row = bookRow(book), previous = baseline.books[row.uid];
      if (bookUids.has(row.uid)) throw new Error("Duplicate workbook id: " + book.id);
      bookUids.add(row.uid);
      const alias = "book" + index;
      if (!previous || previous.json !== JSON.stringify(row)) {
        operations.push({ as: alias, table: "workbooks", op: "upsert", data: row });
      }
      const id = previous?.id ?? "$ref:" + alias + ".id";
      bookRows.push({ row, id, alias });
      for (const page of book.pages) {
        const pageData = pageRow(book, page, id);
        if (pageUids.has(pageData.uid)) throw new Error("Duplicate workbook page: " + pageData.uid);
        pageUids.add(pageData.uid);
        pageRows.push(pageData);
      }
    }
    const changedPages = pageRows.filter((row) => baseline.pages[row.uid]?.json !== JSON.stringify(row));
    if (changedPages.length) operations.push({ as: "pages", table: "workbook_pages", op: "upsert", data: changedPages });
    const removedPages = Object.entries(baseline.pages).filter(([key]) => !pageUids.has(key)).map(([, row]) => row.id);
    const removedBooks = Object.entries(baseline.books).filter(([key]) => !bookUids.has(key)).map(([, row]) => row.id);
    // Pages must be deleted before their parent workbooks.
    if (removedPages.length) operations.push({ table: "workbook_pages", op: "delete", ids: removedPages });
    if (removedBooks.length) operations.push({ table: "workbooks", op: "delete", ids: removedBooks });
    const result = await maicro.transaction(operations);
    if (!result.success) throw new Error("Workbook transaction failed");
    const results = new Map(result.results.filter((item) => item.as).map((item) => [item.as, item.data]));
    const next = { books: {}, pages: {}, revision: savedRevision(result) };
    const ids = new Map();
    for (const { row, id, alias } of bookRows) {
      const savedId = id.startsWith("$ref:") ? results.get(alias)?.[0]?.id : id;
      if (savedId == null) throw new Error("Missing saved workbook id: " + row.uid);
      ids.set(row.uid, String(savedId));
      next.books[row.uid] = { id: String(savedId), json: JSON.stringify(row) };
    }
    const savedPages = new Map((results.get("pages") ?? []).map((row) => [row.uid, row.id]));
    for (const row of pageRows) {
      const bookId = ids.get(row.workbook_uid);
      if (!bookId) throw new Error("Missing page workbook id: " + row.workbook_uid);
      const normalized = { ...row, workbook_id: bookId };
      const id = savedPages.get(row.uid) ?? baseline.pages[row.uid]?.id;
      if (id == null) throw new Error("Missing saved page id: " + row.uid);
      next.pages[row.uid] = { id: String(id), json: JSON.stringify(normalized) };
    }
    return next;
  }
});

// Export both operations from one shared implementation.
export default [queryModule, mutationModule];
