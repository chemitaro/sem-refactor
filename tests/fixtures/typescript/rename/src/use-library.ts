import { calculate, Counter } from "./library";

export const helpers = { calculate, Counter };
export const count: Counter = new Counter(calculate(3));

// Call calculate or construct a Counter.
export const explanation = "calculate and Counter";
