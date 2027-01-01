using System.Data.Common;
using System.Diagnostics;
using System.Globalization;
using System.Text.Json;
using Microsoft.Data.SqlClient;

internal static class Program
{
    private const int Warmups = 3;
    private const int RequestSeconds = 120;
    internal const int SampleCount = 25;

    public static int Main()
    {
        var stage = "configuration";
        try
        {
            var workload = RowWorkload.For(Required("ROW_CASE"));
            var samples = new Sample[SampleCount];
            Session initial;
            ulong cpuNs;
            using (var connection = new SqlConnection(ConnectionSettings().ConnectionString))
            using (var probe = Command(connection, Required("ROW_PROBE")))
            using (var batch = Command(connection, Required("ROW_SQL")))
            {
                stage = "open";
                connection.Open();
                var identity = connection.ClientConnectionId;
                stage = "initial probe";
                initial = Probe(probe);

                stage = "warmup";
                for (int i = 0; i < Warmups; i++)
                    Execute(batch, workload);

                stage = "measurement";
                using var process = Process.GetCurrentProcess();
                var before = process.TotalProcessorTime;
                for (int i = 0; i < samples.Length; i++)
                {
                    long start = Stopwatch.GetTimestamp();
                    long digest = Execute(batch, workload);
                    long ticks = Stopwatch.GetTimestamp() - start;
                    samples[i] = new Sample(Nanoseconds(ticks), workload.Rows, digest);
                }

                process.Refresh();
                cpuNs = CpuNanoseconds(process.TotalProcessorTime - before);

                stage = "final probe";
                if (Probe(probe) != initial || connection.ClientConnectionId != identity)
                    throw new InvalidDataException();
                stage = "close";
            }
            stage = "report";
            Console.WriteLine(Report(initial, cpuNs, samples));
            return 0;
        }
        catch (Exception)
        {
            // Provider and server messages may include sensitive input.
            Console.Error.WriteLine(stage);
            return 1;
        }
    }

    private static string Required(string key) =>
        Environment.GetEnvironmentVariable("BLOOD_TEST_" + key) is { Length: > 0 } value
            ? value : throw new InvalidDataException();

    private static int BoundedInteger(string key, int minimum, int maximum)
    {
        if (!int.TryParse(Required(key), NumberStyles.None, CultureInfo.InvariantCulture, out int value)
            || value < minimum || value > maximum)
            throw new InvalidDataException();
        return value;
    }

    internal static SqlConnectionStringBuilder ConnectionSettings()
    {
        var port = BoundedInteger("PORT", 1, ushort.MaxValue);
        var certificate = Required("CERT");
        if (!Path.IsPathFullyQualified(certificate) || !File.Exists(certificate))
            throw new InvalidDataException();

        return new SqlConnectionStringBuilder
        {
            DataSource = $"tcp:127.0.0.1,{port}",
            InitialCatalog = "blood_lab",
            ApplicationName = "blood-compare",
            UserID = "blood_app",
            Password = Required("PASSWORD"),
            Encrypt = SqlConnectionEncryptOption.Strict,
            ServerCertificate = certificate,
            TrustServerCertificate = false,
            Pooling = false,
            Enlist = false,
            ConnectRetryCount = 0,
            ConnectTimeout = 10,
            PacketSize = BoundedInteger("PACKET_SIZE", 512, 16_383)
        };
    }

    private static SqlCommand Command(SqlConnection connection, string sql) =>
        new(sql, connection) { CommandTimeout = RequestSeconds };

    private static Session Probe(SqlCommand command)
    {
        using var reader = command.ExecuteReader();
        return Session.Read(reader);
    }

    private static long Execute(SqlCommand batch, RowWorkload workload)
    {
        // Sequential access streams MAX fields and still exposes additional sets.
        using var reader = batch.ExecuteReader(workload.Behavior);
        return workload.Consume(reader);
    }

    internal static long Nanoseconds(long ticks) =>
        checked((long)((Int128)ticks * 1_000_000_000 / Stopwatch.Frequency));

    internal static ulong CpuNanoseconds(TimeSpan elapsed)
    {
        if (elapsed <= TimeSpan.Zero)
            throw new InvalidDataException();
        return checked((ulong)elapsed.Ticks * TimeSpan.NanosecondsPerTick);
    }

    internal static string Report(Session first, ulong cpuNs, Sample[] samples)
    {
        if (cpuNs == 0 || samples.Length != SampleCount || samples.Any(s => s.DurationNs <= 0))
            throw new InvalidDataException();
        return JsonSerializer.Serialize(new { session = first.Id, first.Protocol, first.Packet, cpuNs, samples },
            new JsonSerializerOptions { PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower });
    }
}

internal readonly record struct Sample(long DurationNs, int Rows, long Digest);

internal readonly record struct Session(int Id, int Protocol, int Packet, int Encrypted)
{
    internal static Session Read(DbDataReader reader)
    {
        if (reader.FieldCount != 4)
            throw new InvalidDataException();
        for (int i = 0; i < reader.FieldCount; i++)
            if (reader.GetFieldType(i) != typeof(int))
                throw new InvalidDataException();
        if (!reader.Read())
            throw new InvalidDataException();

        var session = new Session(reader.GetInt32(0), reader.GetInt32(1),
                                  reader.GetInt32(2), reader.GetInt32(3));
        if (session.Id <= 0 || session.Packet <= 0 || session.Encrypted != 1)
            throw new InvalidDataException();
        RowWorkload.RequireEnd(reader);
        return session;
    }
}
