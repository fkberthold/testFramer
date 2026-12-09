package main

import (
	"errors"
	"strings"
	"testing"
)

func TestSumAddsTheNamedColumn(t *testing.T) {
	in := "date,item,amount\n2025-06-02,coffee,12.50\n2025-06-02,tea,8\n"
	got, err := Sum(strings.NewReader(in), "amount", ',', false)
	if err != nil {
		t.Fatal(err)
	}
	if got.Sum != 20.5 || got.Rows != 2 {
		t.Errorf("got %+v, want sum 20.5 over 2 rows", got)
	}
}

func TestSumIgnoresSpaces(t *testing.T) {
	in := "item , amount\ncoffee,  1.25 \n"
	got, err := Sum(strings.NewReader(in), "amount", ',', false)
	if err != nil {
		t.Fatal(err)
	}
	if got.Sum != 1.25 {
		t.Errorf("got sum %v, want 1.25", got.Sum)
	}
}

func TestSumTakesAnotherDelimiter(t *testing.T) {
	in := "item;amount\ncoffee;2\ntea;3\n"
	got, err := Sum(strings.NewReader(in), "amount", ';', false)
	if err != nil {
		t.Fatal(err)
	}
	if got.Sum != 5 {
		t.Errorf("got sum %v, want 5", got.Sum)
	}
}

func TestSumRejectsAValueThatIsntANumber(t *testing.T) {
	in := "item,amount\ncoffee,2\ntea,n/a\n"
	_, err := Sum(strings.NewReader(in), "amount", ',', false)
	var bad *BadValueError
	if !errors.As(err, &bad) {
		t.Fatalf("got error %v, want a BadValueError", err)
	}
	if bad.Line != 3 || bad.Value != "n/a" {
		t.Errorf("got %+v, want line 3 value n/a", bad)
	}
}

func TestSumRejectsAMissingValue(t *testing.T) {
	in := "item,amount\ncoffee\n"
	_, err := Sum(strings.NewReader(in), "amount", ',', false)
	var bad *BadValueError
	if !errors.As(err, &bad) || bad.Value != "" {
		t.Fatalf("got error %v, want a BadValueError for an empty value", err)
	}
}

func TestSumReportsAnUnknownColumn(t *testing.T) {
	_, err := Sum(strings.NewReader("item,amount\ncoffee,2\n"), "price", ',', false)
	if !errors.Is(err, ErrNoColumn) {
		t.Fatalf("got error %v, want ErrNoColumn", err)
	}
}

func TestSumCanSkipBadValues(t *testing.T) {
	in := "item,amount\ncoffee,2\ntea,n/a\nmuffin,3\n"
	got, err := Sum(strings.NewReader(in), "amount", ',', true)
	if err != nil {
		t.Fatal(err)
	}
	if got.Sum != 5 || got.Rows != 2 || got.Skipped != 1 {
		t.Errorf("got %+v, want sum 5 over 2 rows with 1 skipped", got)
	}
}
