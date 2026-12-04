import { afterEach, beforeEach, expect, test, vi } from "vitest";
import {
  backendTimeoutEnv,
  initializeDeadline,
  requestTimeout,
} from "../src/deadline.js";

beforeEach(() => vi.useFakeTimers({ toFake: ["performance"] }));
afterEach(() => {
  initializeDeadline("");
  vi.unstubAllEnvs();
  vi.useRealTimers();
});

test.each([
  undefined,
  "",
  "0",
  "-2",
  "1.5",
  "no",
  "01500",
])("uses the default timeout for %j", (value) => {
  vi.stubEnv(backendTimeoutEnv, value);
  initializeDeadline();
  expect(requestTimeout()).toBe(100_000);
});

test.each([
  ["1500", 2500],
  ["200000", 201_000],
  ["99999999999999", 2_147_483_647],
])("derives the request timeout from %s ms", (value, expected) => {
  initializeDeadline(value);
  expect(requestTimeout()).toBe(expected);
});
