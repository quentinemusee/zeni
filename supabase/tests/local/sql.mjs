// Splits a SQL script into statements, so that they can be run one by one: the
// results that precede an error are kept, the error points at a line, and a
// statement can be left out.

const DOLLAR_TAG = /\$(?:[A-Za-z_\u0080-\uffff][A-Za-z0-9_\u0080-\uffff]*)?\$/y;
const WORD = /[A-Za-z0-9_$\u0080-\uffff]/;

/**
 * Knows comments (nested ones too), quoted strings and identifiers, and dollar
 * quotes. `begin atomic` function bodies are not supported: the project does
 * not use them.
 *
 * @param {string} sql
 * @returns {{ text: string, line: number }[]} the statements without their
 *   leading comments, and the line each of them starts on
 */
export function splitStatements(sql) {
  const statements = [];
  let start = -1;
  let i = 0;

  const flush = (end) => {
    if (start < 0) return;
    const line = countLines(sql, start);
    statements.push({ text: sql.slice(start, end).trim(), line });
    start = -1;
  };

  while (i < sql.length) {
    const char = sql[i];
    if (char === "-" && sql[i + 1] === "-") {
      const end = sql.indexOf("\n", i);
      i = end < 0 ? sql.length : end + 1;
    } else if (char === "/" && sql[i + 1] === "*") {
      i = endOfComment(sql, i);
    } else if (char === ";") {
      flush(i);
      i++;
    } else if (/\s/.test(char)) {
      i++;
    } else {
      if (start < 0) start = i;
      i = endOfToken(sql, i);
    }
  }
  flush(sql.length);
  return statements;
}

function endOfToken(sql, i) {
  const char = sql[i];
  if (char === "'") return endOfQuoted(sql, i, false);
  if (char === '"') return endOfQuoted(sql, i, false);
  if (char === "$") {
    DOLLAR_TAG.lastIndex = i;
    const tag = DOLLAR_TAG.exec(sql)?.[0];
    if (tag === undefined) return i + 1;
    const end = sql.indexOf(tag, i + tag.length);
    return end < 0 ? sql.length : end + tag.length;
  }
  if (!WORD.test(char)) return i + 1;
  // A word is read whole, so that a `$` inside it does not open a quote.
  let end = i + 1;
  while (end < sql.length && WORD.test(sql[end])) end++;
  const isEscapeString = sql[end] === "'" && /^e$/i.test(sql.slice(i, end));
  return isEscapeString ? endOfQuoted(sql, end, true) : end;
}

function endOfQuoted(sql, i, backslashEscapes) {
  const quote = sql[i];
  let end = i + 1;
  while (end < sql.length) {
    if (backslashEscapes && sql[end] === "\\") {
      end += 2;
    } else if (sql[end] !== quote) {
      end++;
    } else if (sql[end + 1] === quote) {
      end += 2;
    } else {
      return end + 1;
    }
  }
  return sql.length;
}

function endOfComment(sql, i) {
  let depth = 0;
  while (i < sql.length) {
    if (sql.startsWith("/*", i)) {
      depth++;
      i += 2;
    } else if (sql.startsWith("*/", i)) {
      depth--;
      i += 2;
      if (depth === 0) return i;
    } else {
      i++;
    }
  }
  return i;
}

function countLines(sql, end) {
  let lines = 1;
  for (let i = 0; i < end; i++) if (sql[i] === "\n") lines++;
  return lines;
}
