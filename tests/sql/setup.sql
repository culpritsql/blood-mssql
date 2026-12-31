-- sqlcmd fixture. The harness creates the temporary login and database before this batch.
USE blood_lab
GO
CREATE USER blood_app FOR LOGIN blood_app
GO
-- The module-creation test owns only this schema in the disposable DB.
CREATE SCHEMA blood_program AUTHORIZATION blood_app
GO
GRANT CREATE FUNCTION, CREATE PROCEDURE TO blood_app
GO
-- One owner, one notification service. The pause and denial probes have
-- independent queues so concurrent tests cannot consume a notification.
CREATE TABLE dbo.notify_target (id int NOT NULL PRIMARY KEY, revision int NOT NULL)
INSERT dbo.notify_target VALUES (1, 41)
GRANT SELECT, UPDATE ON dbo.notify_target TO blood_app
GO
CREATE QUEUE dbo.notify_inbox
GO
CREATE SERVICE [BloodNotifications] AUTHORIZATION blood_app
    ON QUEUE dbo.notify_inbox ([http://schemas.microsoft.com/SQL/Notifications/PostQueryNotification])
GO
GRANT SUBSCRIBE QUERY NOTIFICATIONS TO blood_app
GRANT RECEIVE ON OBJECT::dbo.QueryNotificationErrorsQueue TO blood_app
GRANT SEND ON SERVICE::[BloodNotifications] TO blood_app
GRANT RECEIVE ON OBJECT::dbo.notify_inbox TO blood_app
GO
CREATE QUEUE dbo.notify_denied
GO
DENY RECEIVE ON OBJECT::dbo.notify_denied TO blood_app
GO
CREATE QUEUE dbo.notify_pause
GO
GRANT RECEIVE ON OBJECT::dbo.notify_pause TO blood_app
GO
-- Only the independent observer reads server-wide subscription metadata.
CREATE TABLE dbo.observed_subscriptions (
    subscription_id int NOT NULL,
    timeout_seconds int NOT NULL,
    observed_utc datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
    PRIMARY KEY (subscription_id, timeout_seconds)
)
GO
CREATE PROCEDURE dbo.await_subscription @seconds int
AS
BEGIN
    SET NOCOUNT ON
    DECLARE @stop datetime2 = DATEADD(second, 5, SYSUTCDATETIME())
    WHILE NOT EXISTS (SELECT 1 FROM dbo.observed_subscriptions WHERE timeout_seconds = @seconds)
    BEGIN
        IF SYSUTCDATETIME() >= @stop THROW 51201, 'No active subscription with expected timeout', 1
        WAITFOR DELAY '00:00:00.025'
    END
END
GO
GRANT EXECUTE ON dbo.await_subscription TO blood_app
GO
CREATE TABLE dbo.effects (
    id int NOT NULL CONSTRAINT pk_effects PRIMARY KEY,
    CONSTRAINT nonnegative CHECK (id >= 0)
)
INSERT dbo.effects VALUES (1)
GO
CREATE TABLE dbo.wire_values (
    id int PRIMARY KEY,
    flag bit, tiny tinyint, small smallint, regular int, big bigint,
    single_value real, double_value float(53), label nvarchar(64),
    payload varbinary(8), guid_value uniqueidentifier, exact_value decimal(38,8),
    date_value date, clock_value time(7), moment datetime2(7), zoned datetimeoffset(7),
    narrow_money smallmoney, wide_money money, legacy_minute smalldatetime, legacy_tick datetime
)
INSERT dbo.wire_values VALUES (
    1, 1, 255, -32768, -123456, -9223372036854775808,
    1.25, -12.5, CONVERT(nvarchar(64), 0x6E00270018023DD800DE), 0x00FF7F,
    '00112233-4455-6677-8899-aabbccddeeff', -999999999999999999999999999999.99999999,
    '0001-01-01', '23:59:59.9999999', '9999-12-31T23:59:59.9999999', '0001-01-02T02:00:00+02:00',
    7.6543, -12345.6789, '1900-01-01T00:01:00', '1900-01-01T00:00:00.003'
)
GO
CREATE TABLE dbo.[bulk]]rows] (
    id int IDENTITY(1,1) PRIMARY KEY,
    [order] int NOT NULL CHECK ([order] >= 0),
    [a]]b] nvarchar(100),
    legacy varchar(32) COLLATE Cyrillic_General_100_CI_AS,
    payload varbinary(max),
    cost decimal(18,2),
    doc xml,
    bonus int DEFAULT (7),
    twice AS ([order]+[order]),
    version_stamp rowversion
)
CREATE TABLE dbo.bulk_plp (
    id int NOT NULL PRIMARY KEY, b varbinary(max), n nvarchar(max),
    s varchar(max) COLLATE Japanese_CI_AS, x xml
)
CREATE TABLE dbo.bulk_legacy (
    id int NOT NULL PRIMARY KEY, t text COLLATE Cyrillic_General_100_CI_AS,
    n ntext COLLATE Latin1_General_100_CI_AS, b image
)
CREATE TABLE dbo.bulk_clr (id int NOT NULL PRIMARY KEY, h hierarchyid, point_value geometry)
CREATE TABLE dbo.bulk_clr_rejected (id int NOT NULL PRIMARY KEY, point_value geometry)
CREATE TABLE dbo.bulk_audit (n int NOT NULL)
CREATE TABLE dbo.bulk_aborted (id int NOT NULL, payload varbinary(max))
GO
CREATE TRIGGER bulk_received ON dbo.[bulk]]rows] AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON
    INSERT dbo.bulk_audit SELECT COUNT(*) FROM inserted
