/** Helpers of the tests. */

/** What [run] logs as warnings and errors, kept out of the console. */
export async function logsOf(run: () => Promise<unknown>): Promise<string[]> {
  const lines: string[] = [];
  const { error, warn } = console;
  console.error = console.warn = (...parts: unknown[]) => lines.push(parts.join(" "));
  try {
    await run();
  } finally {
    console.error = error;
    console.warn = warn;
  }
  return lines;
}
