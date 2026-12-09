// Money parsing and splitting. All amounts are whole cents.

const AMOUNT = /^(\d+)(?:\.(\d{1,2}))?$/;

// Return the cents in a string like "12.34". Throw a RangeError otherwise.
export function parseAmount(text: string): number {
  const match = AMOUNT.exec(text);
  if (match === null) {
    throw new RangeError(`not an amount: ${JSON.stringify(text)}`);
  }
  const [, dollars, cents = "0"] = match;
  return Number(dollars) * 100 + Number(cents.padEnd(2, "0"));
}

export function formatAmount(cents: number): string {
  const rest = String(cents % 100).padStart(2, "0");
  return `${Math.floor(cents / 100)}.${rest}`;
}

// Split a total into shares that differ by at most one cent. The leftover
// cents go to the first shares, so the shares always add up to the total.
export function split(totalCents: number, people: number): number[] {
  if (!Number.isInteger(people) || people < 1) {
    throw new RangeError("people must be a whole number of at least 1");
  }
  const base = Math.floor(totalCents / people);
  const extra = totalCents % people;
  return Array.from({ length: people }, (_, i) => (i < extra ? base + 1 : base));
}
