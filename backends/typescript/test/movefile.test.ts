import { expect, test } from "vitest";
import { leftoverPatterns } from "../src/movefile.js";

test.each([
  ["src/util.ts", "src/lib/util.ts", false, ["src/util.ts", "src/util"]],
  [
    "src/old/path.ts",
    "lib/old/path.ts",
    false,
    ["src/old/path.ts", "src/old/path"],
  ],
  [
    "src/feature/index.ts",
    "src/fancy/index.ts",
    false,
    [
      "src/feature/index.ts",
      "src/feature/index",
      "feature/index",
      "src/feature",
    ],
  ],
  ["before.ts", "after.ts", false, ["/before.ts", "/before"]],
  ["before", "src/after", true, ["/before"]],
  ["src/feature", "src/components/feature", true, ["src/feature"]],
])("finds leftover terms for %s -> %s", (from, to, directory, expected) => {
  expect(leftoverPatterns(from, to, directory)).toEqual(expected);
});
