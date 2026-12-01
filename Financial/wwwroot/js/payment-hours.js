// กราฟช่วงเวลาชำระเงิน: แท่ง = ปิดบัญชีเฉลี่ยต่อวัน (OPD/IPD), เส้น = เวลารอเฉลี่ย OPD (แกนขวา)
(function () {
    const el = document.getElementById("hourChart");
    const dataEl = document.getElementById("hourChartData");
    if (!el || !dataEl || !window.Chart) return;
    const d = JSON.parse(dataEl.textContent);
    new Chart(el, {
        data: {
            labels: d.labels,
            datasets: [
                { type: "bar", label: "OPD ปิดบัญชี (ราย/วัน)", data: d.opd, backgroundColor: "#ea580c", borderRadius: 4, stack: "n" },
                { type: "bar", label: "IPD ปิดบัญชี (ราย/วัน)", data: d.ipd, backgroundColor: "#292524", borderRadius: 4, stack: "n" },
                { type: "line", label: "รอเฉลี่ย OPD (นาที)", data: d.wait, borderColor: "#7c3aed", backgroundColor: "#7c3aed", yAxisID: "wait", tension: 0.3, spanGaps: true, pointRadius: 3 },
            ],
        },
        options: {
            maintainAspectRatio: false,
            interaction: { mode: "index", intersect: false },
            plugins: { legend: { position: "bottom", labels: { font: { family: "Kanit" } } } },
            scales: {
                x: { stacked: true, grid: { display: false } },
                y: { stacked: true, beginAtZero: true, title: { display: true, text: "ราย/วัน" } },
                wait: { position: "right", beginAtZero: true, grid: { display: false }, title: { display: true, text: "นาที" } },
            },
        },
    });
})();
