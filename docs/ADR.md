# TicketFlow CD Platform — Architecture Decision Records (ADR)

> **Milestone 3 Deliverable (OpSec-Sanitized for Public Repo):** توثيق القرارات المعمارية الخمسة الحاكمة لمنظومة التسليم المستمر `TicketFlow` على `Staging VPS (<STAGING_VPS_IP>)` و`Production VPS (<PROD_VPS_IP>)`.

---

## ADR-01: Build Once, Promote Many مع Angular Runtime Config
- **السياق:** كان `ci-release.yml` يبني صورتين مختلفتين لتطبيق Angular (`staging` و`production`) رغم وجود إعدادات تشغيلية قابلة للحقن عبر `config.json`، مما يكسر ضمان أن ما اُختبر هو نفسه ما أُطلق.
- **القرار:** بناء **صورة واحدة غير قابلة للتغيير** (`ticketflow-l10-web`) مرّة واحدة في CI وحقن `/assets/runtime/config.json` وقت التشغيل عبر **Directory Bind Mount** مع `Cache-Control: no-store, no-cache, must-revalidate` على `config.json` و`index.html`، وترقية نفس `@sha256` Digests عبر البيئات كلها.
- **البدائل المرفوضة:** إعادة البناء لكل بيئة (خطر انجراف الـ Artifact)، أو ربط ملف `config.json` مفرد (فخ inode drift عند التبديل الذري `mv`).
- **الأثر والمقايضة:** ضمان تطابق 100% بين Staging وProduction (أُثبت فعلياً بتطابق `@sha256` للصور الثلاث في `v1.0.0` و`v1.0.1`)، مقابل إضافة طبقة تحقق لملف الإعداد الخارجي عند النشر.

---

## ADR-02: عزل الـ Dual-VPS ونطاق المنافذ وحوكمة GitHub Environments
- **السياق:** يشترك `Production VPS` مع `<EXISTING_PROD_APP>` الحي، وكان `cd-platform.yml` يفتقد `environment:` المحمية ويستخدم `cancel-in-progress: true` ويربط `auto-rollback` بـ `prod-ring-0` (مما يوقفه بانتظار موافقة بشرية!).
- **القرار:**
  - عزل كامل داخل `/opt/ticketflow-l10/` وشبكة `ticketflow-l10-net` ونطاق loopback `10200–10299` (`blue`: `10201–10211`، `green`: `10221–10231`) ودومين مستقل عبر `PROD_SERVER_NAME` و`mem_limit: 2g` لـ `ticketflow-l10-sqlserver` بلا نشر منفذ `1433`.
  - فصل البيئات السبع: `staging`، `prod-ring-0` (بوابة موافقة واحدة فقط في `approve-prod-entry`)، `prod-execute` (بلا تكرار للموافقة)، `prod-canary-10/30` (Wait Timer)، `prod-ga-100` (Required Reviewer)، و**`prod-auto-rollback`** (بلا موافقة بشرية ولا Wait Timer).
  - ضبط `concurrency.cancel-in-progress: false`، وتقييد `sudoers.d` على `/usr/sbin/nginx -t` و`/usr/bin/systemctl reload nginx` فقط عبر الكتابة في `/etc/nginx/ticketflow-l10/`.
- **البدائل المرفوضة:** منح `deployer`/`deploy` صلاحية `sudo cp/rm` داخل `/etc/nginx/` (مخاطر تدمير التطبيق الحي)، أو استخدام PAT واسع الصلاحيات بدلاً من `gh release create --draft`.
- **الأثر والمقايضة:** تقليل زمن التراجع التلقائي إلى ثوانٍ (`8s` في `v1.0.0`!) ومنع أي تعارض مع `<EXISTING_PROD_APP>`، مقابل زيادة بسيطة في عدد البيئات المدارة في GitHub.

---

