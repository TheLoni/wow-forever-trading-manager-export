using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;

internal sealed class SavedVariables
{
    private static readonly Regex TokenPattern = new Regex(
        "\\G(?:\\s+|--[^\\r\\n]*|\"(?:[^\"\\\\]|\\\\.)*\"|-?[0-9]+|[A-Za-z_][A-Za-z_0-9]*|[={}\\[\\],;])");
    private static readonly Regex EscapePattern = new Regex(@"\\([0-9]{1,3}|.)");
    private readonly string source;
    private int offset;
    private string token;

    internal SavedVariables(string text)
    {
        source = text;
        Advance();
    }

    private void Advance()
    {
        while (offset < source.Length)
        {
            Match match = TokenPattern.Match(source, offset);
            if (!match.Success)
                throw new FormatException("Unexpected data at character " + (offset + 1) + ".");
            offset += match.Length;
            if (!String.IsNullOrWhiteSpace(match.Value) && !match.Value.StartsWith("--", StringComparison.Ordinal))
            {
                token = match.Value;
                return;
            }
        }
        token = null;
    }

    private void Expect(string expected)
    {
        if (token != expected)
            throw new FormatException("Expected '" + expected + "' in SavedVariables.");
        Advance();
    }

    private static string Decode(string value)
    {
        return EscapePattern.Replace(value.Substring(1, value.Length - 2), match =>
        {
            string escape = match.Groups[1].Value;
            switch (escape)
            {
                case "n": return "\n";
                case "r": return "\r";
                case "t": return "\t";
                case "\"": return "\"";
                case "\\": return "\\";
            }
            int code;
            if (Int32.TryParse(escape, NumberStyles.None, CultureInfo.InvariantCulture, out code) && code <= 255)
                return ((char)code).ToString();
            throw new FormatException("Unsupported Lua string escape.");
        });
    }

    private object Value(int depth)
    {
        string value = token;
        if (value == null || depth > 12)
            throw new FormatException("Missing or deeply nested value.");
        Advance();
        if (value == "{")
        {
            var table = new Dictionary<object, object>();
            long implicitIndex = 1;
            while (token != "}")
            {
                object key;
                if (token == "[")
                {
                    Advance();
                    key = Value(depth + 1);
                    if (!(key is string) && !(key is long))
                        throw new FormatException("Invalid Lua table key.");
                    Expect("]");
                    Expect("=");
                }
                else
                    key = implicitIndex++;
                if (table.ContainsKey(key))
                    throw new FormatException("Duplicate Lua table key.");
                table.Add(key, Value(depth + 1));
                if (token == "," || token == ";")
                    Advance();
                else if (token != "}")
                    throw new FormatException("Missing Lua table separator.");
            }
            Advance();
            return table;
        }
        if (value.StartsWith("\"", StringComparison.Ordinal))
            return Decode(value);
        long number;
        if (Int64.TryParse(value, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out number))
            return number;
        if (value == "nil") return null;
        if (value == "true") return true;
        if (value == "false") return false;
        throw new FormatException("Unsupported content. Select the addon's SavedVariables file.");
    }

    internal Dictionary<object, object> Read()
    {
        Expect("TradingManagerExportDB");
        Expect("=");
        var root = Value(0) as Dictionary<object, object>;
        if (root == null || token != null)
            throw new FormatException("Unexpected content outside the saved table.");
        return root;
    }
}

internal static class Converter
{
    private const string Title = "WoW Sales CSV Converter";
    private static readonly CultureInfo Culture = CultureInfo.CurrentCulture;
    private static readonly string[] Columns = {
        "product", "quantity", "unit_copper", "gross_copper", "fee_copper",
        "deposit_copper", "incoming_copper", "captured_at_utc", "export_id", "row_id"
    };

    private static object Get(Dictionary<object, object> table, object key)
    {
        object value;
        table.TryGetValue(key, out value);
        return value;
    }

    private static long Whole(object value, string field, long minimum = 0)
    {
        if (!(value is long) || (long)value < minimum)
            throw new FormatException("Invalid or missing " + field + ".");
        return (long)value;
    }

    private static string OptionalAmount(Dictionary<object, object> sale, string field)
    {
        object value = Get(sale, field);
        return value == null ? "" : Whole(value, field).ToString(Culture);
    }

