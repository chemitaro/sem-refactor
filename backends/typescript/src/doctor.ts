import { relative } from "node:path";
import {
  type Engine,
  engineBoundary,
  isWithin,
  resolveEngine,
  supportsNode,
} from "./engine.js";
import { BackendError } from "./errors.js";
import type { RequestFor } from "./request.js";
import { discoverConfigs, findPluginDeclarations } from "./tsconfig.js";

type Check =
  | { id: string; status: "ok"; message: string }
  | { id: string; status: "warning" | "error"; message: string; hint: string };

const nodeHint = "Install Node.js 20 or later.";
const installHint =
  "Install typescript 5.1–6.x in the target project (e.g. `npm install -D typescript@6`).";
const versionHint =
  "Use typescript >=5.1 <7 (TypeScript 7 native builds do not ship lib/tsserver.js).";
const pluginsHint =
  "Commands stop on projects whose tsconfig declares compilerOptions.plugins.";
const configHint =
  "Fix the tsconfig so that `tsc --showConfig -p <tsconfig>` succeeds; commands stop until then.";

export async function doctor({
  root,
  options,
}: RequestFor<"doctor">): Promise<Check[]> {
  const message = `Node.js v${process.versions.node}`;
  const node: Check = supportsNode(process.versions.node)
    ? { id: "node", status: "ok", message }
    : { id: "node", status: "error", message, hint: nodeHint };

  let engine: Engine | undefined;
  let tsserver: Check;
  try {
    engine = resolveEngine(root);
    const boundary = isWithin(root, engine.tsserverPath)
      ? root
      : engineBoundary(root);
    tsserver = {
      id: "tsserver",
      status: "ok",
      message: `${relative(boundary, engine.tsserverPath)} (TypeScript ${engine.version})`,
    };
  } catch (error) {
    const details = error instanceof BackendError ? error.details : {};
    const hint =
      details.reason === "node_version"
        ? nodeHint
        : details.reason === "version" || details.reason === "tsserver_missing"
          ? versionHint
          : installHint;
    const found = [details.version, details.path].filter(
      (entry) => typeof entry === "string",
    );
    tsserver = {
      id: "tsserver",
      status: "error",
      hint,
      message: [
        String(error instanceof Error ? error.message : error),
        ...found,
      ].join(" "),
    };
  }

  const configs = discoverConfigs(root, options.tsconfigs);
  const tsconfig: Check = configs.length
    ? { id: "tsconfig", status: "ok", message: configs.join(", ") }
    : {
        id: "tsconfig",
        status: "warning",
        message: "No TypeScript configuration found",
        hint: "Add a tsconfig.json or jsconfig.json to the target project.",
      };
  const plugins = await checkPlugins(engine, root, configs);
  return [node, tsserver, tsconfig, plugins];
}

async function checkPlugins(
  engine: Engine | undefined,
  root: string,
  configs: string[],
): Promise<Check> {
  const id = "tsconfig_plugins";
  if (engine === undefined) {
    return {
      id,
      status: "warning",
      message: "skipped: tsserver is not available",
      hint: installHint,
    };
  }
  try {
    const declarations = await findPluginDeclarations(engine, root, configs);
    if (!declarations.length)
      return { id, status: "ok", message: "No plugin declarations found" };
    const message = declarations
      .map(
        (config) =>
          `${config.tsconfig}: ${config.verified ? config.plugins.join(", ") : config.error}`,
      )
      .join("; ");
    const hint = declarations.some((config) => config.verified)
      ? pluginsHint
      : configHint;
    return { id, status: "warning", message, hint };
  } catch (error) {
    return { id, status: "warning", message: String(error), hint: configHint };
  }
}