END
GO
CREATE TABLE dbo.bulk_guarded (
    id int NOT NULL CONSTRAINT pk_bulk_guarded PRIMARY KEY,
    quantity int NOT NULL CHECK (quantity >= 0)
)
CREATE TABLE dbo.bulk_guarded_audit (n int NOT NULL)
GO
CREATE TRIGGER bulk_guarded_received ON dbo.bulk_guarded AFTER INSERT
AS
BEGIN
    SET NOCOUNT OFF
    INSERT dbo.bulk_guarded_audit SELECT COUNT(*) FROM inserted
END
GO
GRANT SELECT, INSERT ON dbo.bulk_guarded TO blood_app
GRANT SELECT ON dbo.bulk_guarded_audit TO blood_app
GRANT SELECT, INSERT ON dbo.[bulk]]rows] TO blood_app
GRANT SELECT, INSERT ON dbo.bulk_aborted TO blood_app
GRANT SELECT, INSERT ON dbo.bulk_plp TO blood_app
GRANT SELECT, INSERT ON dbo.bulk_legacy TO blood_app
GRANT SELECT, INSERT ON dbo.bulk_clr TO blood_app
GRANT SELECT, INSERT ON dbo.bulk_clr_rejected TO blood_app
GO
CREATE TABLE dbo.text_quality (
    id int NOT NULL PRIMARY KEY,
    u nvarchar(max) NOT NULL,
    v varchar(max) COLLATE Chinese_PRC_CI_AS NOT NULL,
    utf8 varchar(max) COLLATE Latin1_General_100_CI_AS_SC_UTF8 NOT NULL
)
INSERT dbo.text_quality VALUES (1, 0x410000D84200, 0x61812062, 0x61E28262)
IF NOT EXISTS (
    SELECT 1 FROM dbo.text_quality
    WHERE CONVERT(varbinary(max),u) = 0x410000D84200
      AND CONVERT(varbinary(max),v) = 0x61812062
      AND CONVERT(varbinary(max),utf8) = 0x61E28262
)
    THROW 51027, 'Character fixture bytes changed during setup', 1
GRANT SELECT ON dbo.text_quality TO blood_app
GO
CREATE PROCEDURE dbo.text_quality_output @label nvarchar(4000) OUTPUT
AS
BEGIN
    SET NOCOUNT ON
    SELECT @label = u FROM dbo.text_quality WHERE id = 1
    SELECT v,utf8,id FROM dbo.text_quality WHERE id = 1
    RETURN 19
END
GO
GRANT EXECUTE ON dbo.text_quality_output TO blood_app
GO
CREATE PROCEDURE dbo.adjust_fixture
    @base int, @amount int OUTPUT, @label nvarchar(4000) OUTPUT
AS
BEGIN
    SET NOCOUNT ON
    SELECT @base AS input_value, @amount AS original
    SET @amount = @amount + @base
    SET @label = N'Unicode ' + CONVERT(nvarchar(2), 0x3DD800DE)
    RETURN 17
END
GO
CREATE TYPE dbo.sample_rows AS TABLE (n int NOT NULL, label nvarchar(4000) NULL)
GO
CREATE PROCEDURE dbo.table_fixture @items dbo.sample_rows READONLY
AS
BEGIN
    SET NOCOUNT ON
    SELECT n, label FROM @items ORDER BY n
    RETURN 31
END
GO
GRANT EXECUTE ON dbo.adjust_fixture TO blood_app
GRANT EXECUTE ON dbo.table_fixture TO blood_app
GRANT EXECUTE ON TYPE::dbo.sample_rows TO blood_app
GRANT REFERENCES ON TYPE::dbo.sample_rows TO blood_app
GO
CREATE PROCEDURE dbo.nested_fixture
    @items dbo.sample_rows READONLY, @amount int OUTPUT, @label nvarchar(4000) OUTPUT,
    @reject bit = 0
