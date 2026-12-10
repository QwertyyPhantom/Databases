// Короткий стан набору реплік (використовується під час демонстрації перемикання основного вузла)
rs.status().members.forEach(m => print(m.name.padEnd(14) + m.stateStr.padEnd(26) + (m.health ? 'працює' : 'недоступний')));
