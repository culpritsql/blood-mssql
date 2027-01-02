using System.Data;
using System.Data.Common;
using System.Data.SqlTypes;
using Microsoft.Data.SqlTypes;

internal static partial class ContractChecks
{
    private static void TypedMatrix()
    {
        foreach (string original in new[] { "Numeric", "Nullable", "Unicode", "MixedText" })
            Require(RowWorkload.For(original).Behavior == CommandBehavior.Default);
        foreach (string large in new[] { "UnicodeMax", "BinaryMax", "UnicodePlp", "BinaryPlp" })
            Require(RowWorkload.For(large).Behavior == CommandBehavior.SequentialAccess);
        foreach (string unknown in new[] { "", "bit", "NUMBER", "Other", "DateTime ", "NullableXml", "NullableNullableInt" })
            Reject(() => RowWorkload.For(unknown));
        TypeMetadata();
        Numbers();
        DatesAndTimes();
        BinaryValues();
        Strings();
        MixedColumns();
    }

    private static long ConsumeTyped(TypedRows contract, params DataTable[] tables)
    {
        using var reader = new DataTableReader(tables);
        return contract.ConsumeRows(reader);
    }

    private static void CheckPair<T>(string name, T first, T second, int rows = 16_384, params T[] corrupt)
    {
        var contract = TypedRows.For(name);
        Require(RowWorkload.For(name).Rows == rows);
        // Preserve the supplied CLR values. DataTable otherwise applies its
        // own SQL conversions when editing INullable columns such as vectors.
        using var data = Columns(typeof(object));
        bool nullable = name.StartsWith("Nullable", StringComparison.Ordinal);
        for (int n = 1; n <= rows; n++)
            data.Rows.Add(n, nullable && n % 4 == 2 ? DBNull.Value : n % 2 == 1 ? first : second);
        long expected = (long)rows * (rows + 1) / 2 + 3L * rows / 2;
        Require(ConsumeTyped(contract, data) == expected);
        if (nullable)
        {
            data.Rows[1][1] = second!;
            Reject(() => ConsumeTyped(contract, data));
            data.Rows[1][1] = DBNull.Value;
        }
        var last = data.Rows[rows - 1];
        last[1] = first!;
        Reject(() => ConsumeTyped(contract, data));
        foreach (T value in corrupt)
        {
            last[1] = value!;
            Reject(() => ConsumeTyped(contract, data));
        }
        last[1] = second!;
        data.Rows[0][1] = DBNull.Value;
        Reject(() => ConsumeTyped(contract, data));
    }

    private static void CheckScalar<T>(string name, T first, T second, params T[] corrupt)
    {
        CheckPair(name, first, second, corrupt: corrupt);
        CheckPair("Nullable" + name, first, second, corrupt: corrupt);
    }

    private static void Numbers()
    {
        CheckScalar("Bit", true, false);
        CheckScalar<byte>("TinyInt", 7, 251);
        CheckScalar<short>("SmallInt", -12_345, 23_456);
        CheckScalar("Int", -123_456_789, 1_234_567_890);
        CheckScalar("BigInt", -1_234_567_890_123L, 4_567_890_123_456L);
        CheckPair("Variant", -123_456_789, 1_234_567_890);
        CheckScalar("Real", -123.125f, 456.5f, corrupt: [float.BitIncrement(456.5f)]);
        CheckScalar("Float", -1_234_567.625, 987_654.125, corrupt: [double.BitDecrement(987_654.125)]);
        CheckPair("Decimal", -12345.6250m, 98765.1250m);
        CheckPair("Decimal38", SqlDecimal.Parse("-123456789012345678901234567890.12345678"),
            SqlDecimal.Parse("234567890123456789012345678901.23456789"),
            corrupt: [SqlDecimal.Parse("234567890123456789012345678901.23456788")]);
        CheckScalar("SmallMoney", -123.1250m, 5432.8750m);
        CheckScalar("Money", -1234567.6250m, 987654.1250m);
        CheckPair("Guid", new Guid("00112233-4455-6677-8899-aabbccddeeff"),
            new Guid("fedcba98-7654-3210-0123-456789abcdef"));
        CheckPair("Vector", Vector(1, -2, 3.5f, 0), Vector(-0.125f, 8, 2, 4.25f),
            corrupt: [Vector(-0.125f, 8, 2), Vector(-0.125f, 8, 2, 4.5f)]);
    }

