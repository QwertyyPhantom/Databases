"""Генерація звітів: Excel (openpyxl) і PDF (fpdf2 зі шрифтом DejaVu, що підтримує кирилицю)."""
from io import BytesIO

from fpdf import FPDF
from openpyxl import Workbook
from openpyxl.chart import BarChart, Reference
from openpyxl.styles import Alignment, Font, PatternFill

from .db import fetch, fetch_one

FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
FONT_B = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
STATUS = {"new": "новий", "in_progress": "у роботі", "waiting_parts": "чекає запчастин", "done": "виконано", "cancelled": "скасовано"}


def period_summary(date_from, date_to):
    p = {"df": date_from, "dt": date_to}
    return {
        "totals": fetch_one("""SELECT COUNT(*) AS orders, COUNT(*) FILTER (WHERE status = 'done') AS done,
                                      COALESCE(SUM(total_amount) FILTER (WHERE status = 'done'), 0) AS turnover,
                                      COALESCE(SUM(paid), 0) AS paid, COALESCE(ROUND(AVG(total_amount) FILTER (WHERE status = 'done'), 2), 0) AS avg_check
                               FROM v_orders WHERE opened_at >= %(df)s::date AND opened_at < %(dt)s::date + 1""", p),
        "months": fetch("""SELECT to_char(date_trunc('month', paid_at), 'YYYY-MM') AS month, COUNT(*) AS payments,
                                  SUM(amount) AS revenue
                           FROM payments WHERE paid_at >= %(df)s::date AND paid_at < %(dt)s::date + 1
                           GROUP BY 1 ORDER BY 1""", p),
        "mechanics": fetch("""SELECT e.full_name, COUNT(DISTINCT os.order_id) AS orders, SUM(os.hours) AS hours, SUM(os.price) AS works
                              FROM order_services os JOIN employees e ON e.employee_id = os.mechanic_id
                              JOIN repair_orders o USING (order_id)
                              WHERE o.opened_at >= %(df)s::date AND o.opened_at < %(dt)s::date + 1
                              GROUP BY e.full_name ORDER BY works DESC""", p),
        "orders": fetch("""SELECT order_id, opened_at, closed_at, status, client, plate, car, works_sum, parts_sum,
                                  total_amount, paid
                           FROM v_orders WHERE opened_at >= %(df)s::date AND opened_at < %(dt)s::date + 1
                           ORDER BY opened_at""", p),
    }


def excel(date_from, date_to) -> bytes:
    s = period_summary(date_from, date_to)
    wb = Workbook()
    head_font, head_fill = Font(bold=True, color="FFFFFF"), PatternFill("solid", fgColor="1F4E79")

    def sheet(ws, title, headers, rows, widths):
        ws.title = title
        ws.append(headers)
        for cell in ws[1]:
            cell.font, cell.fill, cell.alignment = head_font, head_fill, Alignment(horizontal="center")
        for r in rows:
            ws.append(r)
        for i, w in enumerate(widths, 1):
            ws.column_dimensions[chr(64 + i)].width = w
        ws.freeze_panes = "A2"
        # друк: альбомна орієнтація, усі стовпці на ширину сторінки
        ws.page_setup.orientation = "landscape"
        ws.sheet_properties.pageSetUpPr.fitToPage = True
        ws.page_setup.fitToWidth, ws.page_setup.fitToHeight = 1, 0

    sheet(wb.active, "Наряди", ["№", "Відкрито", "Закрито", "Статус", "Клієнт", "Номер", "Авто", "Роботи", "Запчастини", "Разом", "Сплачено"],
          [[o["order_id"], o["opened_at"].strftime("%d.%m.%Y"), o["closed_at"].strftime("%d.%m.%Y") if o["closed_at"] else "",
            STATUS[o["status"]], o["client"], o["plate"], o["car"], float(o["works_sum"]), float(o["parts_sum"]),
            float(o["total_amount"]), float(o["paid"])] for o in s["orders"]],
          [6, 12, 12, 16, 26, 11, 22, 11, 12, 11, 11])
    ws = wb.active
    ws.append([])
    ws.append(["", "", "", "", "Разом", "", "", f"=SUM(H2:H{len(s['orders']) + 1})", f"=SUM(I2:I{len(s['orders']) + 1})",
               f"=SUM(J2:J{len(s['orders']) + 1})", f"=SUM(K2:K{len(s['orders']) + 1})"])
    ws[ws.max_row][4].font = Font(bold=True)

    ws2 = wb.create_sheet()
    sheet(ws2, "Виручка по місяцях", ["Місяць", "Оплат", "Виручка, грн"],
          [[m["month"], m["payments"], float(m["revenue"])] for m in s["months"]], [12, 10, 16])
    if s["months"]:
        chart = BarChart()
        chart.title, chart.y_axis.title = "Виручка по місяцях", "грн"
        chart.add_data(Reference(ws2, min_col=3, min_row=1, max_row=len(s["months"]) + 1), titles_from_data=True)
        chart.set_categories(Reference(ws2, min_col=1, min_row=2, max_row=len(s["months"]) + 1))
        ws2.add_chart(chart, "E2")

    ws3 = wb.create_sheet()
    sheet(ws3, "Майстри", ["Працівник", "Нарядів", "Годин", "Робіт на суму, грн"],
          [[m["full_name"], m["orders"], float(m["hours"]), float(m["works"])] for m in s["mechanics"]], [24, 10, 10, 20])

    buf = BytesIO()
    wb.save(buf)
    return buf.getvalue()


