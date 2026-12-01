// เล่นย้อนหลังแบบ HOFLOW: เลือกวันที่ + เลื่อนเวลา 07:00–20:00 (ทีละ 5 นาที) → 3D และตารางแสดงผู้ป่วยนอกที่รอชำระ ณ เวลานั้น
// "เวลาจริง" = กลับไปใช้ข้อมูลสด (refresh อัตโนมัติทุก 60 วินาที) · IPD แสดงเฉพาะเวลาจริง
(function () {
    const root = document.getElementById("twinReplay");
    if (!root) return;
    const dateInput = document.getElementById("replayDate");
    const slider = document.getElementById("replayTime");
    const label = document.getElementById("replayLabel");
    const liveBtn = document.getElementById("replayLive");
    const liveText = document.getElementById("replayLiveText");
    const note = document.getElementById("replayNote");
    const OPEN = Number(root.dataset.open), CLOSE = Number(root.dataset.close);
    const pad = n => String(n).padStart(2, "0");
    const hhmm = m => `${pad(Math.floor(m / 60))}:${pad(m % 60)}`;
    const nowMinutes = () => { const d = new Date(); return d.getHours() * 60 + d.getMinutes(); };
    const todayIso = () => { const d = new Date(); return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`; };
    let timer = null, seq = 0;

    // วันนี้เลื่อนได้ถึงเวลาปัจจุบัน · วันก่อนหน้าเลื่อนได้ทั้งช่วง
    function sliderMax() {
        return dateInput.value === todayIso() ? Math.max(OPEN, Math.min(CLOSE, nowMinutes())) : CLOSE;
    }

    function setLiveUi(live) {
        liveBtn.disabled = live;
        liveText.textContent = live ? "เวลาจริง" : "กลับสู่เวลาจริง";
        liveBtn.className = live
            ? "inline-flex items-center gap-1.5 rounded-full border border-emerald-200 bg-emerald-50 px-3 py-1 text-xs font-medium text-emerald-700 disabled:cursor-default"
            : "inline-flex items-center gap-1.5 rounded-full border border-brand-500 px-3 py-1 text-xs font-medium text-brand-700 hover:bg-brand-50";
        root.classList.toggle("bg-amber-50", !live);
        root.classList.toggle("bg-sand-50/60", live);
    }

    function goLive() {
        window.app.replay = null;
        dateInput.value = todayIso();
        slider.max = String(sliderMax());
        slider.value = slider.max;
        label.textContent = "สด";
        note.textContent = "เลื่อนเวลาเพื่อดูผู้ป่วยนอกที่รอชำระ ณ เวลานั้น (IPD แสดงเฉพาะเวลาจริง)";
        setLiveUi(true);
        const d = window.__dashboardData;
        if (d) {
            window.app.pending.renderTable(d);
            document.dispatchEvent(new CustomEvent("dashboard:data", { detail: d }));
        }
    }

    async function load() {
        const at = hhmm(Number(slider.value));
        const id = ++seq;
        label.textContent = at;
        note.innerHTML = '<span class="spinner"></span> กำลังโหลด…';
        try {
            const r = await app.json(`${root.dataset.url}?date=${encodeURIComponent(dateInput.value)}&at=${encodeURIComponent(at)}`);
            if (id !== seq) return; // มีการเลื่อนใหม่ระหว่างรอ
            window.app.replay = { asOf: r.AsOf };
            const data = { PendingPayments: r.PendingPayments, Replay: true };
            window.app.pending.renderTable(data, window.app.replay);
            document.dispatchEvent(new CustomEvent("dashboard:data", { detail: data }));
            const asOf = new Date(r.AsOf);
            note.textContent = `ข้อมูลย้อนหลัง ณ ${asOf.toLocaleDateString("th-TH", { day: "numeric", month: "short", year: "numeric" })} ${at} น. · ผู้ป่วยนอกรอชำระ ${r.PendingPayments.length} ราย (IPD แสดงเฉพาะเวลาจริง)`;
        } catch (err) {
            if (id === seq) note.innerHTML = `<span class="text-red-600">${app.escapeHtml(err.message)}</span>`;
        }
    }

    function schedule() {
        clearTimeout(timer);
        // วันนี้ + เลื่อนสุดขวา = กลับเวลาจริง
        if (dateInput.value === todayIso() && Number(slider.value) >= sliderMax()) { goLive(); return; }
        setLiveUi(false);
        label.textContent = hhmm(Number(slider.value));
        timer = setTimeout(load, 250);
    }

    slider.addEventListener("input", schedule);
    dateInput.addEventListener("change", () => {
        if (!dateInput.value) return;
        slider.max = String(sliderMax());
        if (dateInput.value !== todayIso()) slider.value = String(Math.min(Number(slider.value), sliderMax()) || 17 * 60);
        schedule();
    });
    liveBtn.addEventListener("click", goLive);

    // ลิงก์ตรงแบบ HOFLOW: ?date=YYYY-MM-DD&at=HH:mm
    const q = new URLSearchParams(location.search);
    const qAt = q.get("at"), qDate = q.get("date");
    goLive();
    if (qDate || qAt) {
        if (qDate) dateInput.value = qDate;
        slider.max = String(sliderMax());
        if (qAt && /^\d{1,2}:\d{2}$/.test(qAt)) { const [h, m] = qAt.split(":").map(Number); slider.value = String(h * 60 + m); }
        schedule();
    }
    // วันนี้: ขยายขอบเขตตัวเลื่อนตามเวลาที่เดินไป
    setInterval(() => { if (!window.app.replay) { slider.max = String(sliderMax()); slider.value = slider.max; } }, 60_000);
})();
