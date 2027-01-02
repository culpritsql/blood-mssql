using System.Data.SqlTypes;
using Microsoft.Data.SqlTypes;
using static RowWorkload;

internal static class TypedValues
{
    internal const string PacketType = "blood_lab.dbo.PacketBytes";
    private static readonly DateTime FirstDate = new(2000, 2, 29);
    private static readonly DateTime SecondDate = new(2024, 12, 31);
    private static readonly TimeSpan FirstTime = new(0, 1, 2, 3, 125);
    private static readonly TimeSpan SecondTime = new(0, 21, 22, 23, 875);

    internal static TypedField[] Mixed() =>
    [
        For("BigInt") with { Label = "k" },
        For("Bit") with { Label = "enabled" },
        For("Decimal") with { Label = "amount" },
        For("DateTime2") with { Label = "changed" },
        For("Guid") with { Label = "id" },
        For("VarBinary") with { Label = "payload" },
        Text("nvarchar", 64, "café λ", "東京🌍") with { Label = "label" }
    ];

    internal static TypedField For(string name) => name switch
    {
        "NullableBit" or "NullableTinyInt" or "NullableSmallInt" or "NullableInt" or "NullableBigInt" or
        "NullableReal" or "NullableFloat" or "NullableSmallMoney" or "NullableMoney" or
        "NullableSmallDateTime" or "NullableDateTime" => NullableScalar(name),
        "Bit" => new(new("bit", typeof(bool), 1), (r, i, odd) => r.GetBoolean(i) == odd),
        "TinyInt" => new(new("tinyint", typeof(byte), 1, 3), (r, i, odd) => r.GetByte(i) == (odd ? 7 : 251)),
        "SmallInt" => new(new("smallint", typeof(short), 2, 5), (r, i, odd) => r.GetInt16(i) == (odd ? -12345 : 23456)),
        "Int" => Integer(new("int", typeof(int), 4, 10)),
        "Variant" => Integer(new("sql_variant", typeof(object), 8009)),
        "BigInt" => new(new("bigint", typeof(long), 8, 19),
            (r, i, odd) => r.GetInt64(i) == (odd ? -1234567890123L : 4567890123456L)),
        "Real" => new(new("real", typeof(float), 4, 7), (r, i, odd) => r.GetFloat(i) == (odd ? -123.125f : 456.5f)),
        "Float" => new(new("float", typeof(double), 8, 15),
            (r, i, odd) => r.GetDouble(i) == (odd ? -1234567.625 : 987654.125)),
        "Decimal" => DecimalValue(new("decimal", typeof(decimal), 9, 18, 4), -12345.6250m, 98765.1250m),
        "Decimal38" => WideDecimal(),
        "SmallMoney" => DecimalValue(new("smallmoney", typeof(decimal), 4, 10), -123.1250m, 5432.8750m),
        "Money" => DecimalValue(new("money", typeof(decimal), 8, 19), -1234567.6250m, 987654.1250m),
        "Date" => Dates(new("date", typeof(DateTime), 3), FirstDate, SecondDate),
        "Time" => new(new("time", typeof(TimeSpan), 5, Scale: 7),
            (r, i, odd) => r.GetFieldValue<TimeSpan>(i) == (odd ? FirstTime : SecondTime)),
        "DateTime2" => Dates(new("datetime2", typeof(DateTime), 8, Scale: 7),
            FirstDate + FirstTime, SecondDate + SecondTime),
        "DateTimeOffset" => OffsetDates(),
        "SmallDateTime" => Dates(new("smalldatetime", typeof(DateTime), 4, 16, 0),
            new(2000, 2, 29, 1, 2, 0), new(2024, 12, 31, 21, 22, 0)),
        "DateTime" => Dates(new("datetime", typeof(DateTime), 8, 23, 3),
            new(2000, 2, 29, 1, 2, 3, 120), new(2024, 12, 31, 21, 22, 23, 480)),
        "Guid" => Identifiers(),
        "Char" => Text("char", 32, Repeat("Aé€ñ", 8), Repeat("BÅ£ø", 8)),
        "NChar" => Text("nchar", 32, Repeat("λ雪🌿", 8), Repeat("β水🚲", 8)),
        "RowVersion" => Bytes("timestamp", 8, [1, 2, 3, 4, 5, 6, 7, 8], [255, 254, 253, 252, 251, 250, 249, 248]),
        "Binary" => Bytes("binary", 32, 8, 8),
        "VarBinary" => Bytes("varbinary", 256, 32, 48),
        "Udt" => Bytes(PacketType, 32, 8, 8),
        "Image" => Bytes("image", int.MaxValue, 64, 128),
        "BinaryMax" or "BinaryPlp" => Bytes("varbinary", int.MaxValue, 2500, 3500),
        "VarChar" => Text("varchar", 256, Repeat("café £", 16), Repeat("naïve €", 24)),
        "Utf8" => Text("varchar", 512, Repeat("café λ", 16), Repeat("東京🌍", 24)),
        "LegacyText" => Text("text", int.MaxValue, Repeat("café £", 32), Repeat("naïve €", 48), isLong: true),
        "NText" => Text("ntext", int.MaxValue / 2, Repeat("λz", 96), Repeat("東京🌍", 64), isLong: true),
        "UnicodeMax" or "UnicodePlp" => UnicodeMax(),
        "Json" => Text("json", -1, """{"id":1,"s":"café"}""", """{"id":2,"s":"東京"}""", isLong: true),
        "Xml" => Text("xml", int.MaxValue, """<r id="1">café</r>""", """<r id="2">東京</r>""", isLong: true),
        "Vector" => Vector(),
        _ => throw new InvalidDataException()
    };

