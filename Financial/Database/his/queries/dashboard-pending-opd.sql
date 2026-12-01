-- Dashboard: ผู้ป่วยนอก (OPD + ER) ที่รอชำระเงินขณะนี้ (สำหรับ 3D Digital Twin)
-- จุดการเงิน (HO63Database service-points.md, codes.md):
--   ประเภท visit = OUPAT 1705 (OPD) และ AEPAT 1706 (ER — แอปแสดงป้าย ER)
--   เริ่มรอ = ออกจากห้องตรวจ: SEEEN 1361 (Examination Completed) หรือ CHKOUT 28029 ที่เกิดก่อน
--     หมอบางคนกดลัดเมนู ไม่มี SEEEN/CHKOUT → ถ้ามี SNDDOC 44186 (Send to Doctor) แล้ว ใช้เหตุการณ์แรกที่ตามมา:
--     สั่งยา (RAISED หลัง SNDDOC) / จ่ายยา PHADIS 44226 / การเงินรับเรื่อง BLINP 44764  (คอลัมน์ WaitStartSource บอกที่มา)
--   การเงินรับเรื่อง = BLINP 44764 · จบการรอ = FINDIS 44225 เท่านั้น (รับยาแล้วแต่ยังไม่ชำระ = ยังรอจ่าย)
--   รอชำระ = visit วันนี้ที่เริ่มรอแล้ว ยังไม่มี FINDIS และเริ่มรอไม่เกิน 8 ชม. (wait-definitions.md)
--   LocationCode = รหัสคลินิก (Location.Code) ใช้แยกห้องการเงิน Premium Clinic (Dashboard:PremiumClinicCodes)
--   ยอดเงิน = ค่าใช้จ่ายรวมของ visit SUM(PatientBillableItem.NetAmount)
--   สิทธิ = PatientVisitPayor ลำดับแรก (PAYRTP 13838 PRIMARY) → กลุ่มผู้จ่าย PYRACAT
--   ยา (HO63Database pharm-status.sql, service-points.md 2026-11-13): คำสั่งยา PatientOrder.ORDCTUID 48581
--     log PatientOrderDetailHistory.ORDSTUID: RAISED สั่ง → VERFD เภสัชคัดกรอง → DISPE จ่าย (+ CANCLD/DISPCANCL)
--     การเงินคิดค่ายาได้หลังเภสัชคัดกรอง (VERFD ก่อน BLINP 99%) → แอปนับเวลารอการเงินของคนที่มียาจาก
--     MAX(เริ่มรอ, เภสัชคัดกรองครั้งล่าสุด) · ยังไม่คัดกรอง = "รอเภสัชคัดกรอง" (ยังไม่นับเวลารอการเงิน)
--   แอปตัดผู้ป่วยที่ไม่มียาค้างจ่าย (DrugItems − DrugDispensed ≤ 0) และค่าใช้จ่าย 0 ออก (กลับบ้านได้เลย ไม่ต้องรอการเงิน)
-- ไม่คืน HN/ชื่อ — คืนเฉพาะ VisitUid ซึ่งแอปจะแสดงเป็นรหัสอ้างอิงแบบย่อ
-- params: @today (00:00 ของวันที่ดู), @asof (เวลาที่ดู — สด = ขณะนี้, ย้อนหลัง = เวลาที่เลือก), @since (= @asof − 8 ชม.)
--   ทุกเหตุการณ์/ประวัติยานับเฉพาะที่เกิดไม่เกิน @asof → เล่นย้อนหลังแบบ HOFLOW ได้ (ยอดเงินเป็นยอดปัจจุบัน)
WITH ev AS (
    SELECT e.PatientVisitUID AS pv,
           MIN(CASE WHEN e.DepartmentUID IN (28029, 1361) THEN e.CWhen END)  AS chkAt,
           MIN(CASE WHEN e.DepartmentUID = 44186 THEN e.CWhen END)           AS sentToDoctorAt,
           MIN(CASE WHEN e.DepartmentUID = 44226 THEN e.CWhen END)           AS dispensedAt,
           MIN(CASE WHEN e.DepartmentUID = 44764 THEN e.CWhen END)           AS billingAt,
           MAX(CASE WHEN e.DepartmentUID = 44225 THEN 1 ELSE 0 END)          AS done
    FROM PatientServiceEvent e WITH (NOLOCK)
    JOIN PatientVisit v WITH (NOLOCK)
      ON v.UID = e.PatientVisitUID AND v.ENTYPUID IN (1705, 1706) AND v.StatusFlag = 'A'
    WHERE e.CWhen >= @today AND e.CWhen <= @asof
      AND e.StatusFlag = 'A'
      AND e.DepartmentUID IN (28029, 1361, 44186, 44226, 44764, 44225)
    GROUP BY e.PatientVisitUID
)
SELECT ev.pv                                     AS VisitUid,
       st.startAt                                AS WaitingSince,
       CASE WHEN ev.billingAt IS NULL THEN 0 ELSE 1 END AS InBilling,
       ISNULL(loc.Name, N'-')                    AS LocationName,
       loc.Code                                  AS LocationCode,
       ISNULL(pay.PayorCategoryCode, '?')        AS PayorCategoryCode,
       ISNULL(pay.PayorCategory, N'(ไม่ระบุ)')   AS PayorCategory,
       ISNULL(amt.Amount, 0)                     AS Amount,
       ISNULL(rx.nRaised, 0) - ISNULL(rx.nCancelled, 0) AS DrugItems,
       ISNULL(rx.nVerified, 0)                   AS DrugVerified,
       ISNULL(rx.nDispensed, 0)                  AS DrugDispensed,
       rx.verifiedAt                             AS DrugVerifiedAt,
       CASE WHEN v.ENTYPUID = 1706 THEN 1 ELSE 0 END AS IsEmergency,
       st.source                                 AS WaitStartSource
