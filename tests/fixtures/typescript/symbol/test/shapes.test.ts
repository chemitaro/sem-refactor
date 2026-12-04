import { area, Circle } from "../src/shapes";
import { area as aliasArea, Circle as AliasCircle } from "@/shapes";

export const areas = [area(1), aliasArea(2)];
export const circles = [new Circle(1), new AliasCircle(2)];
