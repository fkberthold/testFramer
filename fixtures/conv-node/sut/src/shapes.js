// Sizes of flat shapes.

/** The area of a rectangle, width times height. */
export function area(rect) {
  return rect.width * rect.height;
}

/** The distance around a rectangle, twice width plus height. */
export function perimeter(rect) {
  return 2 * (rect.width + rect.height);
}
