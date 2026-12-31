# TROUBLESHOOTING — Operational Diagnostics Reference

## فحص حالة الحاويات على الـ VPS
```bash
docker ps -a
docker stats --no-stream
docker logs --tail 100 ticketflow-sqlserver
```

## فحص Nginx و Telemetry Logs
```bash
sudo nginx -t
sudo tail -n 50 /var/log/nginx/error.log
sudo tail -n 50 /var/log/nginx/ticketflow-telemetry.log
```

## التحقق من SQL Server Migration History والنسخ الاحتياطية
```bash
docker exec ticketflow-sqlserver /opt/mssql-tools18/bin/sqlcmd \
  -S localhost -U tf_migrator -P "$TF_MIGRATOR_PASSWORD" -C -b \
  -d TicketFlowDb -Q "SELECT * FROM dbo.__MigrationHistory;"

docker exec ticketflow-sqlserver ls -lh /var/opt/mssql/backups/
```

## التحقق من مطابقة Image Digest
```bash
docker inspect --format='{{.Name}} -> {{index .RepoDigests 0}}' $(docker ps -q)
```
