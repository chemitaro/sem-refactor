export class Quantity {
  private value = 0;

  get total(): number {
    return this.value;
  }

  set total(value: number) {
    this.value = value;
  }
}

const quantity = new Quantity();
quantity.total = 3;
export const amount = quantity.total;
