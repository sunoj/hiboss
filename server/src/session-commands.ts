// The commands an agent offers in a session: validation, storage and the canonical message text.
// Exports SessionCommand, parseCommands, commandsStatement, readCommands, commandBody, MAX_COMMAND_ARGS.
// Depends on D1 only; names and descriptions are agent-written plain text.

export interface SessionCommand {
  readonly name: string;
  readonly description: string;
  readonly input?: { readonly hint: string; readonly required: boolean };
}

export const MAX_COMMAND_ARGS = 4000;
const MAX_COMMANDS = 20;
const NAME = /^[a-z][a-z0-9_-]{0,31}$/;
const CONTROL = /[\u0000-\u001f\u007f-\u009f\u2028\u2029]/;

/** Returns the normalized list, or a message naming the first bad field; a bad list is refused whole. */
export function parseCommands(value: unknown): SessionCommand[] | string {
  if (!Array.isArray(value)) return 'commands must be an array';
  if (value.length > MAX_COMMANDS) return `commands holds at most ${MAX_COMMANDS} entries`;
  const parsed: SessionCommand[] = [];
  for (const [index, entry] of value.entries()) {
    const command = parseCommand(entry, `commands[${index}]`);
    if (typeof command === 'string') return command;
    if (parsed.some((other) => other.name === command.name)) return `commands[${index}].name repeats ${command.name}`;
    parsed.push(command);
  }
  return parsed;
}

function parseCommand(value: unknown, at: string): SessionCommand | string {
  if (!isRecord(value)) return `${at} must be an object`;
  if (typeof value.name !== 'string' || !NAME.test(value.name)) return `${at}.name must match ${NAME.source}`;
  const description = line(value.description, 100);
  if (!description) return `${at}.description must be one line of 1-100 characters`;
  if (value.input === undefined || value.input === null) return { name: value.name, description };
  if (!isRecord(value.input)) return `${at}.input must be an object`;
  const hint = line(value.input.hint, 60);
  if (!hint) return `${at}.input.hint must be one line of 1-60 characters`;
  const required = value.input.required ?? false;
  if (typeof required !== 'boolean') return `${at}.input.required must be a boolean`;
  return { name: value.name, description, input: { hint, required } };
}

function line(value: unknown, max: number): string | null {
  if (typeof value !== 'string' || CONTROL.test(value)) return null;
  const text = value.trim();
  return text && [...text].length <= max ? text : null;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

/** Replaces the session's whole list; the caller has checked that the agent owns the session. */
export function commandsStatement(db: D1Database, sessionId: string, commands: SessionCommand[]): D1PreparedStatement {
  if (commands.length === 0) return db.prepare('DELETE FROM session_commands WHERE session_id = ?').bind(sessionId);
  return db.prepare(`INSERT INTO session_commands (session_id, commands) VALUES (?, ?)
    ON CONFLICT(session_id) DO UPDATE SET commands = excluded.commands, updated_at = datetime('now')`)
    .bind(sessionId, JSON.stringify(commands));
}

export async function readCommands(db: D1Database, sessionId: string): Promise<SessionCommand[]> {
  const row = await db.prepare('SELECT commands FROM session_commands WHERE session_id = ?')
    .bind(sessionId).first<{ commands: string }>();
  return row ? JSON.parse(row.commands) as SessionCommand[] : [];
}

/** The message text for an invocation. Clients sign it, and agents recompute it from the signed action. */
export function commandBody(name: string, args: string): string {
  return args ? `/${name} ${args}` : `/${name}`;
}
