import { PI } from "./constants";

/** Returns the area enclosed by a circle. */
export function surface(radius: number): number {
  return PI * radius ** 2;
}

export class Circle {
  constructor(readonly radius: number) {}

  area(): number {
    return surface(this.radius);
  }
}

export const unit = 1, double = 2;

export default function describe(circle: Circle): string {
  return `Circle with area ${circle.area()}`;
}
