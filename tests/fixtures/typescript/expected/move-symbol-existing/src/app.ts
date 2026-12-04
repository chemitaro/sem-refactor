import { Circle as RelativeCircle } from "./shapes";
import { area } from "./geometry";
import { Circle } from "@/shapes";
import { area as aliasArea } from "./geometry";
import { barrelArea, Circle as BarrelCircle } from "./index";

export const areas = [area(1), aliasArea(2), barrelArea(3)];
export const circles = [new RelativeCircle(1), new Circle(2), new BarrelCircle(3)];
