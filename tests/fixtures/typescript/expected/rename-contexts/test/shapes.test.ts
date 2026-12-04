import { surface, Circle } from "../src/shapes";
import { surface as aliasArea, Circle as AliasCircle } from "@/shapes";

export const areas = [surface(1), aliasArea(2)];
export const circles = [new Circle(1), new AliasCircle(2)];
