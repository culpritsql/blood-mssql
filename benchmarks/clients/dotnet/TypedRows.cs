using System.Data;
using System.Data.Common;

internal readonly record struct SqlShape(string Name, Type Clr, int Size,
    int Precision = SqlShape.Unspecified, int Scale = SqlShape.Unspecified, bool IsLong = false, bool Nullable = false)
{
    // SqlClient uses 255 for precision and scale that do not apply.
    private const int Unspecified = byte.MaxValue;

    internal void Require(DbColumn column, int ordinal, string label)
    {
        if (column.ColumnOrdinal != ordinal || column.ColumnName != label || column.AllowDBNull != Nullable ||
            column.DataTypeName != Name || column.DataType != Clr || column.ColumnSize != Size ||
            column.NumericPrecision != Precision || column.NumericScale != Scale || column.IsLong != IsLong)
            throw new InvalidDataException();
    }
}

internal delegate bool ValueMatcher(DbDataReader reader, int ordinal, bool odd);
internal sealed record TypedField(SqlShape Shape, ValueMatcher Matches, string Label = "v")
{
    internal bool Accepts(DbDataReader reader, int column, int ordinal, bool odd)
    {
        if (Shape.Nullable)
        {
            bool missing = reader.IsDBNull(column);
            if (ordinal % 4 == 2) return missing;
            if (missing) return false;
        }
        return Matches(reader, column, odd);
    }
}

internal sealed class TypedRows
{
    private const int ScalarRows = 16_384;
    private const int LargeRows = 1_024;
    private const int MaxTypeRows = 256;
    private static readonly SqlShape Ordinal = new("int", typeof(int), 4, 10);
    private readonly TypedField[] fields;

    internal int Rows { get; }
    internal CommandBehavior Behavior { get; }

    private TypedRows(int rows, TypedField[] fields, CommandBehavior behavior = CommandBehavior.Default)
    {
        Rows = rows;
        this.fields = fields;
        Behavior = behavior;
    }

    internal static TypedRows For(string name) => name switch
    {
        "MixedRow" => new(ScalarRows, TypedValues.Mixed()),
        "LegacyText" or "NText" or "Image" or "Xml" => new(LargeRows, [TypedValues.For(name)]),
        "BinaryMax" or "UnicodeMax" or "BinaryPlp" or "UnicodePlp" =>
            new(MaxTypeRows, [TypedValues.For(name)], CommandBehavior.SequentialAccess),
        _ => new(ScalarRows, [TypedValues.For(name)])
    };

    internal long Consume(DbDataReader reader)
    {
        if (reader.FieldCount != fields.Length + 1)
            throw new InvalidDataException();
        if (fields[0].Shape.Name == TypedValues.PacketType)
            RequirePacketColumns(reader);
        else
            RequireColumns(reader.GetColumnSchema());
        return ConsumeRows(reader);
    }

    // GetColumnSchema and GetFieldType(1) require a CLR assembly. This opaque
    // UDT has none, so check the qualified SQL type and all 32 bytes instead.
    private static void RequirePacketColumns(DbDataReader reader)
    {
        if (reader.GetName(0) != "n" || reader.GetDataTypeName(0) != Ordinal.Name ||
            reader.GetFieldType(0) != Ordinal.Clr || reader.GetName(1) != "v" ||
            reader.GetDataTypeName(1) != TypedValues.PacketType)
            throw new InvalidDataException();
    }

    internal void RequireColumns(IReadOnlyList<DbColumn> columns)
    {
        if (columns.Count != fields.Length + 1)
            throw new InvalidDataException();
        Ordinal.Require(columns[0], 0, "n");
        for (int i = 0; i < fields.Length; i++)
            fields[i].Shape.Require(columns[i + 1], i + 1, fields[i].Label);
    }

    internal long ConsumeRows(DbDataReader reader)
    {
        long digest = 0;
        for (int n = 1; n <= Rows; n++)
        {
            if (!reader.Read())
                throw new InvalidDataException();
            int ordinal = reader.GetInt32(0);
            if (ordinal != n)
                throw new InvalidDataException();
            bool odd = (ordinal & 1) != 0;
            for (int i = 0; i < fields.Length; i++)
                if (!fields[i].Accepts(reader, i + 1, ordinal, odd))
                    throw new InvalidDataException();
            digest += ordinal + (odd ? 1 : 2);
        }
        RowWorkload.RequireEnd(reader);
        return digest;
    }
}