    private static TypedField NullableScalar(string name)
    {
        var field = For(name["Nullable".Length..]);
        return field with { Shape = field.Shape with { Nullable = true } };
    }

    private static TypedField Integer(SqlShape shape) =>
        new(shape, (r, i, odd) => r.GetInt32(i) == (odd ? -123456789 : 1234567890));

    private static TypedField DecimalValue(SqlShape shape, decimal first, decimal second) =>
        new(shape, (r, i, odd) => r.GetDecimal(i) == (odd ? first : second));

    private static TypedField WideDecimal()
    {
        // CLR decimal cannot hold all 38 digits. Keep the SQL precision and scale.
        var first = SqlDecimal.Parse("-123456789012345678901234567890.12345678");
        var second = SqlDecimal.Parse("234567890123456789012345678901.23456789");
        return new(new("decimal", typeof(decimal), 17, 38, 8), (r, i, odd) =>
        {
            var value = r.GetFieldValue<SqlDecimal>(i);
            return !value.IsNull && value.Scale == 8 && (value == (odd ? first : second)).IsTrue;
        });
    }

    private static TypedField Dates(SqlShape shape, DateTime first, DateTime second) =>
        new(shape, (r, i, odd) => r.GetDateTime(i) == (odd ? first : second));

    private static TypedField OffsetDates()
    {
        var first = new DateTimeOffset(FirstDate + FirstTime, TimeSpan.FromMinutes(330));
        var second = new DateTimeOffset(SecondDate + SecondTime, TimeSpan.FromMinutes(-210));
        return new(new("datetimeoffset", typeof(DateTimeOffset), 10, Scale: 7),
            (r, i, odd) => r.GetFieldValue<DateTimeOffset>(i).EqualsExact(odd ? first : second));
    }

    private static TypedField Identifiers()
    {
        var first = new Guid("00112233-4455-6677-8899-aabbccddeeff");
        var second = new Guid("fedcba98-7654-3210-0123-456789abcdef");
        return new(new("uniqueidentifier", typeof(Guid), 16), (r, i, odd) => r.GetGuid(i) == (odd ? first : second));
    }

    private static TypedField Text(string type, int size, string first, string second, bool isLong = false) =>
        new(new(type, typeof(string), size, IsLong: isLong),
            (r, i, odd) => r.GetString(i) == (odd ? first : second));

    private static TypedField UnicodeMax()
    {
        // Stream across packet and surrogate boundaries. Read one extra
        // character to distinguish a complete match from a valid prefix.
        string first = Repeat("λz", 2500);
        string second = Repeat("東京🌍", 1750);
        var buffer = new char[Math.Max(first.Length, second.Length) + 1];
        return new(new("nvarchar", typeof(string), int.MaxValue, IsLong: true), (r, i, odd) =>
        {
            string expected = odd ? first : second;
            using var text = r.GetTextReader(i);
            return text.ReadBlock(buffer, 0, buffer.Length) == expected.Length &&
                buffer.AsSpan(0, expected.Length).SequenceEqual(expected);
        });
    }

    private static byte[] RepeatBytes(ReadOnlySpan<byte> pattern, int count)
    {
        var result = new byte[pattern.Length * count];
        for (int i = 0; i < result.Length; i += pattern.Length)
            pattern.CopyTo(result.AsSpan(i));
        return result;
    }

    private static TypedField Bytes(string type, int size, int firstCount, int secondCount)
    {
        byte[] first = RepeatBytes([0, 127, 128, 255], firstCount);
        byte[] second = RepeatBytes([255, 128, 127, 0], secondCount);
        return Bytes(type, size, first, second);
    }

    private static TypedField Bytes(string type, int size, byte[] first, byte[] second)
    {
        // Keep one spare byte to reject data appended to the longest valid value.
        var buffer = new byte[Math.Max(first.Length, second.Length) + 1];
        return new(new(type, typeof(byte[]), size, IsLong: size == int.MaxValue), (r, i, odd) =>
        {
            var expected = odd ? first : second;
            return r.GetBytes(i, 0, buffer, 0, buffer.Length) == expected.Length &&
                buffer.AsSpan(0, expected.Length).SequenceEqual(expected);
        });
    }

    private static TypedField Vector()
    {
        float[] first = [1, -2, 3.5f, 0];
        float[] second = [-0.125f, 8, 2, 4.25f];
        return new(new("vector", typeof(SqlVector<float>), 24, Scale: 0), (r, i, odd) =>
        {
            var vector = r.GetFieldValue<SqlVector<float>>(i);
            return !vector.IsNull && vector.Memory.Span.SequenceEqual(odd ? first : second);
        });
    }
}
