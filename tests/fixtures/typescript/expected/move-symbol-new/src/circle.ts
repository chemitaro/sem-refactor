import { area } from "./shapes";


export class Circle {
    constructor(readonly radius: number) { }

    area(): number {
        return area(this.radius);
    }
}
