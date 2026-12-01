namespace Financial.Models.Dashboard
{
    /// <summary>
    /// แถวจาก report-payment-hours.sql — 1 แถว = ชนิด × ฝั่ง × วัน × ชั่วโมง
    /// </summary>
    /// <param name="Kind">FINDIS = ผู้ป่วยปิดบัญชีเสร็จ · RECEIPT = ใบเสร็จรับเงิน</param>
    /// <param name="Side">O / I (FINDIS) · "-" (RECEIPT)</param>
    /// <param name="WaitMinutes">ผลรวมนาทีออกห้องตรวจ → FINDIS (OPD) — หาร WaitCount เป็นค่าเฉลี่ย</param>
    public sealed record PaymentHourRow(string Kind, string Side, DateOnly Day, int Hour, int Count, decimal Amount, int WaitMinutes = 0, int WaitCount = 0)
    {
        public const string FINDIS = "FINDIS";
        public const string RECEIPT = "RECEIPT";
    }

    /// <summary>สรุปรายชั่วโมง (เฉลี่ยต่อวันที่มีข้อมูล)</summary>
    public sealed record PaymentHourSummary(int Hour, double OpdPerDay, double IpdPerDay, double ReceiptsPerDay, decimal AmountPerDay, double? AvgWaitMinutes, int OpdTotal)
    {
        public string Label => $"{Hour:00}:00–{Hour:00}:59";
    }

    /// <summary>1 วันในตาราง heatmap: ผู้ป่วยนอกปิดบัญชีต่อชั่วโมง</summary>
    public sealed record PaymentDay(DateOnly Day, IReadOnlyDictionary<int, int> OpdByHour, int OpdTotal, int IpdTotal, int Receipts, decimal Amount);

    public sealed class PaymentHoursReport
    {
        public DateOnly From { get; init; }
        public DateOnly To { get; init; }
        public IReadOnlyList<int> Hours { get; init; } = [];
        public IReadOnlyList<PaymentDay> Days { get; init; } = [];
        public IReadOnlyList<PaymentHourSummary> ByHour { get; init; } = [];
        /// <summary>ชั่วโมงที่ผู้ป่วยนอกปิดบัญชีมากที่สุด 3 อันดับ (เฉลี่ยต่อวัน)</summary>
        public IReadOnlyList<PaymentHourSummary> PeakHours { get; init; } = [];
        public int MaxCell { get; init; }
        public IReadOnlyList<string> Warnings { get; init; } = [];

        public double OpdPerDay => Days.Count == 0 ? 0 : Days.Average(d => d.OpdTotal);
    }

    public static class PaymentHoursBuilder
    {
        public const int DEFAULT_FIRST_HOUR = 6;
        public const int DEFAULT_LAST_HOUR = 20;

        /// <summary>วันที่มีข้อมูลเท่านั้นที่นับเป็นตัวหาร (วันหยุดที่ไม่มีผู้ป่วยไม่ดึงค่าเฉลี่ยลง)</summary>
        public static PaymentHoursReport Build(DateOnly from, DateOnly to, IReadOnlyList<PaymentHourRow> rows, IReadOnlyList<string>? warnings = null)
        {
            var present = rows.Select(r => r.Hour).ToList();
            var first = Math.Min(DEFAULT_FIRST_HOUR, present.Count == 0 ? DEFAULT_FIRST_HOUR : present.Min());
            var last = Math.Max(DEFAULT_LAST_HOUR, present.Count == 0 ? DEFAULT_LAST_HOUR : present.Max());
            var hours = Enumerable.Range(first, last - first + 1).ToList();

            var days = rows.Select(r => r.Day).Distinct().Order()
                .Select(day =>
                {
                    var dayRows = rows.Where(r => r.Day == day).ToList();
                    var opd = dayRows.Where(r => r.Kind == PaymentHourRow.FINDIS && r.Side == "O").GroupBy(r => r.Hour).ToDictionary(g => g.Key, g => g.Sum(r => r.Count));
                    return new PaymentDay(day, opd, opd.Values.Sum(),
                        dayRows.Where(r => r.Kind == PaymentHourRow.FINDIS && r.Side == "I").Sum(r => r.Count),
                        dayRows.Where(r => r.Kind == PaymentHourRow.RECEIPT).Sum(r => r.Count),
                        dayRows.Where(r => r.Kind == PaymentHourRow.RECEIPT).Sum(r => r.Amount));
                })
                .ToList();

            var dayCount = Math.Max(1, days.Count);
            var byHour = hours.Select(h =>
            {
                var hr = rows.Where(r => r.Hour == h).ToList();
                var opd = hr.Where(r => r.Kind == PaymentHourRow.FINDIS && r.Side == "O").ToList();
                var waitCount = opd.Sum(r => r.WaitCount);
                return new PaymentHourSummary(h,
                    Math.Round(opd.Sum(r => r.Count) / (double)dayCount, 1),
                    Math.Round(hr.Where(r => r.Kind == PaymentHourRow.FINDIS && r.Side == "I").Sum(r => r.Count) / (double)dayCount, 1),
                    Math.Round(hr.Where(r => r.Kind == PaymentHourRow.RECEIPT).Sum(r => r.Count) / (double)dayCount, 1),
                    Math.Round(hr.Where(r => r.Kind == PaymentHourRow.RECEIPT).Sum(r => r.Amount) / dayCount, 2),
                    waitCount == 0 ? null : Math.Round(opd.Sum(r => r.WaitMinutes) / (double)waitCount, 1),
                    opd.Sum(r => r.Count));
            }).ToList();

            return new PaymentHoursReport
            {
                From = from,
                To = to,
                Hours = hours,
                Days = days,
                ByHour = byHour,
                PeakHours = byHour.Where(h => h.OpdTotal > 0).OrderByDescending(h => h.OpdPerDay).ThenBy(h => h.Hour).Take(3).ToList(),
                MaxCell = days.SelectMany(d => d.OpdByHour.Values).DefaultIfEmpty(0).Max(),
                Warnings = warnings ?? [],
            };
        }
    }
}
