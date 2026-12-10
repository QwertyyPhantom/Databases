// Клієнтська валідація форм і графіки головної сторінки.

// --- Валідація: правила беруться з атрибутів required / pattern / min / max / minlength,
//     текст помилки — з data-msg. Сервер повторно перевіряє ті самі правила.
function fieldError(input) {
    const v = input.value.trim();
    if (input.required && !v) return "Обов'язкове поле";
    if (!v) return "";
    if (input.pattern && !new RegExp("^(?:" + input.pattern + ")$").test(v)) return input.dataset.msg || "Неправильний формат";
    if (input.type === "email" && !/^[^@\s]+@[^@\s]+\.[a-zA-Z]{2,}$/.test(v)) return input.dataset.msg || "Неправильний email";
    if (input.type === "number") {
        const n = Number(v);
        if (Number.isNaN(n)) return "Має бути число";
        if (input.min !== "" && n < Number(input.min)) return input.dataset.msg || `Не менше ${input.min}`;
        if (input.max !== "" && n > Number(input.max)) return input.dataset.msg || `Не більше ${input.max}`;
    }
    if (input.minLength > 0 && v.length < input.minLength) return input.dataset.msg || `Щонайменше ${input.minLength} символів`;
    if (input.dataset.same) {
        const other = input.form.elements[input.dataset.same];
        if (other && other.value !== input.value) return input.dataset.msg || "Значення не збігаються";
    }
    return "";
}

function showError(input, text) {
    let box = input.parentElement.querySelector(".err.js");
    if (!box) {
        box = document.createElement("div");
        box.className = "err js";
        input.insertAdjacentElement("afterend", box);
    }
    box.textContent = text;
    box.hidden = !text;
    input.classList.toggle("bad", !!text);
}

document.querySelectorAll("form[data-validate]").forEach(form => {
    const inputs = form.querySelectorAll("input, select, textarea");
    inputs.forEach(input => {
        if ("upper" in input.dataset) input.addEventListener("input", () => { input.value = input.value.toUpperCase(); });
        input.addEventListener("blur", () => showError(input, fieldError(input)));
        input.addEventListener("input", () => { if (input.classList.contains("bad")) showError(input, fieldError(input)); });
    });
    form.addEventListener("submit", ev => {
        let first = null;
        inputs.forEach(input => {
            if (input.type === "hidden") return;
            const msg = fieldError(input);
            showError(input, msg);
            if (msg && !first) first = input;
        });
        if (first) { ev.preventDefault(); first.focus(); }
    });
});

// --- Підтвердження небезпечних дій
document.querySelectorAll("form[data-confirm]").forEach(f =>
    f.addEventListener("submit", ev => { if (!confirm(f.dataset.confirm)) ev.preventDefault(); }));

// --- Графіки (Chart.js)
function drawDashboard(d) {
    const palette = ["#1f6feb", "#2da44e", "#d29922", "#cf222e", "#8250df", "#0a7ea4", "#bf3989", "#57606a"];
    const opts = { plugins: { legend: { display: false } }, maintainAspectRatio: false };
    const make = (id, type, rows, extra = {}) => new Chart(document.getElementById(id), {
        type,
        data: { labels: rows.map(r => r.label),
                datasets: [{ data: rows.map(r => r.value), backgroundColor: type === "line" ? "#1f6feb33" : palette,
                             borderColor: "#1f6feb", fill: type === "line", tension: 0.3 }] },
        options: { ...opts, ...extra },
    });
    make("c_revenue", "line", d.revenue);
    make("c_status", "doughnut", d.status, { plugins: { legend: { position: "right" } } });
    make("c_category", "bar", d.category);
    make("c_mechanics", "bar", d.mechanics, { indexAxis: "y" });
}