FROM ev
JOIN PatientVisit v WITH (NOLOCK) ON v.UID = ev.pv
LEFT JOIN Location loc WITH (NOLOCK) ON loc.UID = v.LocationUID
OUTER APPLY (
    SELECT TOP 1 PCAT.ValueCode AS PayorCategoryCode, PCAT.Description AS PayorCategory
    FROM PatientVisitPayor vp WITH (NOLOCK)
    LEFT JOIN PayorDetail PD WITH (NOLOCK)      ON PD.UID = vp.PayorUID
    LEFT JOIN ReferenceValue PCAT WITH (NOLOCK) ON PCAT.UID = PD.PYRACATUID
    WHERE vp.PatientVisitUID = ev.pv AND vp.StatusFlag = 'A'
    ORDER BY CASE WHEN vp.PAYRTPUID = 13838 THEN 0 ELSE 1 END, vp.UID
) pay
OUTER APPLY (
    SELECT CAST(SUM(bi.NetAmount) AS DECIMAL(18,2)) AS Amount
    FROM PatientBillableItem bi WITH (NOLOCK)
    WHERE bi.PatientVisitUID = ev.pv AND bi.StatusFlag = 'A'
) amt
OUTER APPLY (
    SELECT SUM(CASE WHEN rv.ValueCode = 'RAISED' THEN 1 ELSE 0 END)                  AS nRaised,
           SUM(CASE WHEN rv.ValueCode = 'VERFD'  THEN 1 ELSE 0 END)                  AS nVerified,
           SUM(CASE WHEN rv.ValueCode = 'DISPE'  THEN 1 ELSE 0 END)                  AS nDispensed,
           SUM(CASE WHEN rv.ValueCode IN ('CANCLD', 'DISPCANCL') THEN 1 ELSE 0 END) AS nCancelled,
           MAX(CASE WHEN rv.ValueCode = 'VERFD'  THEN h.CWhen END)                  AS verifiedAt
    FROM PatientOrder po WITH (NOLOCK)
    JOIN PatientOrderDetail pod WITH (NOLOCK)         ON pod.PatientOrderUID = po.UID
    JOIN PatientOrderDetailHistory h WITH (NOLOCK)    ON h.PatientOrderDetailUID = pod.UID AND h.CWhen <= @asof
    JOIN ReferenceValue rv WITH (NOLOCK)              ON rv.UID = h.ORDSTUID
    WHERE po.PatientVisitUID = ev.pv AND po.ORDCTUID = 48581 AND po.StatusFlag = 'A'
) rx
-- สั่งยาครั้งแรกหลัง Send to Doctor (เฉพาะ visit ที่ไม่มี SEEEN/CHKOUT) — แยก subquery เพราะ SQL Server ห้ามใช้คอลัมน์ภายนอกปนในฟังก์ชันรวม
OUTER APPLY (
    SELECT MIN(h.CWhen) AS orderedAfterDoctorAt
    FROM PatientOrder po WITH (NOLOCK)
    JOIN PatientOrderDetail pod WITH (NOLOCK)         ON pod.PatientOrderUID = po.UID
    JOIN PatientOrderDetailHistory h WITH (NOLOCK)    ON h.PatientOrderDetailUID = pod.UID AND h.CWhen <= @asof
    JOIN ReferenceValue rv WITH (NOLOCK)              ON rv.UID = h.ORDSTUID
    WHERE ev.chkAt IS NULL AND ev.sentToDoctorAt IS NOT NULL
      AND po.PatientVisitUID = ev.pv AND po.ORDCTUID = 48581 AND po.StatusFlag = 'A'
      AND rv.ValueCode = 'RAISED' AND h.CWhen >= ev.sentToDoctorAt
) rxd
-- เวลาเริ่มรอ + ที่มา: ออกห้องตรวจ (EXAM) · ไม่มี → หลัง Send to Doctor ใช้เหตุการณ์แรกของ สั่งยา (DRUG_ORDER) / จ่ายยา (DISPENSED) / การเงินรับเรื่อง (BILLING)
OUTER APPLY (
    SELECT TOP 1 x.startAt, x.source
    FROM (VALUES
            (ev.chkAt, 'EXAM', 0),
            (CASE WHEN ev.chkAt IS NULL AND ev.sentToDoctorAt IS NOT NULL THEN rxd.orderedAfterDoctorAt END, 'DRUG_ORDER', 1),
            (CASE WHEN ev.chkAt IS NULL AND ev.sentToDoctorAt IS NOT NULL AND ev.dispensedAt >= ev.sentToDoctorAt THEN ev.dispensedAt END, 'DISPENSED', 1),
            (CASE WHEN ev.chkAt IS NULL AND ev.sentToDoctorAt IS NOT NULL AND ev.billingAt >= ev.sentToDoctorAt THEN ev.billingAt END, 'BILLING', 1)
         ) x(startAt, source, pri)
    WHERE x.startAt IS NOT NULL
    ORDER BY x.pri, x.startAt
) st
WHERE ev.done = 0
  AND st.startAt IS NOT NULL
  AND st.startAt >= @since
