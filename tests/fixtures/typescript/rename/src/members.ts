export class First {
  step(): number {
    return 1;
  }
}

export class Second {
  step(): number {
    return 2;
  }
}

export const steps = [new First().step(), new Second().step()];
