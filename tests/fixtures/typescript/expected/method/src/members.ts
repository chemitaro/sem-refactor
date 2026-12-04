export class First {
  advance(): number {
    return 1;
  }
}

export class Second {
  step(): number {
    return 2;
  }
}

export const steps = [new First().advance(), new Second().step()];
