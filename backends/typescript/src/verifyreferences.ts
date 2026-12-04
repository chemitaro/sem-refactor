import { type Context, openContext } from "./contexts.js";
import type { Engine } from "./engine.js";
import { BackendError } from "./errors.js";
import { type SemanticDiagnostic, TsServer } from "./tsserver.js";

type BrokenReference = {
  status: "broken";
  file: string;
  diagnostic: SemanticDiagnostic;
};
type Verification = BrokenReference | { status: "verified" | "unverified" };

function diagnosticKey({ code, text }: SemanticDiagnostic): string {
  return JSON.stringify([code, text]);
}

function firstNewError(
  before: readonly SemanticDiagnostic[],
  after: readonly SemanticDiagnostic[],
  createsFile: boolean,
): SemanticDiagnostic | undefined {
  const counts = new Map<string, number>();
  for (const diagnostic of before) {
    const key = diagnosticKey(diagnostic);
    counts.set(key, (counts.get(key) ?? 0) + 1);
  }
  const ordered = [...after].sort(
    (a, b) => a.start.line - b.start.line || a.start.offset - b.start.offset,
  );
  for (const diagnostic of ordered) {
    const key = diagnosticKey(diagnostic);
    const count = counts.get(key) ?? 0;
    if (count > 0) {
      counts.set(key, count - 1);
    } else if (
      diagnostic.category === "error" &&
      // tsserver cannot resolve a virtual file in a directory that does not yet exist.
      !(createsFile && (diagnostic.code === 2307 || diagnostic.code === 2792))
    ) {
      return diagnostic;
    }
  }
}

export async function verifyRemainingReferences(
  engine: Engine,
  root: string,
  context: Context,
  files: readonly string[],
  contents: ReadonlyMap<string, string>,
  createsFile: boolean,
): Promise<Verification> {
  let session: TsServer | undefined;
  try {
    const active = await TsServer.start(engine, root);
    session = active;
    const diagnostics = (file: string) =>
      active.request("semanticDiagnosticsSync", {
        file,
        projectFileName: context.projectConfig,
        includeLinePosition: false,
      });
    await openContext(session, context);
    const before = new Map<string, SemanticDiagnostic[]>();
    for (const file of files) before.set(file, await diagnostics(file));
    await session.request("updateOpen", {
      openFiles: Array.from(contents, ([file, fileContent]) => ({
        file,
        fileContent,
        projectRootPath: root,
      })),
    });
    let broken: BrokenReference | undefined;
    for (const file of files) {
      const after = await diagnostics(file);
      const diagnostic = firstNewError(
        before.get(file) ?? [],
        after,
        createsFile,
      );
      if (diagnostic) broken ??= { status: "broken", file, diagnostic };
    }
    return broken ?? { status: "verified" };
  } catch (error) {
    if (
      error instanceof BackendError &&
      (error.code === "ENGINE_ERROR" || error.code === "UNSUPPORTED_ENGINE")
    ) {
      return { status: "unverified" };
    }
    throw error;
  } finally {
    await session?.stop();
  }
}
