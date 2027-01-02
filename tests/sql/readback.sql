USE blood_lab
GO
SET NOCOUNT ON
SET QUOTED_IDENTIFIER ON
DECLARE @stop datetime2 = DATEADD(second, 15, SYSUTCDATETIME())
WHILE NOT EXISTS (SELECT 1 FROM dbo.observer_result) AND SYSUTCDATETIME() < @stop
    WAITFOR DELAY '00:00:00.100'
DECLARE @problem int = (SELECT error_number FROM dbo.observer_result WHERE complete = 0)
IF @problem IS NOT NULL
BEGIN
    IF @problem < 50000 SET @problem = 51011;
    THROW @problem, 'Detached SQL Server observer failed', 1
END
IF NOT EXISTS (SELECT 1 FROM dbo.observer_result WHERE complete = 1)
BEGIN
    DECLARE @missing int = (
        SELECT MIN(e.missing_error) FROM dbo.expected_requests AS e
        WHERE NOT EXISTS (SELECT 1 FROM dbo.observations AS o
                          WHERE o.program_name = e.program_name AND o.stopped_utc IS NOT NULL)
    )
    IF @missing IS NOT NULL THROW @missing, 'Missing stopped request in observer', 1;
    THROW 51010, 'Observer did not confirm all expected interrupted requests', 1
END
WHILE EXISTS (SELECT 1 FROM sys.dm_exec_sessions WHERE login_name = N'blood_app') AND SYSUTCDATETIME() < @stop
    WAITFOR DELAY '00:00:00.100'
IF EXISTS (SELECT 1 FROM sys.dm_exec_sessions WHERE login_name = N'blood_app')
    THROW 51003, 'Application session leaked', 1
IF (SELECT COUNT(*) FROM dbo.observed_subscriptions) <> 2
   OR NOT EXISTS (SELECT 1 FROM dbo.observed_subscriptions WHERE timeout_seconds = 61)
   OR NOT EXISTS (SELECT 1 FROM dbo.observed_subscriptions WHERE timeout_seconds = 4)
    THROW 51202, 'Unexpected notification subscriptions', 1
IF EXISTS (SELECT 1 FROM sys.dm_qn_subscriptions
           WHERE database_id = DB_ID() AND sid = SUSER_SID(N'blood_app') AND status IN (199168, 199424))
    THROW 51203, 'Active registration outlived notification delivery', 1
-- Local broker delivery is asynchronous. Wait only for the closed state
-- or removal, and reject pending transmissions in either direction.
DECLARE @closed_by datetime2 = DATEADD(second, 5, SYSUTCDATETIME())
WHILE EXISTS (SELECT 1 FROM sys.conversation_endpoints AS e JOIN sys.services AS s
              ON s.service_id = e.service_id WHERE s.name = N'BloodNotifications' AND e.state <> 'CD')
   OR EXISTS (SELECT 1 FROM sys.transmission_queue
              WHERE from_service_name = N'BloodNotifications' OR to_service_name = N'BloodNotifications')
BEGIN
    IF SYSUTCDATETIME() >= @closed_by
        THROW 51205, 'Notification conversation or transmission left open', 1
    WAITFOR DELAY '00:00:00.050'
END
IF EXISTS (SELECT 1 FROM dbo.notify_inbox) OR EXISTS (SELECT 1 FROM dbo.QueryNotificationErrorsQueue)
   OR (SELECT COUNT(*) FROM sys.service_queues
       WHERE name IN (N'notify_inbox', N'notify_denied', N'notify_pause') AND is_receive_enabled = 1) <> 3
    THROW 51204, 'Queue missing, disabled or delivery still pending', 1
IF NOT EXISTS (SELECT 1 FROM dbo.notify_target WHERE id = 1 AND revision = 42)
    THROW 51206, 'Notified change was not durable', 1
IF (SELECT COUNT(*) FROM dbo.wire_values) <> 4
    THROW 51004, 'Missing scalar readback fixture', 1
