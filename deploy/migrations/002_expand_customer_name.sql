-- Expand Migration (v2.0.0): Idempotent, backward-compatible with v1.x
-- Adds nullable FirstName / LastName columns without altering CustomerName,
-- then performs batched backfill (500 rows per batch) to avoid long table locks.
IF COL_LENGTH(N'ordering.Orders', N'FirstName') IS NULL
BEGIN
    ALTER TABLE [ordering].[Orders] ADD [FirstName] NVARCHAR(100) NULL;
END
GO

IF COL_LENGTH(N'ordering.Orders', N'LastName') IS NULL
BEGIN
    ALTER TABLE [ordering].[Orders] ADD [LastName] NVARCHAR(100) NULL;
END
GO

-- Batched idempotent backfill
DECLARE @RowsAffected INT = 1;
WHILE @RowsAffected > 0
BEGIN
    UPDATE TOP (500) [ordering].[Orders]
    SET
        [FirstName] = CASE
            WHEN CHARINDEX(N' ', LTRIM(RTRIM([CustomerName]))) > 0
                THEN LEFT(LTRIM(RTRIM([CustomerName])), CHARINDEX(N' ', LTRIM(RTRIM([CustomerName]))) - 1)
            ELSE LEFT(LTRIM(RTRIM([CustomerName])), 100)
        END,
        [LastName] = CASE
            WHEN CHARINDEX(N' ', LTRIM(RTRIM([CustomerName]))) > 0
                THEN LEFT(LTRIM(SUBSTRING(LTRIM(RTRIM([CustomerName])), CHARINDEX(N' ', LTRIM(RTRIM([CustomerName]))) + 1, 200)), 100)
            ELSE N''
        END
    WHERE [FirstName] IS NULL OR [LastName] IS NULL;

    SET @RowsAffected = @@ROWCOUNT;
END
GO

IF NOT EXISTS (SELECT 1 FROM [dbo].[__MigrationHistory] WHERE [MigrationId] = N'20261231_002_ExpandCustomerName')
BEGIN
    INSERT INTO [dbo].[__MigrationHistory] ([MigrationId]) VALUES (N'20261231_002_ExpandCustomerName');
END
GO
