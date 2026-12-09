package shop;

import shop.cart.Cart;

// The fixture's only "test": it runs some paths and leaves others unrun,
// so the JaCoCo report has hits, misses and partial branches.
public final class Main {
    public static void main(String[] args) {
        Cart c = new Cart();
        c.add(250);
        c.add(100);
        if (c.total(false) != 385) {
            throw new AssertionError("total");
        }
        System.out.println("ok " + c.total(false));
    }
}
