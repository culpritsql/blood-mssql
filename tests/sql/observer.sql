-- Observe actual WAITFOR work. The only KILL target is the purpose-built L10
-- login session in this disposable database, selected from the current request.
USE blood_lab
GO
SET NOCOUNT ON
BEGIN TRY
DECLARE @stop datetime2 = DATEADD(second, 420, SYSUTCDATETIME())
DECLARE @victim int, @killed bit = 0
-- Readback can identify the first missing request without publishing process output.
INSERT dbo.expected_requests (program_name, missing_error) VALUES
    (N'blood-e2e-batch-limit', 51101), (N'blood-e2e-batch-tx', 51102), (N'blood-e2e-batch-scope', 51103),
    (N'blood-e2e-rpc-limit', 51104), (N'blood-e2e-rpc-tx', 51105), (N'blood-e2e-rpc-scope', 51106),
    (N'blood-e2e-stream', 51107), (N'blood-e2e-call', 51108), (N'blood-e2e-kill', 51109),
    (N'blood-e2e-stream-task', 51110), (N'blood-e2e-stream-deadline', 51111),
    (N'blood-e2e-pull', 51112), (N'blood-e2e-notify', 51113)
DECLARE @expected_count int = (SELECT COUNT(*) FROM dbo.expected_requests)
-- The client allows up to seven seconds. Allow a second for observer scheduling.
DECLARE @max_elapsed_ms int = 8000
DECLARE @sample datetime2, @previous datetime2, @gap bigint
WHILE SYSUTCDATETIME() < @stop AND (
    (SELECT COUNT(*) FROM dbo.observations WHERE stopped_utc IS NOT NULL) < @expected_count
    OR (SELECT COUNT(*) FROM dbo.observed_subscriptions) < 2
)
BEGIN
    -- Only fully active subscriptions count. The client never supplies
    -- their IDs or the observed timeout. This is independent of TDS framing.
    INSERT dbo.observed_subscriptions (subscription_id, timeout_seconds)
    SELECT q.id, q.timeout
    FROM sys.dm_qn_subscriptions AS q
    WHERE q.database_id = DB_ID() AND q.sid = SUSER_SID(N'blood_app')
      AND q.status = 199168
      AND NOT EXISTS (SELECT 1 FROM dbo.observed_subscriptions AS o
                      WHERE o.subscription_id = q.id AND o.timeout_seconds = q.timeout)
    INSERT dbo.observations (program_name, session_id, connection_id, request_id, request_start,
                             protocol_version, packet_size, encrypted, first_seen_utc)
    SELECT s.program_name, s.session_id, c.connection_id, r.request_id, r.start_time,
           c.protocol_version, c.net_packet_size, c.encrypt_option, SYSUTCDATETIME()
    FROM sys.dm_exec_sessions AS s
    JOIN sys.dm_exec_connections AS c ON c.session_id = s.session_id
    JOIN sys.dm_exec_requests AS r ON r.session_id = s.session_id AND r.connection_id = c.connection_id
    WHERE s.is_user_process = 1 AND s.login_name = N'blood_app'
      AND s.database_id = DB_ID() AND c.net_transport = N'TCP'
      AND s.program_name IN (SELECT program_name FROM dbo.expected_requests)
      AND ((s.program_name <> N'blood-e2e-notify' AND (r.command = N'WAITFOR' OR r.wait_type = N'WAITFOR'))
        OR (s.program_name = N'blood-e2e-notify' AND r.wait_type = N'BROKER_RECEIVE_WAITFOR'))
      AND NOT EXISTS (SELECT 1 FROM dbo.observations AS o WHERE o.program_name = s.program_name)
    IF @killed = 0
    BEGIN
        SET @victim = NULL
        SELECT @victim = o.session_id FROM dbo.observations AS o
            JOIN sys.dm_exec_sessions AS s ON s.session_id = o.session_id
            JOIN sys.dm_exec_requests AS r ON r.connection_id = o.connection_id
                AND r.session_id = o.session_id AND r.request_id = o.request_id AND r.start_time = o.request_start
            WHERE o.program_name = N'blood-e2e-kill' AND s.program_name = o.program_name
              AND s.login_name = N'blood_app' AND s.database_id = DB_ID()
              AND (r.command = N'WAITFOR' OR r.wait_type = N'WAITFOR')
        IF @victim IS NOT NULL
        BEGIN
            DECLARE @terminate nvarchar(32) = N'KILL ' + CAST(@victim AS nvarchar(6))
            EXEC(@terminate)
            SET @killed = 1
        END
    END
    -- A subsequent sentinel can reuse the same SPID and request_id.
    -- Match the complete request identity through its disappearance.
    UPDATE o SET stopped_utc = SYSUTCDATETIME()
    FROM dbo.observations AS o
    WHERE o.stopped_utc IS NULL AND NOT EXISTS (
        SELECT 1 FROM sys.dm_exec_requests AS r WHERE r.connection_id = o.connection_id
          AND r.session_id = o.session_id AND r.request_id = o.request_id AND r.start_time = o.request_start
    )
    IF EXISTS (
        SELECT 1 FROM dbo.observations
        WHERE DATEDIFF_BIG(millisecond, first_seen_utc, COALESCE(stopped_utc, SYSUTCDATETIME()))
              NOT BETWEEN 0 AND @max_elapsed_ms
    )
        THROW 51009, 'Interrupted request did not stop in time', 1
    -- Only signal readiness after completing the first full sampling cycle.
    SET @sample = SYSUTCDATETIME()
    IF @previous IS NULL
        INSERT dbo.observer_progress VALUES (1, @sample, 1, 0)
    ELSE
    BEGIN
        SET @gap = DATEDIFF_BIG(millisecond, @previous, @sample)
        UPDATE dbo.observer_progress SET sampled_utc = @sample, cycles = cycles + 1,
            longest_gap_ms = CASE WHEN @gap > longest_gap_ms THEN @gap ELSE longest_gap_ms END
    END
    SET @previous = @sample
    WAITFOR DELAY '00:00:00.050'
END
IF @killed <> 1 OR (SELECT COUNT(*) FROM dbo.observations WHERE stopped_utc IS NOT NULL) <> @expected_count
    THROW 51001, 'Missing running session evidence', 1
-- SQL Server reports TDS 8.0 as 0x08000000. This fixture targets a local engine.
IF EXISTS (
    SELECT 1 FROM dbo.observations
    WHERE encrypted <> N'TRUE' OR protocol_version <> CONVERT(int, 0x08000000)
       OR packet_size NOT BETWEEN 512 AND 32767
)
    THROW 51002, 'Unexpected encryption, protocol version or packet size', 1
INSERT dbo.observer_result VALUES (1, NULL)
END TRY
BEGIN CATCH
    INSERT dbo.observer_result VALUES (0, ERROR_NUMBER());
    THROW;
END CATCH
GO
