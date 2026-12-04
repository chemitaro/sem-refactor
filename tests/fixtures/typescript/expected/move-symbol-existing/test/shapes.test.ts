import { Circle } from "../src/shapes";
import { area } from "@/geometry";
import { Circle as AliasCircle } from "@/shapes";
import { area as aliasArea } from "@/geometry";

export const areas = [area(1), aliasArea(2)];
export const circles = [new Circle(1), new AliasCircle(2)];
