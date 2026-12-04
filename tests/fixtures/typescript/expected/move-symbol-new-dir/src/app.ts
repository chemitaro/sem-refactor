import { area } from "./shapes";
import { Circle as RelativeCircle } from "./models/circle";
import { area as aliasArea } from "@/shapes";
import { Circle } from "./models/circle";
import { barrelArea, Circle as BarrelCircle } from "./index";

export const areas = [area(1), aliasArea(2), barrelArea(3)];
export const circles = [new RelativeCircle(1), new Circle(2), new BarrelCircle(3)];
