-- สรุปช่วงเวลาที่ผู้ป่วยชำระเงิน (รายวัน × รายชั่วโมง) — อ่านอย่างเดียว ตัวเลขรวม ไม่มี PHI
--   FINDIS = ผู้ป่วย (visit) ที่ปิดบัญชีการเงินเสร็จ (PatientServiceEvent 44225, ครั้งแรกของ visit) แยก OPD (OUPAT+ER) / IPD
--   RECEIPT = ใบเสร็จรับเงิน (PatientPaymentDetail ตาม PaidDttm) ไม่รวมคืนเงิน/มัดจำ — เงื่อนไขเดียวกับ dashboard-collections.sql
--   WaitMinutes (FINDIS OPD) = ผลรวมนาทีจากออกห้องตรวจ (SEEEN/CHKOUT) ถึง FINDIS — แอปหารเป็นค่าเฉลี่ยต่อชั่วโมง
-- params: @from, @to (datetime, @to exclusive)
WITH fin AS (
    SELECT e.PatientVisitUID AS pv, MIN(e.CWhen) AS finAt
    FROM PatientServiceEvent e WITH (NOLOCK)
    WHERE e.DepartmentUID = 44225 AND e.StatusFlag = 'A'
      AND e.CWhen >= @from AND e.CWhen < @to
    GROUP BY e.PatientVisitUID
), finv AS (
    SELECT fin.pv, fin.finAt,
           CASE WHEN v.ENTYPUID = 1379 THEN 'I' ELSE 'O' END AS Side,
           (SELECT MIN(x.CWhen) FROM PatientServiceEvent x WITH (NOLOCK)
             WHERE x.PatientVisitUID = fin.pv AND x.DepartmentUID IN (1361, 28029) AND x.StatusFlag = 'A' AND x.CWhen <= fin.finAt
               AND x.CWhen >= DATEADD(HOUR, -12, fin.finAt)) AS examAt
    FROM fin
    JOIN PatientVisit v WITH (NOLOCK) ON v.UID = fin.pv AND v.StatusFlag = 'A' AND v.ENTYPUID IN (1705, 1706, 1379)
)
SELECT 'FINDIS'                                   AS Kind,
       Side                                       AS Side,
       CAST(finAt AS DATE)                        AS Day,
       DATEPART(HOUR, finAt)                      AS Hour,
       COUNT(*)                                   AS Count,
       CAST(0 AS DECIMAL(18,2))                   AS Amount,
       SUM(CASE WHEN Side = 'O' AND examAt IS NOT NULL THEN DATEDIFF(MINUTE, examAt, finAt) ELSE 0 END) AS WaitMinutes,
       SUM(CASE WHEN Side = 'O' AND examAt IS NOT NULL THEN 1 ELSE 0 END) AS WaitCount
FROM finv
GROUP BY Side, CAST(finAt AS DATE), DATEPART(HOUR, finAt)
UNION ALL
SELECT 'RECEIPT', '-',
       CAST(PPD.PaidDttm AS DATE),
       DATEPART(HOUR, PPD.PaidDttm),
       COUNT(*),
       CAST(SUM(PPD.Amount) AS DECIMAL(18,2)),
       0, 0
FROM PatientPaymentDetail PPD WITH (NOLOCK)
WHERE PPD.PaidDttm >= @from AND PPD.PaidDttm < @to
  AND PPD.StatusFlag = 'A'
  AND ISNULL(PPD.IsRefund, 'N') <> 'Y'
  AND PPD.IsAdvance IS NULL
GROUP BY CAST(PPD.PaidDttm AS DATE), DATEPART(HOUR, PPD.PaidDttm)
