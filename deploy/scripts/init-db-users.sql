-- Run once per VPS (Staging and Production) using sa to bootstrap least-privilege accounts.
-- Replace placeholder passwords via sqlcmd -v variables; never commit real passwords.
IF DB_ID('TicketFlowDb') IS NULL
    CREATE DATABASE [TicketFlowDb];
GO

USE [master];
GO

IF SUSER_ID('tf_migrator') IS NULL
    CREATE LOGIN [tf_migrator] WITH PASSWORD = N'$(MIGRATOR_PASSWORD)', CHECK_POLICY = ON;
IF SUSER_ID('tf_app_user') IS NULL
    CREATE LOGIN [tf_app_user] WITH PASSWORD = N'$(APP_USER_PASSWORD)', CHECK_POLICY = ON;
GO

USE [TicketFlowDb];
GO

IF USER_ID('tf_migrator') IS NULL
BEGIN
    CREATE USER [tf_migrator] FOR LOGIN [tf_migrator];
    ALTER ROLE [db_ddladmin] ADD MEMBER [tf_migrator];
    ALTER ROLE [db_datareader] ADD MEMBER [tf_migrator];
    ALTER ROLE [db_datawriter] ADD MEMBER [tf_migrator];
END

IF USER_ID('tf_app_user') IS NULL
BEGIN
    CREATE USER [tf_app_user] FOR LOGIN [tf_app_user];
    ALTER ROLE [db_datareader] ADD MEMBER [tf_app_user];
    ALTER ROLE [db_datawriter] ADD MEMBER [tf_app_user];
END
GO
