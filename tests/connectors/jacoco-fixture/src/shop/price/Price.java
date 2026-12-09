package shop.price;

public final class Price {
    private Price() {}

    public static int withTax(int cents, boolean exempt) {
        if (exempt) {
            return cents;
        }
        return cents + cents / 10;
    }

    public static int discount(int cents, int percent) {
        if (percent < 0 || percent > 100) {
            throw new IllegalArgumentException("percent out of range");
        }
        return cents - cents * percent / 100;
    }
}
