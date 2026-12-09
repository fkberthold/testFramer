package shop.cart;

import java.util.ArrayList;
import java.util.List;
import shop.price.Price;

public final class Cart {
    private final List<Integer> items = new ArrayList<>();

    public void add(int cents) {
        if (cents <= 0) {
            throw new IllegalArgumentException("price must be positive");
        }
        items.add(cents);
    }

    public int total(boolean exempt) {
        int sum = 0;
        for (int c : items) {
            sum += c;
        }
        return Price.withTax(sum, exempt);
    }

    public boolean isEmpty() {
        return items.isEmpty();
    }
}
