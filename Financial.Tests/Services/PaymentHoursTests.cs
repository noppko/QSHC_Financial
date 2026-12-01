using Financial.Models.Dashboard;
using Financial.Services.Dashboard;
using FluentAssertions;
using System.Data;

namespace Financial.Tests.Services
{
    /// <summary>สรุปช่วงเวลาชำระเงิน (รายวัน × รายชั่วโมง) — ข้อมูลสมมติ</summary>
    public class PaymentHoursTests
    {
        private static readonly DateOnly D1 = new(2026, 11, 13), D2 = new(2026, 11, 14);

        [Fact]
        public void Build_AveragesPerDayWithData_FindsPeakHours_AndWait()
        {
            PaymentHourRow[] rows =
            [
                new(PaymentHourRow.FINDIS, "O", D1, 9, 20, 0, WaitMinutes: 400, WaitCount: 20),
                new(PaymentHourRow.FINDIS, "O", D1, 10, 40, 0, WaitMinutes: 1200, WaitCount: 40),
                new(PaymentHourRow.FINDIS, "O", D2, 10, 30, 0, WaitMinutes: 600, WaitCount: 30),
                new(PaymentHourRow.FINDIS, "O", D2, 14, 10, 0),
                new(PaymentHourRow.FINDIS, "I", D1, 11, 4, 0),
                new(PaymentHourRow.RECEIPT, "-", D1, 10, 12, 24_000m),
            ];

            var r = PaymentHoursBuilder.Build(D1, new DateOnly(2026, 11, 20), rows);

            r.Days.Should().HaveCount(2, "นับเฉพาะวันที่มีข้อมูล");
            r.Hours.Should().StartWith(6).And.EndWith(20);
            var ten = r.ByHour.Single(h => h.Hour == 10);
            ten.OpdPerDay.Should().Be(35, "(40 + 30) / 2 วัน");
            ten.AvgWaitMinutes.Should().Be(25.7, "(1200 + 600) / 70");
            ten.ReceiptsPerDay.Should().Be(6);
            ten.AmountPerDay.Should().Be(12_000m);
            r.PeakHours.Select(p => p.Hour).Should().Equal(10, 9, 14);
            r.MaxCell.Should().Be(40);
            r.Days[0].OpdByHour[10].Should().Be(40);
            r.Days[0].IpdTotal.Should().Be(4);
            r.ByHour.Single(h => h.Hour == 14).AvgWaitMinutes.Should().BeNull("ไม่มีเวลาออกห้องตรวจ");
        }

        [Fact]
        public void Build_NoData_IsEmptyButValid()
        {
            var r = PaymentHoursBuilder.Build(D1, D2, []);
            r.Days.Should().BeEmpty();
            r.PeakHours.Should().BeEmpty();
            r.OpdPerDay.Should().Be(0);
        }

        [Fact]
        public void ReadPaymentHours_MapsColumns()
        {
            var t = new DataTable();
            foreach (var c in new[] { "Kind", "Side", "Day", "Hour", "Count", "Amount", "WaitMinutes", "WaitCount" })
                t.Columns.Add(c, c switch { "Kind" or "Side" => typeof(string), "Day" => typeof(DateTime), "Amount" => typeof(decimal), _ => typeof(int) });
            t.Rows.Add("FINDIS", "O", new DateTime(2026, 11, 13), 10, 40, 0m, 1200, 40);
            t.Rows.Add("RECEIPT", "-", new DateTime(2026, 11, 13), 10, 12, 24_000m, 0, 0);

            using var reader = t.CreateDataReader();
            HisFinanceDashboardService.ReadPaymentHours(reader).Should().Equal(
                new PaymentHourRow("FINDIS", "O", D1, 10, 40, 0m, 1200, 40),
                new PaymentHourRow("RECEIPT", "-", D1, 10, 12, 24_000m, 0, 0));
        }

        [Fact]
        public void Sql_IsReadOnly_AndUsesFindisAndReceipts()
        {
            var name = typeof(HisFinanceDashboardService).Assembly.GetManifestResourceNames().Single(n => n.EndsWith("report-payment-hours.sql"));
            using var stream = typeof(HisFinanceDashboardService).Assembly.GetManifestResourceStream(name)!;
            var text = new StreamReader(stream).ReadToEnd();
            text.Should().Contain("44225").And.Contain("PatientPaymentDetail").And.Contain("WITH (NOLOCK)");
            text.Should().NotContainAny("INSERT", "UPDATE ", "DELETE", "EXEC");
        }

        [Fact]
        public void PendingOpdSql_UsesAsOfForReplay()
        {
            var name = typeof(HisFinanceDashboardService).Assembly.GetManifestResourceNames().Single(n => n.EndsWith("dashboard-pending-opd.sql"));
            using var stream = typeof(HisFinanceDashboardService).Assembly.GetManifestResourceStream(name)!;
            var text = new StreamReader(stream).ReadToEnd();
            text.Should().Contain("e.CWhen <= @asof").And.Contain("h.CWhen <= @asof").And.NotContain("@tomorrow");
        }
    }
}