class PDF(FPDF):
    def __init__(self, title):
        super().__init__()
        self.add_font("DejaVu", "", FONT)
        self.add_font("DejaVu", "B", FONT_B)
        self.doc_title = title
        self.set_auto_page_break(True, 15)
        self.add_page()

    def header(self):
        self.set_font("DejaVu", "B", 9)
        self.set_text_color(90)
        self.cell(0, 6, "СТО «АвтоДрайв» · м. Луцьк, вул. Рівненська, 76 · +380332000000", new_x="LMARGIN", new_y="NEXT")
        self.set_text_color(0)
        self.ln(2)

    def footer(self):
        self.set_y(-12)
        self.set_font("DejaVu", "", 8)
        self.cell(0, 6, f"Сторінка {self.page_no()}", align="C")

    def h1(self, text):
        self.set_font("DejaVu", "B", 15)
        self.multi_cell(0, 8, text, new_x="LMARGIN", new_y="NEXT")
        self.ln(2)

    def grid(self, headers, rows, widths, aligns=None):
        self.set_font("DejaVu", "B", 9)
        self.set_fill_color(31, 78, 121)
        self.set_text_color(255)
        for h, w in zip(headers, widths):
            self.cell(w, 7, h, border=1, fill=True, align="C")
        self.ln()
        self.set_text_color(0)
        self.set_font("DejaVu", "", 9)
        for i, row in enumerate(rows):
            self.set_fill_color(235, 241, 248) if i % 2 else self.set_fill_color(255, 255, 255)
            for j, (v, w) in enumerate(zip(row, widths)):
                self.cell(w, 6.5, str(v), border=1, fill=True, align=(aligns or "L" * len(widths))[j])
            self.ln()


