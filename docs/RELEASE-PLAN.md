# TicketFlow — Production Release Plan

> **Milestone 1 Deliverable (OpSec-Sanitized for Public Repo):** خطة إصدار متوافقة مع مبادئ *Continuous Delivery* (Ch. 10) ومصممة للتعايش الآمن مع الخدمات القائمة على `Staging VPS (<STAGING_VPS_IP>)` و `Production VPS (<PROD_VPS_IP>)` دون التأثير على `<EXISTING_PROD_APP>` الحي.

## 1. Release Scope & Components
- **Services:**
  - `TicketFlow.CatalogApi` (`.NET 10`, EF Core SQL Server, `/health/live`, `/health/ready`, `/metrics`)
  - `TicketFlow.OrderingApi` (`.NET 10`, EF Core SQL Server, `Microsoft.FeatureManagement`, `/health/live`, `/health/ready`, `/metrics`, Graceful Shutdown عبر `ENTRYPOINT`)
  - `ticketflow-web` (Angular Standalone SPA, **بناء واحد غير قابل للتغيير** مع `/assets/runtime/config.json` و`index.html` بـ `Cache-Control: no-store`)
  - `SQL Server` (حاوية مستقلة `ticketflow-l10-sqlserver` معزولة على شبكة Docker داخلية `ticketflow-l10-net` دون كشف `1433` للإنترنت، و`mem_limit: 2g`)
- **Immutable Release Contract (محتويات كل GitHub Release على tag `v*.*.*`):**
  - `release-manifest.json`: يحتوي على `version` و`git_sha` والـ immutable digests `@sha256:...` للصور الثلاث فقط (`catalog_image`, `ordering_image`, `web_image` — صورة Angular واحدة لكل البيئات).
  - `migrate.sql`: سكربت الـ migration الإصداري والقابل لإعادة التشغيل (Idempotent).
  - `docker-compose.slot.yml` و`docker-compose.db.yml` وملفات قوالب Nginx وسكربتات النشر المفحوصة + Checksums (`SHA256SUMS`).

## 2. Environments & Promotion Path
- **Staging VPS (`<STAGING_VPS_IP>`):**
  - **العزل:** مجلد `/opt/ticketflow-l10/` (دون المساس بأرشيف `/opt/ticketflow/`).
  - **المنافذ الداخلية (loopback فقط):** `127.0.0.1:5001` (Catalog)، `127.0.0.1:5002` (Ordering)، `127.0.0.1:5101` (Web)، وSQL Server داخل شبكة `ticketflow-l10-net` فقط (`ticketflow-l10-sqlserver:1433`).
  - **الشبكة والأمان:** يُمنع ربط أي منفذ حاوية بـ `0.0.0.0`؛ Host Nginx فقط يستمع على `80`. يُجهَّز `sudoers.d` محصور بـ `nginx -t` و`systemctl reload nginx` لمستخدم `deployer`.
- **Production VPS (`<PROD_VPS_IP>`):**
  - **شرط التعايش الحرج مع `<EXISTING_PROD_APP>` الحي:** عدم استخدام `server_name _;` وعدم المساس بملفات أو حاويات `<EXISTING_PROD_APP>`. تُخصَّص لـ `TicketFlow` بيئة معزولة في `/opt/ticketflow-l10/` ودومين/سابدومين مستقل يُمرّر عبر متغير البيئة `PROD_SERVER_NAME` (`<TICKETFLOW_PROD_DOMAIN>` — لا يُكتب في Git أبداً!).
  - **نطاق المنافذ الداخلية (Loopback `10200–10299`):**
    - **Stable Slot:** `127.0.0.1:10201` (Catalog) / `127.0.0.1:10202` (Ordering) / `127.0.0.1:10211` (Web)
    - **Canary Slot:** `127.0.0.1:10221` (Catalog) / `127.0.0.1:10222` (Ordering) / `127.0.0.1:10231` (Web)
  - **موارد الخادم:** ضبط `mem_limit: 2g` لـ `ticketflow-l10-sqlserver` وحدود ذاكرة للـ APIs والـ Web لحماية ذاكرة `<EXISTING_PROD_APP>` عند تشغيل الـ Slots بالتوازي.
  - **Rings / Canary Weights:**
    - `prod-ring-0`: `0%` ترافيك عام؛ اختبار معزول عبر `X-Ring: canary` (Nginx `map` + `split_clients`).
    - `prod-canary-10`: `10%` ترافيك عام (Sticky عبر `split_clients`).
    - `prod-canary-30`: `30%` ترافيك عام.
    - `prod-ga-100`: `100%` GA، ثم يبقى الـ Slot القديم دافئاً كـ Standby للتراجع السريع.
- **Approvals & Protection Rules (GitHub Environments):**
  - `staging`: تلقائي بدون موافقة يدوية؛ Secrets/Vars الخاصة بـ Staging فقط (بمفتاح SSH مستقل).
  - `prod-ring-0`: Required Reviewers + Tag policy `v*.*.*`؛ Secrets/Vars الخاصة بـ Production فقط.
  - `prod-canary-10`: Wait Timer (`1 min` للتدريب) + Environment Secrets.
  - `prod-canary-30`: Wait Timer (`1 min` للتدريب) + Environment Secrets.
  - `prod-ga-100`: Required Reviewers + Environment Secrets.
  - **Concurrency:** `group: cd-ticketflow-platform` مع **`cancel-in-progress: false`** دائماً.

