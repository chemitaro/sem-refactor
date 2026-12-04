import { calculate, Meter } from "./library";

export const helpers = { calculate, Counter: Meter };
export const count: Meter = new Meter(calculate(3));

// Call calculate or construct a Counter.
export const explanation = "calculate and Counter";
