package main

import (
	"encoding/csv"
	"errors"
	"fmt"
	"io"
	"math"
	"strconv"
	"strings"
)

// ErrNoColumn means the header has no column with the name asked for.
var ErrNoColumn = errors.New("no column named")

// BadValueError reports a value that isn't a number.
type BadValueError struct {
	Line  int
	Value string
}

func (e *BadValueError) Error() string {
	return fmt.Sprintf("line %d: %q isn't a number", e.Line, e.Value)
}

// Result is what one input added up to.
type Result struct {
	Sum     float64
	Rows    int
	Skipped int
}

// Sum adds up the named column of delimited text whose first line is a
// header. Spaces around names and values are ignored. With skipBad, a value
// that isn't a number is counted in Skipped instead of failing.
func Sum(r io.Reader, column string, delim rune, skipBad bool) (Result, error) {
	cr := csv.NewReader(r)
	cr.Comma = delim
	cr.FieldsPerRecord = -1
	header, err := cr.Read()
	if errors.Is(err, io.EOF) {
		return Result{}, fmt.Errorf("%w %q: no header line", ErrNoColumn, column)
	}
	if err != nil {
		return Result{}, err
	}
	idx := -1
	for i, name := range header {
		if strings.TrimSpace(name) == column {
			idx = i
			break
		}
	}
	if idx < 0 {
		return Result{}, fmt.Errorf("%w %q", ErrNoColumn, column)
	}

	var res Result
	for {
		rec, err := cr.Read()
		if errors.Is(err, io.EOF) {
			return res, nil
		}
		if err != nil {
			return Result{}, err
		}
		value := ""
		if idx < len(rec) {
			value = strings.TrimSpace(rec[idx])
		}
		v, err := strconv.ParseFloat(value, 64)
		if err != nil || math.IsNaN(v) || math.IsInf(v, 0) {
			if skipBad {
				res.Skipped++
				continue
			}
			line, _ := cr.FieldPos(0)
			return Result{}, &BadValueError{Line: line, Value: value}
		}
		res.Sum += v
		res.Rows++
	}
}
