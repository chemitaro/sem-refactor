import { compute, Counter } from "./library";

export const helpers = { calculate: compute, Counter };
export const count: Counter = new Counter(compute(3));

// Call calculate or construct a Counter.
export const explanation = "calculate and Counter";