IF EXISTS (
    SELECT flag, tiny, small, regular, big, single_value, double_value, CONVERT(varbinary(128), label),
           payload, guid_value, exact_value, date_value, clock_value, moment, zoned, DATEPART(tzoffset, zoned),
           narrow_money, wide_money, legacy_minute, legacy_tick
      FROM dbo.wire_values WHERE id IN (2,3)
    EXCEPT
    SELECT flag, tiny, small, regular, big, single_value, double_value, CONVERT(varbinary(128), label),
           payload, guid_value, exact_value, date_value, clock_value, moment, zoned, DATEPART(tzoffset, zoned),
           narrow_money, wide_money, legacy_minute, legacy_tick
      FROM dbo.wire_values WHERE id=1
)
    THROW 51005, 'SQL readback mismatch', 1
IF NOT EXISTS (
    SELECT 1 FROM dbo.wire_values WHERE id=4
    AND flag IS NULL AND tiny IS NULL AND small IS NULL AND regular IS NULL AND big IS NULL
    AND single_value IS NULL AND double_value IS NULL AND label IS NULL AND payload IS NULL
    AND guid_value IS NULL AND exact_value IS NULL AND date_value IS NULL AND clock_value IS NULL
    AND moment IS NULL AND zoned IS NULL AND narrow_money IS NULL AND wide_money IS NULL
    AND legacy_minute IS NULL AND legacy_tick IS NULL
) OR (SELECT COUNT(*) FROM dbo.wire_values WHERE id IN (1,2,3)) <> 3
    THROW 51025, 'Bulk scalar NULL or identity mismatch', 1
IF (SELECT COUNT(*) FROM dbo.effects WHERE id IN (1,6,80,100,111,120,126)) <> 7
    THROW 51006, 'Missing durable operation', 1
IF EXISTS (SELECT id FROM dbo.effects WHERE id NOT IN (1,6,80,100,111,112,120,126))
    THROW 51007, 'Uncommitted operation became durable', 1
IF (SELECT COUNT(*) FROM dbo.[bulk]]rows]) <> 300
    OR (SELECT SUM(n) FROM dbo.bulk_audit) <> 300
    OR (SELECT COUNT(*) FROM dbo.bulk_audit) = 0
    THROW 51021, 'Bulk row or trigger count mismatch', 1
IF (SELECT COUNT(*) FROM dbo.[bulk]]rows]
    WHERE [order] = id AND twice = 2 * id AND bonus = 7 AND DATALENGTH(payload) = 4097
      AND SUBSTRING(payload, 4097, 1) = CONVERT(binary(1), id % 251)
      AND [a]]b] = CONVERT(nvarchar(3), 0xBB033DD800DE)
      AND legacy = CONVERT(nvarchar(3), 0x1C0438044004)
      AND cost = 123.45 AND doc.value('(/x/text())[1]', 'int') = 42) <> 300
    THROW 51022, 'Bulk value or column order mismatch', 1
IF (SELECT COUNT(*) FROM dbo.bulk_guarded) <> 2
    OR NOT EXISTS (SELECT 1 FROM dbo.bulk_guarded WHERE id = 31 AND quantity = 311)
    OR NOT EXISTS (SELECT 1 FROM dbo.bulk_guarded WHERE id = 32 AND quantity = 322)
    OR (SELECT COUNT(*) FROM dbo.bulk_guarded_audit) <> 1
    OR NOT EXISTS (SELECT 1 FROM dbo.bulk_guarded_audit WHERE n = 2)
    THROW 51026, 'Unexpected effects of a rejected load or missing trigger count', 1
IF EXISTS (SELECT 1 FROM dbo.bulk_aborted)
    THROW 51023, 'An unfinished bulk message persisted rows', 1