    private static string SafeProduct(string name)
    {
        if (String.IsNullOrWhiteSpace(name))
            throw new FormatException("Missing product name.");
        if ("=+@-".IndexOf(name.TrimStart()[0]) >= 0 || "\t\r\n".IndexOf(name[0]) >= 0)
            return "'" + name;
        return name;
    }

    private static string[] ConvertSale(object capture, long version, string exportId, long index)
    {
        var sale = capture as Dictionary<object, object>;
        if (sale == null || (Get(sale, "invoice_type") as string) != "seller")
            throw new FormatException("Expected a completed sale.");
        long quantity = Whole(Get(sale, "quantity"), "quantity", 1);
        long gross = Whole(Get(sale, version == 1 ? "bid_copper" : "gross_copper"), "gross sale price");
        long stamp = Whole(Get(sale, "captured_at_epoch"), "capture time");
        return new[] {
            SafeProduct(Get(sale, "item_name") as string),
            quantity.ToString(Culture),
            ((decimal)gross / quantity).ToString(Culture),
            gross.ToString(Culture),
            OptionalAmount(sale, "fee_copper"),
            OptionalAmount(sale, "deposit_copper"),
            OptionalAmount(sale, "incoming_copper"),
            DateTimeOffset.FromUnixTimeSeconds(stamp).ToString("o", CultureInfo.InvariantCulture),
            exportId ?? "",
            exportId == null ? "" : index.ToString(CultureInfo.InvariantCulture)
        };
    }

    private static string CsvLine(string[] cells)
    {
        return String.Join(Culture.TextInfo.ListSeparator,
            Array.ConvertAll(cells, cell => "\"" + cell.Replace("\"", "\"\"") + "\""));
    }

    private static string Export(string input, out int count)
    {
        if (new FileInfo(input).Length > 64L * 1024 * 1024)
            throw new FormatException("Select a SavedVariables file under 64 MiB.");
        var root = new SavedVariables(File.ReadAllText(input, new UTF8Encoding(false, true))).Read();
        long version = Whole(Get(root, "schema_version"), "export version", 1);
        var lines = new List<string> { CsvLine(Columns) };
        if (version == 3)
        {
            var sales = Get(root, "sales") as Dictionary<object, object>;
            if (sales == null)
                throw new FormatException("Invalid sales list.");
            string exportId = Get(root, "export_id") as string;
            for (long index = 1; index <= sales.Count; index++)
                lines.Add(CsvLine(ConvertSale(Get(sales, index), version, exportId, index)));
        }
        else if (version == 1 || version == 2)
            lines.Add(CsvLine(ConvertSale(Get(root, "last_capture"), version, null, 0)));
        else
            throw new FormatException("Unknown export version.");
        count = lines.Count - 1;
        if (count == 0)
            throw new FormatException("No completed sales in this file.");

        string folder = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "Export");
        Directory.CreateDirectory(folder);
        string date = DateTime.Now.ToString("yyyy-MM-dd_HHmmssfff", CultureInfo.InvariantCulture);
        string output = Path.Combine(folder, "sales_" + date + ".csv");
        using (var stream = new FileStream(output, FileMode.CreateNew, FileAccess.Write, FileShare.None))
        using (var writer = new StreamWriter(stream, new UTF8Encoding(true)))
            foreach (string line in lines)
                writer.WriteLine(line);
        return output;
    }

    [STAThread]
    private static int Main(string[] args)
    {
        bool interactive = args.Length == 0;
        try
        {
            string input;
            if (interactive)
            {
                Application.EnableVisualStyles();
                using (var picker = new OpenFileDialog())
                {
                    picker.Title = "Select the saved TradingManagerExport.lua file";
                    picker.Filter = "Trading Manager Export (TradingManagerExport.lua)|TradingManagerExport.lua";
                    picker.CheckFileExists = true;
                    if (picker.ShowDialog() != DialogResult.OK)
                        return 0;
                    input = picker.FileName;
                }
            }
            else if (args.Length == 2 && args[0] == "--input")
                input = args[1];
            else
                return 2;

            int count;
            string output = Export(input, out count);
            if (interactive)
                MessageBox.Show("Exported " + count + " sales to:\r\n" + output, Title);
            return 0;
        }
        catch (Exception error)
        {
            if (interactive)
                MessageBox.Show(error.Message, Title, MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