## ADR-03: Nginx `split_clients` + `map` Sticky Canary وتناوب Blue/Green
- **السياق:** استخدام `upstream` موزون مع `weight=0` في Nginx OSS يسبب خطأ صيغة قاتلاً عند `0%` و`100%` (أي لحظة Ring 0 وAuto-Rollback وGA!)، كما يؤدي غياب Stickiness إلى أخطاء `404` على ملفات Angular hashed JS، ويكسر تثبيت `canary` على منفذ دائم الـ GA الحي في الإصدار التالي.
- **القرار:** فصل `upstream` إلى `stable` و`canary` ديناميكياً عبر `/opt/ticketflow-l10/state/active-slot` (`blue` ↔ `green`)، والتوجيه عبر `split_clients` + `map` بأولوية `X-Ring: canary`، واستخدام `$uri$is_args$args` بعد `rewrite ... break;` في مسارات `/health/catalog/` و`/health/ordering/`.
- **البدائل المرفوضة:** Weighted Round-Robin مع `weight=0` (يفشل `nginx -t`)، أو `$request_uri` بعد `rewrite` (يسبب `404`).
- **الأثر والمقايضة:** تبديل فوري آمن بين `0%`/`10%`/`30%`/`100%` مع حماية `blue`↔`green` في كل إصدار، مقابل الحفاظ على ملف حالة ذري واحد (`active-slot`).

---

## ADR-04: حارس SQL Server والنسخ الاحتياطي المتحقَّق منه وسياسة Expand-Contract
- **السياق:** غياب `-b` في `sqlcmd` مع استخدام `WITH COMPRESSION` غير المدعوم في `SQL Server 2022 Express` (`Msg 1844`) يؤدي لفشل صامت للنسخ الاحتياطي والمهاجرة بكود خروج `0`، كما أن استخدام `sa` وقت التشغيل يخرق مبدأ الصلاحيات الدنيا.
- **القرار:**
  - إلزام `-b -r 1 -I` وتمرير كلمة المرور عبر `SQLCMDPASSWORD`، وأخذ Backup (`WITH CHECKSUM` بلا `WITH COMPRESSION`) يليها `RESTORE VERIFYONLY ... WITH CHECKSUM` وفحص الحجم.
  - الفصل بين `sa` (تهيئة ونسخ احتياطي فقط)، `tf_migrator` (مهاجرة فقط بلا fallback لـ `sa`)، و`tf_app_user` (تشغيل APIs فقط).
  - تجميع تراكمي مرتّب لـ `deploy/migrations/*.sql` مع حارس متعدد الأسطر يتجاهل التعليقات (`check-destructive-sql.sh`) وتطبيق **Expand-Contract** (`002_expand_customer_name.sql` بـ Backfill على دفعات 500 صف + Dual-Write، ومنع `003_contract_drop_customer_name.sql` بدون `allow_contract_migration=true` وبعد إزالة أي Standby قديم يقرأ العمود المحذوف!).
- **البدائل المرفوضة:** استرجاع نسخة DB عند التراجع (يفقد الطلبات المكتوبة حديثاً — مرفوض!).
- **الأثر والمقايضة:** **صفر فقدان للبيانات** أثناء Auto-Rollback وManual Rollback، مقابل إلزام فرق التطوير بتصميم تغييرات Schema على مرحلتين متوافقتين عكسياً.

---

## ADR-05: بوابة Telemetry (Fail-Closed) والتبديل الصفري للـ Feature Flags
- **السياق:** كانت `analyze-canary-telemetry.sh` تمر بـ `False Green` عند `TOTAL=0` وتفحص منفذ `OrderingApi` فقط، وكانت `wait-for-ready.sh` تعلق في حلقة لا نهائية.
- **القرار:**
  - فرض `MIN_SAMPLES` (Fail-Closed)، وفحص جميع منافذ Canary (`Catalog`, `Ordering`, `Web`) منذ `SINCE_ISO` المقروء مباشرة من الـ VPS، ومراقبة كل من `5xx error rate ≤ 2.0%` و`p95 latency`.
  - تفعيل `DOTNET_USE_POLLING_FILE_WATCHER=true` مع ربط مجلد `/opt/ticketflow-l10/config/` لتغيير `features.json` ذرياً عبر `toggle-feature.yml` والتحقق من تطابق `Container StartedAt` قبل وبعد التفعيل (Zero Restart).
- **البدائل المرفوضة:** تعديل `features.json` أو إعادة تشغيل الحاويات يدوياً عبر SSH (يخرق قاعدة Zero Manual Patching).
- **الأثر والمقايضة:** كشف حتمي لأعطال الـ Canary الحقيقية (`CatalogApi 7.50%` و`OrderingApi 20.00%` في Challenge A)، وتحكم تشغيلي لحظي بالميزات دون أي انقطاع.
