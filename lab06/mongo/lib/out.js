// Допоміжні функції для охайного виводу результатів у терміналі
function title(text) { print('\n=== ' + text + ' ==='); }

// Таблиця з масиву документів: cols — список полів (підтримується крапкова нотація)
function table(rows, cols) {
  rows = Array.isArray(rows) ? rows : rows.toArray();
  if (!rows.length) { print('(нічого не знайдено)'); return; }
  cols = cols || Object.keys(rows[0]);
  // крок по шляху; якщо по дорозі трапився масив — беремо поле з кожного елемента
  const get = (d, path) => path.split('.').reduce((v, k) => v == null ? v : Array.isArray(v) ? v.map(x => x == null ? x : x[k]) : v[k], d);
  const fmt = v => v == null ? '' : v instanceof Date ? v.toISOString().slice(0, 16).replace('T', ' ')
    : Array.isArray(v) ? v.map(x => typeof x === 'object' ? JSON.stringify(x) : x).join(', ')
    : typeof v === 'object' ? JSON.stringify(v) : String(v);
  const data = rows.map(r => cols.map(c => fmt(get(r, c))));
  const w = cols.map((c, i) => Math.min(48, Math.max(c.length, ...data.map(r => r[i].length))));
  const line = cells => ' ' + cells.map((s, i) => (s.length > w[i] ? s.slice(0, w[i] - 1) + '…' : s).padEnd(w[i])).join(' | ');
  print(line(cols)); print('-' + w.map(n => '-'.repeat(n)).join('-+-') + '-');
  data.forEach(r => print(line(r)));
  print('(' + rows.length + ' док.)');
}

// Короткий підсумок плану виконання (explain executionStats)
function planSummary(exp) {
  const s = exp.executionStats;
  const stages = [];
  (function walk(p) { if (!p) return; stages.push(p.stage + (p.indexName ? '(' + p.indexName + ')' : ''));
    walk(p.inputStage); (p.inputStages || []).forEach(walk); })(s.executionStages);
  return { stages: stages.join(' ← '), returned: s.nReturned, docsExamined: s.totalDocsExamined,
           keysExamined: s.totalKeysExamined, ms: s.executionTimeMillis };
}