## 3. Database Migration & Backup Protocol
- **Least-Privilege Accounts:**
  - `sa`: للتهيئة الأولية والنسخ الاحتياطي فقط (لا يُستخدم في التطبيقات أبداً).
  - `tf_migrator` (`db_ddladmin`, `db_datareader`, `db_datawriter`): لتطبيق الـ Migrations فقط، مع منع أي fallback صامت لـ `sa`.
  - `tf_app_user` (`db_datareader`, `db_datawriter`): لحساب تشغيل `CatalogApi` و`OrderingApi` فقط.
- **Pre-migration Backup & Verification:**
  - كل أوامر `sqlcmd` تعمل مع `-b -r 1 -I` وتمرير كلمة المرور عبر `SQLCMDPASSWORD` (ليس `-P` في CLI).
  - أخذ نسخة `.bak` قبل كل Migration (`WITH CHECKSUM`، وبلا `WITH COMPRESSION` على SQL Server 2022 Express) يليها تحقق إلزامي بـ **`RESTORE VERIFYONLY ... WITH CHECKSUM`** والتأكد من وجود وحجم الملف.
- **Destructive SQL Guardrail & Expand-Contract Policy:**
  - فحص متعدد الأسطر يتجاهل التعليقات ويحظر `DROP COLUMN/TABLE/SCHEMA/DATABASE`, `sp_rename`, `TRUNCATE TABLE`, `DELETE` بلا `WHERE`, و`ALTER COLUMN` المضيّق ما لم يُفعّل `ALLOW_CONTRACT_MIGRATION=true` بموافقة موثقة وبعد وجود نسخة احتياطية متحقَّق منها.
  - **Staging-Only Seed Data:** يُمنع تشغيل `seed-staging-only.sql` على Production منعاً باتاً.

## 4. Verification Gates (Health, Metrics, E2E, Telemetry)
- **Readiness vs. Liveness Checks:**
  - `/health/live`: يتحقق من حياة العملية فقط.
  - `/health/ready`: يتحقق فعلياً من اتصال SQL Server ويرفض إرجاع `Healthy` عند غياب `TICKETFLOW_DB_CONNECTION` في غير بيئة `Development`.
  - `wait-for-ready.sh`: مهلة زمنية وعدد محاولات محدود (`MAX_ATTEMPTS`، `--connect-timeout 3 --max-time 5`) واشتراط HTTP `200` + `jq -er '.status == "Healthy"'` لكل من `CatalogApi` و`OrderingApi`.
- **Playwright E2E Scope:**
  - يعمل على `ubuntu-24.04`؛ يفحص تحميل الصفحة، بطاقات الأحداث، Badge البيئة/الإصدار/الـ Slot، وإنشاء طلب معزول (مع `X-Ring: canary` في Ring 0) وتقرير `$GITHUB_STEP_SUMMARY` بـ **`if: always()`**.
- **Canary Telemetry Thresholds & Minimum Sample Size:**
  - قراءة السجل الزمني لنوافذ الـ Canary الحالية فقط ومراقبة **جميع** منافذ Canary (`10221` Catalog، `10222` Ordering، `10231` Web).
  - **Minimum Sample Size:** اشتراط حد أدنى للطلبات (`MIN_SAMPLES`، fail-closed إذا كان العدد أقل).
  - **العتبات:** `5xx error rate ≤ 2.0%` و`p95 latency` ضمن السقف المحدد، مع Abort فوري عند تجاوز أي عتبة.

## 5. Rollback & Emergency Hotfix Runbook
- **Automated Canary Abort Trigger:**
  - عند فشل `canary-10` أو `canary-30` (في `needs: [canary-10, canary-30]`) يعمل `auto-rollback` فوراً (`if: always() && ... == 'failure'`) لإعادة توجيه `100%` إلى Stable عبر `split_clients` (بدون `weight=0`)، والتحقق بـ `nginx -t`، وعمل `systemctl reload nginx`، دون لمس SQL Server.
- **Manual Data-Safe Rollback Procedure (`rollback-platform.yml`):**
  - مرتبط ببيئة `production` محمية و`concurrency` بدون إلغاء.
  - يتحقق من صحة `/health/ready` للـ Standby Slot **قبل** تبديل Nginx.
  - يعيد الترافيك 100% إلى Stable دون حذف أو استرجاع بيانات SQL Server (Zero Data Loss).
- **Emergency Fix Rule (Zero SSH Manual Patching):**
  - يُمنع تعديل الكود أو الـ Containers أو `features.json` يدوياً عبر SSH.
  - أي إصلاح طارئ (`v2.0.1`) يمر بالكامل عبر `Git Commit → Tag → CI Build Once → Immutable Release → Staging Gate → Production Canary`، وأي تغيير للـ Feature Flags يتم عبر `toggle-feature.yml` بالتبديل الذري داخل `/opt/ticketflow-l10/config/` دون إعادة تشغيل `OrderingApi`.
