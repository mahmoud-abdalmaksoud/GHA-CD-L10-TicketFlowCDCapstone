-- Idempotent baseline schema + Application Reference Data (safe to run repeatedly)
IF OBJECT_ID(N'[dbo].[__MigrationHistory]', N'U') IS NULL
BEGIN
    CREATE TABLE [dbo].[__MigrationHistory] (
        [MigrationId] NVARCHAR(150) NOT NULL PRIMARY KEY,
        [AppliedAtUtc] DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()
    );
END
GO

IF NOT EXISTS (SELECT 1 FROM [dbo].[__MigrationHistory] WHERE [MigrationId] = N'20261201_001_InitialTicketFlow')
BEGIN
    IF SCHEMA_ID(N'catalog') IS NULL EXEC(N'CREATE SCHEMA [catalog]');
    IF SCHEMA_ID(N'ordering') IS NULL EXEC(N'CREATE SCHEMA [ordering]');

    CREATE TABLE [catalog].[EventCategories] (
        [Id] INT NOT NULL PRIMARY KEY,
        [Name] NVARCHAR(100) NOT NULL
    );

    INSERT INTO [catalog].[EventCategories] ([Id], [Name]) VALUES
        (1, N'Concerts'),
        (2, N'Tech Conferences'),
        (3, N'Sports');

    CREATE TABLE [catalog].[Events] (
        [Id] INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
        [Title] NVARCHAR(200) NOT NULL,
        [Venue] NVARCHAR(200) NOT NULL,
        [TicketPrice] DECIMAL(10,2) NOT NULL,
        [EventDateUtc] DATETIME2 NOT NULL,
        [CategoryId] INT NOT NULL CONSTRAINT [FK_Events_Categories] REFERENCES [catalog].[EventCategories]([Id])
    );

    CREATE TABLE [ordering].[Orders] (
        [Id] INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
        [EventId] INT NOT NULL,
        [EventTitle] NVARCHAR(200) NOT NULL,
        [CustomerName] NVARCHAR(200) NOT NULL,
        [Quantity] INT NOT NULL,
        [TotalPrice] DECIMAL(10,2) NOT NULL,
        [CreatedAtUtc] DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()
    );

    INSERT INTO [dbo].[__MigrationHistory] ([MigrationId]) VALUES (N'20261201_001_InitialTicketFlow');
END
GO
