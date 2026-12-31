-- Test Reference Data — MUST run ONLY on Staging VPS, NEVER on Production!
IF NOT EXISTS (SELECT 1 FROM [catalog].[Events] WHERE [Title] = N'Staging DevOps Summit')
BEGIN
    INSERT INTO [catalog].[Events] ([Title], [Venue], [TicketPrice], [EventDateUtc], [CategoryId])
    VALUES
        (N'Staging DevOps Summit', N'Staging Hall A', 49.00, DATEADD(DAY, 30, SYSUTCDATETIME()), 2),
        (N'Staging Live Concert', N'Staging Arena B', 79.00, DATEADD(DAY, 45, SYSUTCDATETIME()), 1);
END
GO
