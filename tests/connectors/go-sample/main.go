// Command colsum adds up one column of a CSV file and prints the total.
package main

import (
	"encoding/csv"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
)

// Exit codes. README.md lists them for users.
const (
	exitOK       = 0
	exitBadValue = 1
	exitUsage    = 2
	exitNoInput  = 3
)

func main() {
	os.Exit(run(os.Args[1:], os.Stdin, os.Stdout, os.Stderr))
}

func run(args []string, stdin io.Reader, stdout, stderr io.Writer) int {
	fs := flag.NewFlagSet("colsum", flag.ContinueOnError)
	fs.SetOutput(stderr)
	column := fs.String("c", "", "header name of the column to add up (required)")
	delim := fs.String("d", ",", "field delimiter, one character")
	places := fs.Int("p", 2, "decimal places in the total")
	skipBad := fs.Bool("skip-bad", false, "skip values that aren't numbers instead of failing")
	fs.Usage = func() {
		fmt.Fprintln(stderr, "usage: colsum -c COLUMN [flags] [FILE...]")
		fs.PrintDefaults()
	}
	if err := fs.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return exitOK
		}
		return exitUsage
	}
	sep := []rune(*delim)
	switch {
	case *column == "":
		return usageError(stderr, "-c is required")
	case len(sep) != 1:
		return usageError(stderr, "-d takes one character")
	case *places < 0:
		return usageError(stderr, "-p can't be negative")
	}

	names := fs.Args()
	if len(names) == 0 {
		names = []string{"-"}
	}
	var total Result
	status := exitOK
	for _, name := range names {
		res, code := sumInput(name, stdin, stderr, *column, sep[0], *skipBad)
		total.Sum += res.Sum
		total.Rows += res.Rows
		total.Skipped += res.Skipped
		status = code
	}
	if total.Skipped > 0 {
		fmt.Fprintf(stderr, "colsum: skipped values: %d\n", total.Skipped)
		// Still fail, so a scheduled job notices the bad values.
		if status == exitOK {
			status = exitBadValue
		}
	}
	fmt.Fprintf(stdout, "%.*f\n", *places, total.Sum)
	return status
}

func usageError(stderr io.Writer, msg string) int {
	fmt.Fprintf(stderr, "colsum: %s\n", msg)
	return exitUsage
}

// sumInput adds up one input, where "-" means standard input. It reports a
// problem on stderr and returns the exit code for it.
func sumInput(name string, stdin io.Reader, stderr io.Writer, column string, delim rune, skipBad bool) (Result, int) {
	in, label := stdin, "standard input"
	if name != "-" {
		f, err := os.Open(name)
		if err != nil {
			fmt.Fprintf(stderr, "colsum: %v\n", err)
			return Result{}, exitNoInput
		}
		defer f.Close()
		in, label = f, name
	}
	res, err := Sum(in, column, delim, skipBad)
	if err == nil {
		return res, exitOK
	}
	fmt.Fprintf(stderr, "colsum: %s: %v\n", label, err)
	var badValue *BadValueError
	var badCSV *csv.ParseError
	switch {
	case errors.Is(err, ErrNoColumn):
		return Result{}, exitUsage
	case errors.As(err, &badValue), errors.As(err, &badCSV):
		return Result{}, exitBadValue
	default:
		return Result{}, exitNoInput
	}
}
