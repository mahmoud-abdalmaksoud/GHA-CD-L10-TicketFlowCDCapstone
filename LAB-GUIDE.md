# LAB-GUIDE — Lesson 10 Capstone Execution Guide

## المرحلة 1 — التدقيق المعماري والأمني (`Milestone 1: Architecture Audit`)
قبل تعديل أي سطر في الـ Workflows أو الـ Scripts، افحص ملفات المستودع التالية بعين **Principal DevOps & Security Engineer**:
1. `.github/workflows/ci-release.yml`
2. `.github/workflows/cd-platform.yml` و `_reusable-vps-deploy.yml`
3. `src/TicketFlow.CatalogApi/Dockerfile` و `src/TicketFlow.OrderingApi/Dockerfile`
4. `deploy/docker-compose.db.yml` و `deploy/docker-compose.slot.yml`
5. `deploy/nginx/canary-template.conf`
6. `deploy/scripts/backup-and-migrate.sh`، `wait-for-ready.sh`، و `analyze-canary-telemetry.sh`

**المهمة:** يوجد **8 عيوب هندسية وأمنية وتشغيلية واقعية** مزروعة داخل هذه الملفات.
1. اكتشفها ووثقها جميعاً في [`docs/ARCHITECTURE-AUDIT.md`](./docs/ARCHITECTURE-AUDIT.md) (الملف، السطر/السبب، الأثر الإنتاجي، والإصلاح المقترح).
2. أكمل خطة الإصدار [`docs/RELEASE-PLAN.md`](./docs/RELEASE-PLAN.md).
3. أرسل تقرير التدقيق للـ AI Tutor للمراجعة والاعتماد (الحد الأدنى لاجتياز Milestone 1: اكتشاف **≥ 7 من 8 عيوب** بشكل مستقل).

## المرحلة 2 — الإصلاح وبناء خط الـ CD الكامل (`Milestone 2`)
بعد اعتماد التدقيق، ستصلح العيوب الثمانية وتُكمل `cd-platform.yml` و `rollback-platform.yml` و `toggle-feature.yml`، وتُطلق `v1.0.0` عبر **Staging VPS → Production VPS (Ring 0 → 10% → 30% → 100% GA)**.

## المرحلة 3 — اختبار الصمود الحي (`Milestone 3: Live Incident Gauntlet`)
تحت حمل كتابة مستمر (`deploy/scripts/load-probe.sh`):
- **Challenge A:** إطلاق `v2.0.0` مع Expand Migration + عطل `CANARY_ERROR_RATE_PERCENT=20` والتحقق من Canary Auto-Abort & Zero Data Loss.
- **Challenge B:** تمرير Emergency Hotfix `v2.0.1` عبر الـ Pipeline بالكامل + تفعيل Feature Flag بدون Restart.
- **Challenge C:** اختبار `rollback-platform.yml` إلى `v1.0.0` دون فقدان أي صف كُتب حديثاً، ثم إكمال `v3.0.0` Contract Migration بموافقة صريحة.
