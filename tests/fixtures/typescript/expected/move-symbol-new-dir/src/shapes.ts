import { PI } from "./constants";
import { Circle } from "./models/circle";

/** Returns the area enclosed by a circle. */
export function area(radius: number): number {
  return PI * radius ** 2;
}

export const unit = 1, double = 2;

export default function describe(circle: Circle): string {
  return `Circle with area ${circle.area()}`;
}
