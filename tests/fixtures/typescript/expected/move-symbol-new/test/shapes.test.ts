import { area } from "../src/shapes";
import { Circle } from "@/circle";
import { area as aliasArea } from "@/shapes";
import { Circle as AliasCircle } from "@/circle";

export const areas = [area(1), aliasArea(2)];
export const circles = [new Circle(1), new AliasCircle(2)];
