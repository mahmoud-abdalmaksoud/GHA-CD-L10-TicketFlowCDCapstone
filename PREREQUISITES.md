# PREREQUISITES — Dual-VPS & GitHub Setup Checklist

## 1. المتطلبات المحلية (Workstation)
- `.NET 10 SDK`
- `Node.js 22+` و `npm`
- `Docker Desktop` (اختياري للتحقق المحلي من الحاويات)
- `Git` و `GitHub CLI (gh)`

## 2. سيرفرا الـ VPS (Staging VPS + Production VPS)
لكل سيرفر على حدة:
- **OS:** Ubuntu 22.04 / 24.04 LTS
- **RAM:** ≥ 2 GB (مطلوب لـ SQL Server Linux Container + .NET + Angular + Nginx؛ يُفضّل 4 GB للـ Production VPS)
- **البرامج:** Docker Engine + Docker Compose v2 + Nginx + `jq` + `curl`
- **مستخدم النشر:** مستخدم غير root (`deployer`) بمفتاح SSH **مستقل لكل سيرفر** (`deploy_staging_ed25519` و `deploy_prod_ed25519`) وملف `sudoers.d` محصور في `nginx -t` و `systemctl reload nginx` فقط.
- **جدار الحماية (`ufw`):** السماح بـ `22`, `80`, `443` فقط؛ منع الوصول الخارجي إلى `1433`, `5001`, `5002`, `5011`, `5012`, `5101`, `5111`.

## 3. إعداد GitHub Repository (Public Disposable Repo)
أنشئ **5 GitHub Environments** في Settings → Environments:
1. `staging` — بدون موافقة يدوية؛ Secrets/Vars الخاصة بـ Staging VPS فقط.
2. `prod-ring-0` — Required Reviewers + Tag Policy `v*.*.*`؛ Secrets/Vars الخاصة بـ Production VPS.
3. `prod-canary-10` — Wait Timer (`1 min` للتدريب) + Production VPS Secrets/Vars.
4. `prod-canary-30` — Wait Timer (`1 min` للتدريب) + Production VPS Secrets/Vars.
5. `prod-ga-100` — Required Reviewers (أو Wait Timer للـ Continuous Deployment) + Production VPS Secrets/Vars.

> **تحذير أمني:** لا تضع أي Secret أو مفتاح SSH أو كلمة مرور SQL في Repository-level Secrets للـ Production ولا داخل أي ملف في Git!