    private static SqlVector<float> Vector(params float[] values) => new(values);

    private static void DatesAndTimes()
    {
        var first = new DateTime(2000, 2, 29, 1, 2, 3, 125);
        var second = new DateTime(2024, 12, 31, 21, 22, 23, 875);
        CheckPair("Date", first.Date, second.Date);
        CheckPair("Time", first.TimeOfDay, second.TimeOfDay, corrupt: [second.TimeOfDay + TimeSpan.FromTicks(1)]);
        CheckPair("DateTime2", first, second, corrupt: [second.AddTicks(-1)]);
        var offset = new DateTimeOffset(second, new TimeSpan(-3, -30, 0));
        CheckPair("DateTimeOffset", new DateTimeOffset(first, new TimeSpan(5, 30, 0)), offset,
            corrupt: [offset.ToUniversalTime(), offset.AddTicks(1)]);
        CheckScalar("SmallDateTime", new DateTime(2000, 2, 29, 1, 2, 0), new DateTime(2024, 12, 31, 21, 22, 0));
        CheckScalar("DateTime", first.AddMilliseconds(-5), second.AddMilliseconds(-395));
    }

    private static byte[] Pattern(int repeats, bool reverse)
    {
        byte[] bytes = [0, 127, 128, 255];
        if (reverse)
            Array.Reverse(bytes);
        return Enumerable.Repeat(bytes, repeats).SelectMany(part => part).ToArray();
    }

    private static void BinaryValues()
    {
        CheckPair<byte[]>("RowVersion", [1, 2, 3, 4, 5, 6, 7, 8], [255, 254, 253, 252, 251, 250, 249, 248]);
        byte[] fixedBytes = Pattern(8, true);
        foreach (string name in new[] { "Binary", "Udt" })
            CheckPair(name, Pattern(8, false), fixedBytes, corrupt: [fixedBytes[..^1], [.. fixedBytes, 0]]);
        CheckPair("VarBinary", Pattern(32, false), Pattern(48, true));
        CheckPair("Image", Pattern(64, false), Pattern(128, true), 1_024);
        byte[] large = Pattern(3500, true);
        byte[] altered = [.. large];
        altered[^1] ^= 1;
        foreach (string name in new[] { "BinaryMax", "BinaryPlp" })
            CheckPair(name, Pattern(2500, false), large, 256, altered, [.. large, 0]);
    }

    private static void Strings()
    {
        string Repeat(string text, int count) => string.Join("", Enumerable.Repeat(text, count));
        CheckPair("VarChar", Repeat("café £", 16), Repeat("naïve €", 24));
        CheckPair("Utf8", Repeat("café λ", 16), Repeat("東京🌍", 24));
        CheckPair("LegacyText", Repeat("café £", 32), Repeat("naïve €", 48), 1_024);
        CheckPair("NText", Repeat("λz", 96), Repeat("東京🌍", 64), 1_024);
        CheckPair("Xml", "<r id=\"1\">café</r>", "<r id=\"2\">東京</r>", 1_024);
        const string json = """{"id":2,"s":"東京"}""";
        CheckPair("Json", """{"id":1,"s":"café"}""", json, corrupt: [json + " "]);
        string text = Repeat("東京🌍", 1750);
        CheckPair("Char", Repeat("Aé€ñ", 8), Repeat("BÅ£ø", 8));
        CheckPair("NChar", Repeat("λ雪🌿", 8), Repeat("β水🚲", 8));
        foreach (string name in new[] { "UnicodeMax", "UnicodePlp" })
            CheckPair(name, Repeat("λz", 2500), text, 256, text[..^2] + "🌏", text + "x");
    }

