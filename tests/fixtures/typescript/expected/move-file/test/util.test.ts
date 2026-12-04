import { util } from "../src/lib/util";
import { util as aliasUtil } from "@/lib/util";

declare const vi: { mock(path: string): void };
vi.mock("../src/util");

export const result = [util, aliasUtil];
