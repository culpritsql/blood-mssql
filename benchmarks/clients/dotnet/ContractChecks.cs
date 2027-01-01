using System.Data;
using System.Diagnostics;
using Microsoft.Data.SqlClient;

// A separate build entry point using only synthetic in-memory results.
internal static partial class ContractChecks
{
    internal static void Main()
    {
        Settings();
        Probe();
        Numeric();
        Nullable();
        Unicode();
        MixedText();
        TypedMatrix();
        Output();
    }

    private static void Settings()
    {
        var certificate = typeof(ContractChecks).Assembly.Location;
        const string dummy = "synthetic;Pooling=true";
        Environment.SetEnvironmentVariable("BLOOD_TEST_CERT", certificate);
        Environment.SetEnvironmentVariable("BLOOD_TEST_PORT", "49152");
        Environment.SetEnvironmentVariable("BLOOD_TEST_PACKET_SIZE", "8000");
        Environment.SetEnvironmentVariable("BLOOD_TEST_PASSWORD", dummy);
        var settings = new SqlConnectionStringBuilder(Program.ConnectionSettings().ConnectionString);
        Require(settings.DataSource == "tcp:127.0.0.1,49152" && settings.Password == dummy);
        Require(settings.Encrypt == SqlConnectionEncryptOption.Strict && !settings.TrustServerCertificate);
        Require(settings.ServerCertificate == certificate && !settings.Pooling && settings.ConnectRetryCount == 0);
        Require(settings.PacketSize == 8000 && settings.ConnectTimeout == 10);
        foreach (var size in new[] { "512", "16383" })
        {
            Environment.SetEnvironmentVariable("BLOOD_TEST_PACKET_SIZE", size);
            Require(Program.ConnectionSettings().PacketSize.ToString() == size);
        }
        foreach (var invalid in new[] { "511", "16384", "8000;Pooling=true" })
        {
            Environment.SetEnvironmentVariable("BLOOD_TEST_PACKET_SIZE", invalid);
            Reject(() => Program.ConnectionSettings());
        }
        Environment.SetEnvironmentVariable("BLOOD_TEST_PACKET_SIZE", "8000");
        Environment.SetEnvironmentVariable("BLOOD_TEST_PORT", "0");
        Reject(() => Program.ConnectionSettings());
    }

    private static void Probe()
    {
        using var facts = new DataTable();
        foreach (var column in new[] { "sid", "protocol", "packet", "encrypted" })
            facts.Columns.Add(column, typeof(int));
        var row = facts.Rows.Add(42, int.MinValue, 4096, 1);
        using (var reader = facts.CreateDataReader())
            Require(Session.Read(reader) == new Session(42, int.MinValue, 4096, 1));
        foreach (var column in new[] { 0, 2, 3 })
        {
            var saved = row[column];
            row[column] = 0;
            using var invalid = facts.CreateDataReader();
            Reject(() => Session.Read(invalid));
            row[column] = saved;
        }
        using var second = new DataTableReader([facts, facts]);
        Reject(() => Session.Read(second));
    }

    private static DataTable Columns(Type valueType)
    {
        var table = new DataTable();
        table.Columns.Add("n", typeof(int));
        table.Columns.Add("v", valueType);
        return table;
    }

    private static long Consume(string name, params DataTable[] tables)
    {
        using var reader = new DataTableReader(tables);
        return RowWorkload.For(name).Consume(reader);
    }

    private static void Numeric()
    {
        using var data = Columns(typeof(long));
        for (long n = 1; n <= 65_536; n++)
            data.Rows.Add((int)n, n * n);
        Require(Consume("Numeric", data) == 93_829_287_247_872L);
        Reject(() => Consume("Numeric", data, data));
        Reject(() => Consume("Unicode", data));
        data.Rows[65_535][1] = 0L;
        Reject(() => Consume("Numeric", data));
        data.Rows[65_535][1] = 4_294_967_296L;
        data.Rows[0][1] = DBNull.Value;
        Reject(() => Consume("Numeric", data));
    }