    private static void AddMixedRows(DataTable data)
    {
        string[] labels = ["n", "k", "enabled", "amount", "changed", "id", "payload", "label"];
        object[] first = [1, -1234567890123L, true, -12345.6250m, new DateTime(2000, 2, 29, 1, 2, 3, 125),
            new Guid("00112233-4455-6677-8899-aabbccddeeff"), Pattern(32, false), "café λ"];
        object[] second = [2, 4567890123456L, false, 98765.1250m, new DateTime(2024, 12, 31, 21, 22, 23, 875),
            new Guid("fedcba98-7654-3210-0123-456789abcdef"), Pattern(48, true), "東京🌍"];
        for (int i = 0; i < labels.Length; i++)
            data.Columns.Add(labels[i], first[i].GetType());
        for (int n = 1; n <= 16_384; n++)
        {
            var values = n % 2 == 1 ? first : second;
            values[0] = n;
            data.Rows.Add(values);
        }
    }

    private static void MixedColumns()
    {
        var contract = TypedRows.For("MixedRow");
        Require(RowWorkload.For("MixedRow").Rows == 16_384);
        using var data = new DataTable();
        AddMixedRows(data);
        Require(ConsumeTyped(contract, data) == 134_250_496);
        Reject(() => ConsumeTyped(contract, data, data));
        var first = data.Rows[0];
        var last = data.Rows[16_383];
        for (int i = 0; i < data.Columns.Count; i++)
        {
            var correct = last[i];
            last[i] = first[i];
            Reject(() => ConsumeTyped(contract, data));
            last[i] = correct;
        }
        data.Rows.Add(first.ItemArray);
        Reject(() => ConsumeTyped(contract, data));
        data.Rows.RemoveAt(16_384);
        data.Rows.RemoveAt(16_383);
        Reject(() => ConsumeTyped(contract, data));
    }

    // DataTableReader does not carry the SQL Server schema. Model SqlClient's
    // column descriptors independently of the in-memory typed value checks.
    private sealed class Column : DbColumn
    {
        internal Column(int index, string label, SqlShape shape, bool nullable = false)
        {
            ColumnOrdinal = index;
            ColumnName = label;
            DataTypeName = shape.Name;
            DataType = shape.Clr;
            ColumnSize = shape.Size;
            NumericPrecision = shape.Precision;
            NumericScale = shape.Scale;
            AllowDBNull = nullable;
            IsLong = shape.IsLong;
        }
    }

    private static void TypeMetadata()
    {
        var contract = TypedRows.For("Decimal38");
        var ordinal = new Column(0, "n", new("int", typeof(int), 4, 10, 255));
        var nullable = TypedRows.For("NullableInt");
        var scalar = new SqlShape("int", typeof(int), 4, 10);
        nullable.RequireColumns([ordinal, new Column(1, "v", scalar, nullable: true)]);
        Reject(() => nullable.RequireColumns([ordinal, new Column(1, "v", scalar)]));
        var numeric = new SqlShape("decimal", typeof(decimal), 17, 38, 8);
        var valid = new Column(1, "v", numeric);
        contract.RequireColumns([ordinal, valid]);
        Reject(() => contract.RequireColumns([valid]));
        Reject(() => contract.RequireColumns([ordinal, valid, valid]));
        Reject(() => contract.RequireColumns([valid, ordinal]));
        Reject(() => contract.RequireColumns([ordinal, new Column(1, "V", numeric)]));
        Reject(() => contract.RequireColumns([ordinal, new Column(2, "v", numeric)]));
        Reject(() => contract.RequireColumns([ordinal, new Column(1, "v", numeric, nullable: true)]));
        foreach (var shape in new[]
        {
            numeric with { Name = "money" }, numeric with { Clr = typeof(double) },
            numeric with { Size = 16 }, numeric with { Precision = 37 },
            numeric with { Scale = 7 }, numeric with { IsLong = true }
        })
            Reject(() => contract.RequireColumns([ordinal, new Column(1, "v", shape)]));
    }
}