IF (SELECT COUNT(*) FROM dbo.bulk_plp) <> 3
    OR NOT EXISTS (SELECT 1 FROM dbo.bulk_plp WHERE id = 1 AND b IS NULL AND n IS NULL AND s IS NULL AND x IS NULL)
    OR NOT EXISTS (SELECT 1 FROM dbo.bulk_plp WHERE id = 2 AND DATALENGTH(b) = 0 AND DATALENGTH(n) = 0
                   AND DATALENGTH(s) = 0 AND DATALENGTH(CONVERT(nvarchar(max), x)) = 0)
    OR NOT EXISTS (SELECT 1 FROM dbo.bulk_plp WHERE id = 3
                   AND DATALENGTH(b) = 16385 AND SUBSTRING(b, 8192, 2) = 0x7F00 AND SUBSTRING(b, 16385, 1) = 0xFF
                   AND DATALENGTH(n) = 15000 AND n = REPLICATE(CONVERT(nvarchar(max), 0xBB033DD800DE), 2500)
                   AND DATALENGTH(s) = 12000 AND CONVERT(varbinary(4), s) = 0x93FA967B
                   AND CONVERT(nvarchar(max), s) = REPLICATE(CONVERT(nvarchar(max),0xE5652C67),3000)
                   AND x.value('(/r/text())[1]', 'nvarchar(max)') = n)
    THROW 51024, 'Bulk PLP roundtrip mismatch', 1
IF (SELECT COUNT(*) FROM dbo.bulk_legacy) <> 3
    OR NOT EXISTS (SELECT 1 FROM dbo.bulk_legacy WHERE id = 1 AND t IS NULL AND n IS NULL AND b IS NULL)
    OR NOT EXISTS (SELECT 1 FROM dbo.bulk_legacy WHERE id = 2 AND DATALENGTH(t) = 0 AND DATALENGTH(n) = 0 AND DATALENGTH(b) = 0)
    OR NOT EXISTS (SELECT 1 FROM dbo.bulk_legacy WHERE id = 3
                   AND DATALENGTH(t) = 12291 AND CONVERT(nvarchar(max), t) = REPLICATE(CONVERT(nvarchar(max), 0x1C0438044004), 4097)
                   AND DATALENGTH(n) = 15000 AND CONVERT(nvarchar(max), n) = REPLICATE(CONVERT(nvarchar(max), 0xBB033DD800DE), 2500)
                   AND DATALENGTH(b) = 16385 AND CONVERT(varbinary(max), b) =
                       0x00 + CONVERT(varbinary(max), REPLICATE(CONVERT(varchar(max), 'q'), 16383)) + 0xFF)
    THROW 51027, 'Bulk legacy data mismatch', 1
IF (SELECT COUNT(*) FROM dbo.bulk_clr) <> 2
    OR NOT EXISTS (SELECT 1 FROM dbo.bulk_clr WHERE id = 1 AND h IS NULL AND point_value IS NULL)
    OR NOT EXISTS (SELECT 1 FROM dbo.bulk_clr WHERE id = 2 AND h.ToString() = '/1/2/'
                   AND point_value.STSrid = 4326 AND point_value.STX = 12.5 AND point_value.STY = -7.25)
    OR EXISTS (SELECT 1 FROM dbo.bulk_clr_rejected)
    THROW 51028, 'Bulk CLR data or atomicity mismatch', 1
SELECT COUNT(*) AS bulk_rows, SUM(DATALENGTH(payload)) AS bulk_bytes FROM dbo.[bulk]]rows]
SELECT cycles AS observer_cycles, longest_gap_ms FROM dbo.observer_progress
SELECT program_name, session_id, protocol_version, packet_size, encrypted,
       DATEDIFF_BIG(millisecond, first_seen_utc, stopped_utc) AS elapsed_ms
  FROM dbo.observations ORDER BY program_name
SELECT id AS durable_effect FROM dbo.effects ORDER BY id
SELECT subscription_id, timeout_seconds FROM dbo.observed_subscriptions ORDER BY timeout_seconds
SELECT N'blood-lab-confirmed'
GO
