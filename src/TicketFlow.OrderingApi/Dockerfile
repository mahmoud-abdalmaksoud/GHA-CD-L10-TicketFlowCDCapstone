FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY src/TicketFlow.OrderingApi/TicketFlow.OrderingApi.csproj src/TicketFlow.OrderingApi/
RUN dotnet restore src/TicketFlow.OrderingApi/TicketFlow.OrderingApi.csproj
COPY src/TicketFlow.OrderingApi/ src/TicketFlow.OrderingApi/
RUN dotnet publish src/TicketFlow.OrderingApi/TicketFlow.OrderingApi.csproj -c Release -o /app/publish --no-restore

FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS runtime
WORKDIR /app
RUN apt-get update && apt-get install -y --no-install-recommends curl && rm -rf /var/lib/apt/lists/*
COPY --from=build /app/publish .
ENV ASPNETCORE_URLS=http://+:8080
EXPOSE 8080
HEALTHCHECK --interval=10s --timeout=3s --start-period=10s --retries=3 \
  CMD curl -fsS http://127.0.0.1:8080/health/ready || exit 1
USER $APP_UID
ENTRYPOINT ["dotnet", "TicketFlow.OrderingApi.dll"]
