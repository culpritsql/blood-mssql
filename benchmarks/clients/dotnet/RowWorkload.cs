using System.Data.Common;
using System.Text;

internal sealed class RowWorkload
{
    private readonly string? expected;
    private readonly int textBytes;

    public int Rows { get; }

    private RowWorkload(int rows, string? text)
    {
        Rows = rows;
        expected = text;
        textBytes = text is null ? 0 : Encoding.UTF8.GetByteCount(text);
    }

    internal static RowWorkload For(string name) => name switch
    {
        "Numeric" => new(65_536, null),
        "Unicode" => new(8_192, string.Concat(Enumerable.Repeat("λz", 128))),
        _ => throw new InvalidDataException()
    };

    internal long Consume(DbDataReader reader)
    {
        var type = expected is null ? typeof(long) : typeof(string);
        if (reader.FieldCount != 2 || reader.GetName(0) != "n" || reader.GetName(1) != "v" ||
            reader.GetFieldType(0) != typeof(int) || reader.GetFieldType(1) != type)
            throw new InvalidDataException();

        long digest = 0;
        for (int n = 1; n <= Rows; n++)
        {
            if (!reader.Read() || reader.GetInt32(0) != n)
                throw new InvalidDataException();
            if (expected is null)
            {
                long value = reader.GetInt64(1);
                if (value != (long)n * n)
                    throw new InvalidDataException();
                digest += n + value;
            }
            else
            {
                if (reader.GetString(1) != expected)
                    throw new InvalidDataException();
                digest += n + textBytes;
            }
        }
        RequireEnd(reader);
        return digest;
    }

    internal static void RequireEnd(DbDataReader reader)
    {
        if (reader.Read() || reader.NextResult())
            throw new InvalidDataException();
    }
}
