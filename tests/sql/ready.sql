-- Wait for the detached observer itself, independently of server startup.
USE blood_lab
GO
SET NOCOUNT ON
DECLARE @stop datetime2 = DATEADD(second, 15, SYSUTCDATETIME())
WHILE NOT EXISTS (SELECT 1 FROM dbo.observer_progress) AND SYSUTCDATETIME() < @stop
    WAITFOR DELAY '00:00:00.050'
IF NOT EXISTS (SELECT 1 FROM dbo.observer_progress WHERE cycles >= 1)
    OR EXISTS (SELECT 1 FROM dbo.observer_result)
    THROW 51012, 'Observer did not enter the monitoring loop', 1
IF (SELECT COUNT(*) FROM dbo.expected_requests) <> 13
    THROW 51013, 'Unexpected number of request witnesses', 1
SELECT N'blood-observer-ready'
GO
