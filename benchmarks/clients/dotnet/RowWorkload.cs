using System.Data;
using System.Data.Common;
using System.Text;

internal sealed class RowWorkload
{
    private readonly record struct TextField(string Value, int Bytes);

    private readonly bool nullable;
    private readonly TextField[]? texts;
    private readonly TypedRows? typed;

    public int Rows { get; }
    internal CommandBehavior Behavior => typed?.Behavior ?? CommandBehavior.Default;

    private RowWorkload(TypedRows typed)
    {
        this.typed = typed;
        Rows = typed.Rows;
    }

    private RowWorkload(bool nullable)
    {
        Rows = 65_536;
        this.nullable = nullable;
    }

    private RowWorkload(params string[] values)
    {
        Rows = 8_192;
        texts = values.Select(value => new TextField(value, Encoding.UTF8.GetByteCount(value))).ToArray();
    }

    internal static string Repeat(string text, int count) => string.Concat(Enumerable.Repeat(text, count));

    internal static RowWorkload For(string name) => name switch
    {
        "Numeric" => new(nullable: false),
        "Nullable" => new(nullable: true),
        "Unicode" => new(Repeat("λz", 128)),
        "MixedText" => new(Repeat("North ", 24), "", "café", "A\0B", Repeat("東京港", 24),
            Repeat("orbit 🌍/", 16), Repeat("e\u0301|ß", 24), new string('q', 255)),
        _ => new(TypedRows.For(name))
    };

    internal long Consume(DbDataReader reader)
    {
        if (typed is not null)
            return typed.Consume(reader);

        var type = texts is null ? typeof(long) : typeof(string);
        if (reader.FieldCount != 2 || reader.GetName(0) != "n" || reader.GetName(1) != "v" ||
            reader.GetFieldType(0) != typeof(int) || reader.GetFieldType(1) != type)
            throw new InvalidDataException();

        long digest = 0;
        for (int n = 1; n <= Rows; n++)
        {
            if (!reader.Read() || reader.GetInt32(0) != n)
                throw new InvalidDataException();
            if (texts is null)
            {
                if (nullable)
                {
                    bool missing = reader.IsDBNull(1);
                    if (missing != (n % 5 == 0))
                        throw new InvalidDataException();
                    if (missing)
                    {
                        digest += n;
                        continue;
                    }
                }
                long value = reader.GetInt64(1);
                if (value != (long)n * n)
                    throw new InvalidDataException();
                digest += n + value;
            }
            else
            {
                var expected = texts[n % texts.Length];
                if (!string.Equals(reader.GetString(1), expected.Value, StringComparison.Ordinal))
                    throw new InvalidDataException();
                digest += n + expected.Bytes;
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
