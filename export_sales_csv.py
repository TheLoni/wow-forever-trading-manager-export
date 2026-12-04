"""Convert TradingManagerExport SavedVariables to a local CSV without executing Lua."""

import argparse
import csv
import re
from datetime import datetime, timezone
from decimal import Decimal
from pathlib import Path


TOKEN = re.compile(r'\s+|--[^\r\n]*|"(?:[^"\\]|\\.)*"|-?\d+|[A-Za-z_][A-Za-z_0-9]*|[={}\[\],;]')
ESCAPE = re.compile(r'\\(\d{1,3}|.)')


def decode_string(token):
    escapes = {"n": "\n", "r": "\r", "t": "\t", '"': '"', "\\": "\\"}

    def replace(match):
        value = match[1]
        if value.isascii() and value.isdecimal() and int(value) <= 255:
            return chr(int(value))
        if value in escapes:
            return escapes[value]
        raise ValueError("Unsupported Lua string escape")

    return ESCAPE.sub(replace, token[1:-1])


class SavedVariables:
    def __init__(self, source):
        self.source = source
        self.position = 0
        self.current = None
        self.advance()

    def advance(self):
        while self.position < len(self.source):
            match = TOKEN.match(self.source, self.position)
            if not match:
                raise ValueError(f"Unexpected data at character {self.position + 1}")
            self.position = match.end()
            token = match[0]
            if not token.isspace() and not token.startswith("--"):
                self.current = token
                return
        self.current = None

    def expect(self, token):
        if self.current != token:
            raise ValueError(f"Expected {token}, got {self.current!r}")
        self.advance()

    def value(self, depth=0):
        token = self.current
        if token is None or depth > 12:
            raise ValueError("Missing or deeply nested value")
        if token == "{":
            self.advance()
            table = {}
            implicit = 1
            while self.current != "}":
                if self.current == "[":
                    self.advance()
                    key = self.value(depth + 1)
                    if type(key) not in (str, int):
                        raise ValueError("Unsupported table key")
                    self.expect("]")
                    self.expect("=")
                else:
                    key = implicit
                    implicit += 1
                if key in table:
                    raise ValueError("Duplicate table key")
                table[key] = self.value(depth + 1)
                if self.current in (",", ";"):
                    self.advance()
                elif self.current != "}":
                    raise ValueError("Missing table separator")
            self.expect("}")
            return table
        self.advance()
        if token.startswith('"'):
            return decode_string(token)
        if re.fullmatch(r"-?\d+", token):
            return int(token)
        if token in {"true", "false", "nil"}:
            return {"true": True, "false": False, "nil": None}[token]
        raise ValueError(f"Unsupported Lua value {token!r}")

    def read(self):
        self.expect("TradingManagerExportDB")
        self.expect("=")
        root = self.value()
        if self.current is not None or not isinstance(root, dict):
            raise ValueError("Unexpected content outside the saved table")
        return root


FIELDS = (
    "product", "quantity", "unit_copper", "gross_copper", "fee_copper",
    "deposit_copper", "incoming_copper", "captured_at_utc", "client_build", "export_id", "row_id",
)


def whole(value, field, minimum=0, optional=False):
    if optional and value is None:
        return None
    if type(value) is not int or value < minimum:
        raise ValueError(f"Invalid {field}")
    return value


def csv_rows(root):
    version = root.get("schema_version")
    if version == 3:
        sales = root.get("sales")
        if not isinstance(sales, dict) or set(sales) != set(range(1, len(sales) + 1)):
            raise ValueError("Invalid sales list")
        captures = [sales[index] for index in range(1, len(sales) + 1)]
    elif version in (1, 2):
        captures = [root.get("last_capture")]
    else:
        raise ValueError("Unknown export schema")

    export_id = root.get("export_id") if version == 3 else None
    for row_id, capture in enumerate(captures, 1):
        if not isinstance(capture, dict) or capture.get("invoice_type") != "seller":
            raise ValueError("Expected a completed sale")
        name = capture.get("item_name")
        if not isinstance(name, str) or not name.strip():
            raise ValueError("Missing item name")
        if name.lstrip().startswith(("=", "+", "-", "@")) or name.startswith(("\t", "\r", "\n")):
            name = "'" + name
        quantity = whole(capture.get("quantity"), "quantity", 1)
        gross = whole(
            capture.get("bid_copper" if version == 1 else "gross_copper"), "gross_copper"
        )
        stamp = whole(capture.get("captured_at_epoch"), "capture timestamp")
        yield (
            name, quantity, str(Decimal(gross) / Decimal(quantity)), gross,
            *(whole(capture.get(field), field, optional=True)
              for field in ("fee_copper", "deposit_copper", "incoming_copper")),
            datetime.fromtimestamp(stamp, timezone.utc).isoformat(),
            capture.get("client_build", ""),
            export_id or "", row_id if export_id else "",
        )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("saved_variables", type=Path)
    parser.add_argument("csv_file", type=Path)
    args = parser.parse_args()
    try:
        if args.saved_variables.stat().st_size > 64 * 1024 * 1024:
            raise ValueError("SavedVariables file exceeds 64 MiB")
        rows = list(csv_rows(SavedVariables(args.saved_variables.read_text(encoding="utf-8-sig")).read()))
        if not rows:
            raise ValueError("No completed sales in the selected export")
        with args.csv_file.open("x", encoding="utf-8-sig", newline="") as output:
            writer = csv.writer(output)
            writer.writerow(FIELDS)
            writer.writerows(rows)
    except (OSError, ValueError, OverflowError) as error:
        parser.exit(1, f"{error}\n")
    print(f"Exported {len(rows)} sales to {args.csv_file}")


if __name__ == "__main__":
    main()