    private static void Unicode()
    {
        using var data = Columns(typeof(string));
        string text = new string('λ', 128).Replace("λ", "λz", StringComparison.Ordinal);
        for (int n = 1; n <= 8192; n++)
            data.Rows.Add(n, text);
        Require(Consume("Unicode", data) == 36_704_256);
        data.Rows.Add(8193, text);
        Reject(() => Consume("Unicode", data));
        data.Rows.RemoveAt(8192);
        data.Rows[8191][1] = text[..^1] + "Z";
        Reject(() => Consume("Unicode", data));
        data.Rows.RemoveAt(8191);
        Reject(() => Consume("Unicode", data));
        data.Rows.Add(8192, text);
        data.Rows[0][0] = 2;
        Reject(() => Consume("Unicode", data));
        data.Rows[0][0] = 1;
        data.Columns[0].ColumnName = "N";
        Reject(() => Consume("Unicode", data));
    }

    private static void Nullable()
    {
        using var data = Columns(typeof(long));
        for (long n = 1; n <= 65_536; n++)
            data.Rows.Add((int)n, n % 5 == 0 ? DBNull.Value : n * n);
        Require(Consume("Nullable", data) == 75_063_000_308_122L);
        data.Rows[65_535][1] = 4_294_967_297L;
        Reject(() => Consume("Nullable", data));
        data.Rows[65_535][1] = 4_294_967_296L;
        data.Rows[9][1] = 100L;
        Reject(() => Consume("Nullable", data));
        data.Rows[9][1] = DBNull.Value;
        data.Rows[4][1] = 0L;
        Reject(() => Consume("Nullable", data));
        data.Rows[4][1] = DBNull.Value;
        data.Rows[0][1] = DBNull.Value;
        Reject(() => Consume("Nullable", data));
    }

    private static void MixedText()
    {
        using var data = Columns(typeof(string));
        string[] values = [string.Concat(Enumerable.Repeat("North ", 24)), "", "café", "A\0B",
            string.Concat(Enumerable.Repeat("東京港", 24)), string.Concat(Enumerable.Repeat("orbit 🌍/", 16)),
            string.Concat(Enumerable.Repeat("e\u0301|ß", 24)), new string('q', 255)];
        for (int n = 1; n <= 8192; n++)
            data.Rows.Add(n, values[n % 8]);
        Require(Consume("MixedText", data) == 34_524_160);
        data.Rows[8191][1] = values[0][..^1] + "x";
        Reject(() => Consume("MixedText", data));
        data.Rows[8191][1] = values[0];
        data.Rows[5][1] = values[6].Normalize();
        Reject(() => Consume("MixedText", data));
        data.Rows[5][1] = values[6];
        data.Rows[2][1] = "A";
        Reject(() => Consume("MixedText", data));
        data.Rows[2][1] = values[3];
        data.Rows[0][1] = DBNull.Value;
        Reject(() => Consume("MixedText", data));
    }

    private static void Output()
    {
        Require(Program.Nanoseconds(Stopwatch.Frequency) == 1_000_000_000L);
        Require(Program.CpuNanoseconds(TimeSpan.FromTicks(1234)) == 123400);
        Reject(() => Program.CpuNanoseconds(TimeSpan.Zero));
        Reject(() => Program.CpuNanoseconds(TimeSpan.FromTicks(-1)));
        var samples = Enumerable.Repeat(new Sample(786, 8192, 36_704_256), Program.SampleCount).ToArray();
        const string start = """{"session":2,"protocol":-2147483648,"packet":4096,"cpu_ns":123400,"samples":[""";
        const string item = """{"duration_ns":786,"rows":8192,"digest":36704256}""";
        var first = new Session(2, int.MinValue, 4096, 1);
        string json = Program.Report(first, 123400, samples);
        Require(json == start + string.Join(',', Enumerable.Repeat(item, 25)) + "]}");
        Reject(() => Program.Report(first, 0, samples));
        Reject(() => Program.Report(first, 123400, samples[..^1]));
        samples[^1] = default;
        Reject(() => Program.Report(first, 123400, samples));
    }

    private static void Reject(Action action)
    {
        try { action(); }
        catch (InvalidDataException) { return; }
        catch (InvalidCastException) { return; } // Typed getter on a null field.
        throw new InvalidOperationException("Accepted invalid input");
    }

    private static void Require(bool valid)
    {
        if (!valid)
            throw new InvalidOperationException("Incorrect comparison result");
    }
}
