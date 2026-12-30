// Runs the pgTAP tests without Docker: applies every migration to an in-memory
// Supabase database (see supabase.mjs), then runs the test files one after the
// other, as `supabase test db` does.
//
//   npm ci --prefix supabase/tests/local            once
//   node supabase/tests/local/run.mjs               every test file
//   node supabase/tests/local/run.mjs bud sharing   the files whose name
//                                                   contains one of the words
//
// Exits with 1 when a migration fails, a test fails, a file stops on an error
// or does not run exactly the tests it planned.

import { readdir, readFile } from "node:fs/promises";
import { basename, join } from "node:path";
import { fileURLToPath } from "node:url";

import { connectAs, createSupabase, runScript } from "./supabase.mjs";

const SUPABASE = fileURLToPath(new URL("../..", import.meta.url));
const MIGRATIONS = join(SUPABASE, "migrations");
const TESTS = join(SUPABASE, "tests", "database");

/** The names of the SQL files of a folder, in the order they apply. */
async function sqlFiles(folder, suffix) {
  const names = await readdir(folder);
  return names.filter((name) => name.endsWith(suffix)).sort();
}

/**
 * Applies the migrations, each in its own transaction like the CLI: all of
 * them, or those whose name passes `applies`.
 */
export async function migrate(db, applies = () => true) {
  await connectAs(db, "postgres");
  for (const name of (await sqlFiles(MIGRATIONS, ".sql")).filter(applies)) {
    const sql = await readFile(join(MIGRATIONS, name), "utf8");
    try {
      await db.exec("begin");
      await runScript(db, sql);
      await db.exec("commit");
    } catch (error) {
      throw new Error(`migrations/${name}${describeError(error)}`);
    }
  }
}

/** Runs one test file and leaves the database as it was. */
export async function runTestFile(db, path) {
  const sql = await readFile(path, "utf8");
  const output = [];
  const startedAt = performance.now();
  let error = null;
  try {
    await connectAs(db, "postgres");
    await runScript(db, sql, (rows) => {
      for (const row of rows) output.push(...row.map(String));
    });
  } catch (cause) {
    error = describeError(cause);
  }
  // The files end with a rollback; one that stopped half-way did not reach it.
  await db.exec("rollback");
  return {
    name: basename(path),
    ...readTap(output),
    error,
    milliseconds: Math.round(performance.now() - startedAt),
  };
}

/** Counts the tests of a TAP output and collects what went wrong. */
export function readTap(output) {
  let planned = null;
  let run = 0;
  let failing = false;
  const failures = [];
  for (const line of output.flatMap((text) => text.split("\n"))) {
    const plan = /^1\.\.(\d+)/.exec(line);
    const test = /^(not )?ok (\d+)/.exec(line);
    if (plan) {
      planned = Number(plan[1]);
    } else if (test) {
      run++;
      failing = test[1] !== undefined && !/# (TODO|SKIP)\b/i.test(line);
      if (failing) failures.push(line);
    } else if (failing && line.startsWith("#")) {
      failures.push(line);
    }
  }
  return { planned, run, failures };
}

function describeError(error) {
  const details = [error.detail, error.hint, error.where].filter(Boolean);
  const place = error.line === undefined ? "" : `:${error.line}`;
  return [`${place}: ${error.message}`, ...details].join("\n    ");
}

function report({ name, planned, run, failures, error, milliseconds }) {
  const problems = [...failures];
  if (error !== null) problems.push(`stopped at ${name}${error}`);
  if (planned !== run) problems.push(`planned ${planned} tests but ran ${run}`);
  const passed = problems.length === 0;
  const status = passed ? "ok    " : "FAILED";
  console.log(`${status} ${name.padEnd(36)} ${run} tests, ${milliseconds} ms`);
  for (const problem of problems) console.log(`    ${problem}`);
  return passed;
}

async function main(words) {
  const names = (await sqlFiles(TESTS, ".test.sql")).filter(
    (name) => words.length === 0 || words.some((word) => name.includes(word)),
  );
  if (names.length === 0) {
    console.error(`No test file matches ${words.join(", ")}`);
    return false;
  }

  const startedAt = performance.now();
  const db = await createSupabase();
  await migrate(db);
  const seconds = () => ((performance.now() - startedAt) / 1000).toFixed(1);
  console.log(`Database migrated in ${seconds()} s`);

  let failed = 0;
  let tests = 0;
  for (const name of names) {
    const result = await runTestFile(db, join(TESTS, name));
    if (!report(result)) failed++;
    tests += result.run;
  }
  await db.close();
  console.log(
    `${names.length} files, ${tests} tests, ${failed} failed files, ${seconds()} s`,
  );
  return failed === 0;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  try {
    if (!(await main(process.argv.slice(2)))) process.exitCode = 1;
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
