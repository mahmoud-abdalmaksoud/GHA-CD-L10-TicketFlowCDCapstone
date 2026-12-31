# GHA-CD-L10-TicketFlowCDCapstone

**Lesson 10 — Production-Grade Continuous Delivery Capstone on Dual VPS**

منظومة **TicketFlow** متعددة المكونات لتطبيق وتكامل كافة مبادئ Continuous Delivery من:
- *GitHub Actions in Action* (Ch. 9 — VPS Scope)
- *Continuous Delivery* (Humble & Farley — Ch. 10 & Ch. 12)

## مكونات النظام
- `src/TicketFlow.CatalogApi` — `.NET 10` ASP.NET Core Web API + EF Core SQL Server + `/health/live`, `/health/ready`, `/metrics`
- `src/TicketFlow.OrderingApi` — `.NET 10` ASP.NET Core Web API + EF Core SQL Server + `Microsoft.FeatureManagement` + Graceful Shutdown
- `src/ticketflow-web` — Angular Standalone SPA (Runtime `/assets/config.json` + Feature Flag Banner)
- `tests/TicketFlow.UnitTests` — Isolated xUnit Unit Tests (no DB required)
- `tests/TicketFlow.E2E` — Playwright E2E Verification Suite
- `deploy/` — Docker Compose (SQL Server + Dual-Slot App), Nginx Templates, & Automation Scripts
- `.github/workflows/` — CI Release + CD Platform + Rollback + Feature Toggle Workflows

## البدء السريع (Quick Baseline Verification)
```powershell
dotnet restore TicketFlow.sln
dotnet build TicketFlow.sln -c Release
dotnet test tests/TicketFlow.UnitTests/TicketFlow.UnitTests.csproj -c Release
```

اقرأ [`LAB-GUIDE.md`](./LAB-GUIDE.md) و [`PREREQUISITES.md`](./PREREQUISITES.md) لبدء **Milestone 1 (Architecture & Security Audit)**.