AS
BEGIN
    SET NOCOUNT ON
    DECLARE @inner_status int, @base int = (SELECT COUNT(*) FROM @items)
    EXEC @inner_status = dbo.adjust_fixture
         @base=@base, @amount=@amount OUTPUT, @label=@label OUTPUT
    SELECT @inner_status AS inner_status, @amount AS inner_amount,
           SUM(CASE WHEN label IS NULL THEN 0 ELSE 1 END) AS populated,
           SUM(ISNULL(DATALENGTH(label), 0)) AS octets,
           SUM(n) AS total
    FROM @items
    SET @amount += 1000
    SET @label += N' outer';
    IF @reject = 1 THROW 51064, 'Nested call rejected after both results', 1;
    RETURN 64
END
GO
GRANT EXECUTE ON dbo.nested_fixture TO blood_app
GO
CREATE PROCEDURE dbo.stream_fixture
    @items dbo.sample_rows READONLY, @payload varbinary(max) OUTPUT, @count int OUTPUT
AS
BEGIN
    SET NOCOUNT ON
    SELECT n, label FROM @items ORDER BY n
    SET @count = (SELECT COUNT(*) FROM @items)
    SELECT @count AS n
    SET @payload = CONVERT(varbinary(max), REPLICATE(CONVERT(varchar(max), 'p'),12000))
    RETURN 32
END
GO
CREATE PROCEDURE dbo.interrupt_fixture @count int OUTPUT
AS
BEGIN
    SELECT value, REPLICATE(N'x', 3000) AS v FROM GENERATE_SERIES(1,4)
    WAITFOR DELAY '00:00:20'
    SET @count += 1
    RETURN 33
END
GO
GRANT EXECUTE ON dbo.stream_fixture TO blood_app
GRANT EXECUTE ON dbo.interrupt_fixture TO blood_app
GO
CREATE PROCEDURE dbo.inner_fixture
AS
    SELECT 67 AS i
GO
CREATE PROCEDURE dbo.outer_fixture
AS
    EXEC dbo.inner_fixture
GO
GRANT SELECT, INSERT, UPDATE ON dbo.effects TO blood_app
GRANT SELECT, INSERT ON dbo.wire_values TO blood_app
GRANT EXECUTE ON dbo.outer_fixture TO blood_app
GO
-- Only the independent observer can write evidence or terminate a session.
CREATE TABLE dbo.observer_progress (
    id int NOT NULL PRIMARY KEY CHECK (id = 1),
    sampled_utc datetime2 NOT NULL, cycles bigint NOT NULL, longest_gap_ms bigint NOT NULL
)
CREATE TABLE dbo.expected_requests (
    program_name nvarchar(128) PRIMARY KEY,
    missing_error int NOT NULL UNIQUE CHECK (missing_error BETWEEN 51101 AND 51199)
)
CREATE TABLE dbo.observer_result (
    complete bit NOT NULL PRIMARY KEY, error_number int,
    CHECK ((complete = 1 AND error_number IS NULL) OR (complete = 0 AND error_number IS NOT NULL))
)
CREATE TABLE dbo.observations (
    program_name nvarchar(128) PRIMARY KEY,
    session_id smallint NOT NULL, connection_id uniqueidentifier NOT NULL,
    request_id int NOT NULL, request_start datetime NOT NULL,
    protocol_version int NOT NULL, packet_size int NOT NULL, encrypted nvarchar(40) NOT NULL,
    first_seen_utc datetime2 NOT NULL, stopped_utc datetime2 NULL
)
GO
-- The stream visitor waits on a second connection until sqlcmd has
-- independently observed its first session executing WAITFOR.
CREATE PROCEDURE dbo.await_stream_observation @id int
AS
BEGIN
    SET NOCOUNT ON
    DECLARE @stop datetime2 = DATEADD(second, 4, SYSUTCDATETIME())
    WHILE NOT EXISTS (
        SELECT 1 FROM dbo.observations
        WHERE program_name IN (N'blood-e2e-stream', N'blood-e2e-call',
                               N'blood-e2e-stream-task', N'blood-e2e-stream-deadline', N'blood-e2e-pull')
          AND session_id=@id AND stopped_utc IS NULL
    )
    BEGIN
        IF SYSUTCDATETIME() >= @stop THROW 51020, 'No active stream observed', 1
        WAITFOR DELAY '00:00:00.025'
    END
END
GO
GRANT EXECUTE ON dbo.await_stream_observation TO blood_app
GO
SELECT CONVERT(nvarchar(30), SERVERPROPERTY('ProductVersion')) AS server_build,
       CONVERT(nvarchar(80), SERVERPROPERTY('Edition')) AS edition
GO
