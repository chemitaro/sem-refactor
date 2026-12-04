export class Quantity {
  private value = 0;

  get amount(): number {
    return this.value;
  }

  set amount(value: number) {
    this.value = value;
  }
}

const quantity = new Quantity();
quantity.amount = 3;
export const amount = quantity.amount;
