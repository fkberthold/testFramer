# colsum

colsum adds up one column of a CSV file and prints the total.

```sh
$ colsum -c amount testdata/sales.csv
42.50
```

## Build

Go 1.22 or later.

```sh
go build -o colsum .
go test ./...
```

## Usage

```
colsum -c COLUMN [-d DELIM] [-p PLACES] [-skip-bad] [FILE...]
```

colsum reads each FILE, or standard input when there's no FILE or a FILE
is `-`. The first line of each input is a header that names the columns.
Values are decimal numbers such as `12`, `-3.5` or `1e3`. Spaces around
names and values are ignored.

| Flag | Meaning |
|---|---|
| `-c COLUMN` | header name of the column to add up. Required. |
| `-d DELIM` | field delimiter, one character. Default `,`. |
| `-p PLACES` | decimal places in the total. Default 2. |
| `-skip-bad` | skip values that aren't numbers instead of failing |
| `-h` | print the flags and exit 0 |

With `-skip-bad`, colsum adds up the values that are numbers, says on
standard error how many it skipped, and exits 0.

With several files, colsum adds up all of them. When one fails, colsum
reports it, adds up the rest, prints that total and exits with the code
for the first failure. A file that fails adds nothing to the total.

```sh
$ colsum -c amount testdata/sales.csv testdata/refunds.csv
40.00
```

## Exit codes

| Code | Meaning |
|---|---|
| 0 | the total printed |
| 1 | a value isn't a number, or a line isn't valid CSV |
| 2 | usage error: a bad flag, no `-c`, or no column with that name |
| 3 | a file can't be opened or read |
