-- Contract Migration (v3.0.0): DESTRUCTIVE — removes legacy CustomerName column
-- MUST ONLY be executed with explicit ALLOW_CONTRACT_MIGRATION=true
-- AFTER all older standby slots (v1.x/v2.x referencing CustomerName) are retired!
IF COL_LENGTH(N'ordering.Orders', N'CustomerName') IS NOT NULL
BEGIN
    ALTER TABLE [ordering].[Orders] DROP COLUMN [CustomerName];
END
GO

IF NOT EXISTS (SELECT 1 FROM [dbo].[__MigrationHistory] WHERE [MigrationId] = N'20270101_003_ContractDropCustomerName')
BEGIN
    INSERT INTO [dbo].[__MigrationHistory] ([MigrationId]) VALUES (N'20270101_003_ContractDropCustomerName');
END
GO
