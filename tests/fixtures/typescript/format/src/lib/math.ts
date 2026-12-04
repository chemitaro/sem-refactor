export function add(a: number, b: number): number {
  return a + b;
}

export function mul(a: number, b: number): number {
  if (a !== 0) {
    if (b !== 0) {
      return a * b;
    }
  }

  return 0;
}
