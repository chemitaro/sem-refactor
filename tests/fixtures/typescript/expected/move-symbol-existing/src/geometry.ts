import { PI } from "./constants";

export const origin = { x: 0, y: 0 };
/** Returns the area enclosed by a circle. */

export function area(radius: number): number {
    return PI * radius ** 2;
}
