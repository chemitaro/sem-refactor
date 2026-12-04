import { util } from "../src/util";
import { util as aliasUtil } from "@/util";

declare const vi: { mock(path: string): void };
vi.mock("../src/util");

export const result = [util, aliasUtil];
