#!/usr/bin/env python3
"""Quotations in a register's new rows that are not in the record of the operator's words.

  check_quotes.py --register FILE --record FILE --from L128 [--min 12]

Rows are table lines that start `| L<n> |`; blocks start `**L<n> ·` and run to the next block or
heading. Every straight-quoted string of --min characters or more in the rows and blocks numbered
--from or later is looked up in the record, whitespace collapsed. Exit 1 if any is missing: read
each, since a quoted UI label or log line is not the operator's and need not be there.
"""
import argparse
import re
import sys

ROW = re.compile(r"^\| ([A-Z]+)(\d+) \|")
BLOCK = re.compile(r"^\*\*([A-Z]+)(\d+) ·")
QUOTED = re.compile(r'"([^"\n]+)"')


def squash(text):
    return " ".join(text.split())


def new_text(lines, prefix, first):
    """(id, text) of every row and block numbered `first` or later."""
    found, block = [], None
    for line in lines:
        row = ROW.match(line)
        if row and row.group(1) == prefix and int(row.group(2)) >= first:
            found.append((f"{prefix}{row.group(2)} row", line))
        head = BLOCK.match(line)
        if head:
            block = None
            if head.group(1) == prefix and int(head.group(2)) >= first:
                block = f"{prefix}{head.group(2)} block"
        elif line.startswith("#"):
            block = None
        if block:
            found.append((block, line))
    return found


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--register", required=True)
    parser.add_argument("--record", required=True)
    parser.add_argument("--from", dest="first", required=True, help="first new row id, e.g. L128")
    parser.add_argument("--min", type=int, default=12)
    args = parser.parse_args()
    start = re.fullmatch(r"([A-Z]+)(\d+)", args.first)
    if not start:
        sys.exit("--from wants a row id such as L128")
    with open(args.record, encoding="utf-8") as handle:
        record = squash(handle.read())
    with open(args.register, encoding="utf-8") as handle:
        lines = handle.read().split("\n")
    texts = new_text(lines, start.group(1), int(start.group(2)))
    if not texts:
        sys.exit(f"no row or block numbered {args.first} or later in {args.register}")
    seen, missing, checked = set(), [], 0
    for where, text in texts:
        for quote in QUOTED.findall(text):
            quote = squash(quote)
            if len(quote) < args.min or (where, quote) in seen:
                continue
            seen.add((where, quote))
            checked += 1
            if quote not in record:
                missing.append((where, quote))
    for where, quote in missing:
        print(f"NOT IN RECORD  {where}: \"{quote}\"")
    print(f"QUOTES: {checked} checked, {len(missing)} not in the record")
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