def period_pdf(date_from, date_to) -> bytes:
    s = period_summary(date_from, date_to)
    t = s["totals"]
    pdf = PDF("Звіт")
    pdf.h1(f"Звіт про роботу СТО за період {date_from} — {date_to}")
    pdf.set_font("DejaVu", "", 11)
    for label, value in [("Нарядів відкрито", t["orders"]), ("Виконано", t["done"]),
                         ("Сума виконаних нарядів", f"{t['turnover']} грн"), ("Отримано оплат", f"{t['paid']} грн"),
                         ("Середній чек", f"{t['avg_check']} грн")]:
        pdf.cell(70, 7, label + ":")
        pdf.cell(0, 7, str(value), new_x="LMARGIN", new_y="NEXT")
    pdf.ln(3)
    pdf.set_font("DejaVu", "B", 12)
    pdf.cell(0, 8, "Виручка по місяцях", new_x="LMARGIN", new_y="NEXT")
    pdf.grid(["Місяць", "Оплат", "Виручка, грн"], [[m["month"], m["payments"], m["revenue"]] for m in s["months"]],
             [40, 30, 45], "LRR")
    pdf.ln(4)
    pdf.set_font("DejaVu", "B", 12)
    pdf.cell(0, 8, "Виробіток працівників", new_x="LMARGIN", new_y="NEXT")
    pdf.grid(["Працівник", "Нарядів", "Годин", "Роботи, грн"],
             [[m["full_name"], m["orders"], m["hours"], m["works"]] for m in s["mechanics"]], [60, 25, 25, 40], "LRRR")
    pdf.ln(4)
    pdf.set_font("DejaVu", "B", 12)
    pdf.cell(0, 8, "Наряди за період", new_x="LMARGIN", new_y="NEXT")
    pdf.grid(["№", "Дата", "Клієнт", "Номер", "Статус", "Сума, грн"],
             [[o["order_id"], o["opened_at"].strftime("%d.%m.%Y"), o["client"][:24], o["plate"], STATUS[o["status"]],
               o["total_amount"]] for o in s["orders"]], [10, 22, 55, 25, 35, 30], "RLLLLR")
    return bytes(pdf.output())


def order_pdf(order_id) -> bytes:
    o = fetch_one("SELECT * FROM v_orders WHERE order_id = %s", (order_id,))
    works = fetch("""SELECT s.name, e.full_name AS mech, os.hours, os.price FROM order_services os
                     JOIN services s USING (service_id) JOIN employees e ON e.employee_id = os.mechanic_id
                     WHERE order_id = %s""", (order_id,))
    parts = fetch("""SELECT p.sku, p.name, op.qty, op.unit_price, op.qty * op.unit_price AS sum FROM order_parts op
                     JOIN parts p USING (part_id) WHERE order_id = %s""", (order_id,))
    pdf = PDF("Наряд")
    pdf.h1(f"Наряд-замовлення № {o['order_id']}")
    pdf.set_font("DejaVu", "", 10)
    for label, value in [("Дата відкриття", o["opened_at"].strftime("%d.%m.%Y %H:%M")), ("Статус", STATUS[o["status"]]),
                         ("Клієнт", f"{o['client']}, {o['client_phone']}"), ("Автомобіль", f"{o['car']}, {o['plate']}"),
                         ("Менеджер", o["manager"] or "—"), ("Скарга", o["complaint"])]:
        pdf.cell(40, 6.5, label + ":")
        pdf.multi_cell(0, 6.5, str(value), new_x="LMARGIN", new_y="NEXT")
    pdf.ln(3)
    pdf.grid(["Виконані роботи", "Виконавець", "Год", "Сума, грн"],
             [[w["name"], w["mech"], w["hours"], w["price"]] for w in works], [80, 50, 20, 30], "LLRR")
    pdf.ln(3)
    pdf.grid(["Артикул", "Запчастина", "К-сть", "Ціна", "Сума, грн"],
             [[p["sku"], p["name"][:38], p["qty"], p["unit_price"], p["sum"]] for p in parts], [28, 82, 15, 25, 30], "LLRRR")
    pdf.ln(4)
    pdf.set_font("DejaVu", "B", 11)
    to_pay = round(float(o["total_amount"]) * (100 - o["discount_pct"]) / 100, 2)
    pdf.multi_cell(0, 7, f"Разом: {o['total_amount']} грн; знижка {o['discount_pct']} %; до сплати: {to_pay:.2f} грн; "
                         f"сплачено: {o['paid']} грн", new_x="LMARGIN", new_y="NEXT")
    pdf.ln(12)
    pdf.set_font("DejaVu", "", 10)
    pdf.cell(90, 6, "Менеджер ____________________")
    pdf.cell(0, 6, "Клієнт ____________________")
    return bytes(pdf.output())
