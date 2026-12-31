-- sqlcmd receives this invocation's generated password through its environment.
CREATE DATABASE blood_lab
GO
IF EXISTS (SELECT 1 FROM sys.databases WHERE name = N'blood_lab' AND is_broker_enabled = 0)
    ALTER DATABASE blood_lab SET ENABLE_BROKER
GO
ALTER DATABASE blood_lab SET ALLOW_SNAPSHOT_ISOLATION ON
GO
CREATE LOGIN blood_app WITH PASSWORD = N'$(BLOOD_TEST_PASSWORD)', CHECK_POLICY=OFF, DEFAULT_DATABASE=blood_lab
GO
