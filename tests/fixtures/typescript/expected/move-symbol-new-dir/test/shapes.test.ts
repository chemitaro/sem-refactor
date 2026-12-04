import { area } from "../src/shapes";
import { Circle } from "@/models/circle";
import { area as aliasArea } from "@/shapes";
import { Circle as AliasCircle } from "@/models/circle";

export const areas = [area(1), aliasArea(2)];
export const circles = [new Circle(1), new AliasCircle(2)];
