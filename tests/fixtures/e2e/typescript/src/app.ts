import { Cart } from "./inventory/cart";
import { suffix } from "./labels";
import { describe } from "./labels";

export const message = describe(new Cart("tea").item) + suffix;
