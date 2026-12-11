// Клієнтська частина «Журналу АвтоДрайв»: сторінки отримують дані з REST API через fetch і будують HTML.

const $ = (s, el = document) => el.querySelector(s);
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const fmtDate = iso => iso ? new Date(iso).toLocaleDateString('uk-UA', { day: 'numeric', month: 'long', year: 'numeric' }) : '';
const fmtTime = iso => iso ? new Date(iso).toLocaleString('uk-UA', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' }) : '';

async function api(path, opts = {}) {
    const r = await fetch('/api' + path, { headers: { 'Content-Type': 'application/json' }, ...opts,
                                           body: opts.body ? JSON.stringify(opts.body) : undefined });
    const data = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(typeof data.detail === 'string' ? data.detail : (data.detail || []).map(d => d.msg).join('; ') || r.statusText);
    return { data, cache: r.headers.get('X-Cache') };
}

// ------------------------------------------------------------------ стрічка
const feed = { page: 1, tags: new Set() };

function card(p) {
    const s = p.statistics;
    return `<a class="card" href="/p/${p.slug}">
        <span class="cat">${esc(p.category.name)}</span>
        <h2>${esc(p.title)}</h2>
        <p>${esc(p.excerpt)}</p>
        <div class="tags">${p.tags.map(t => `<span>#${esc(t)}</span>`).join('')}</div>
        <div class="meta"><span>${esc(p.author.full_name || p.author.username)}</span><span>${fmtDate(p.published_at)}</span></div>
        <div class="meta stat"><span>👁 ${s.views}</span><span>👍 ${s.likes}</span><span>💬 ${s.comments_count}</span>
            ${p.place_name ? `<span>📍 ${esc(p.place_name)}</span>` : ''}${p.score ? `<span>релевантність ${p.score.toFixed(1)}</span>` : ''}</div>
    </a>`;
}

async function loadFeed() {
    const f = new FormData($('#filters'));
    const params = new URLSearchParams({ page: feed.page, size: 9, q: f.get('q').trim(), category: f.get('category'),
        sort: f.get('sort'), tags: [...feed.tags].join(','), mode: document.querySelector('input[name=mode]:checked').value });
    const { data } = await api('/posts?' + params);
    $('#feed').innerHTML = data.items.map(card).join('') || '<p class="muted">Нічого не знайдено</p>';
    $('#summary').textContent = `Знайдено постів: ${data.total} · сторінка ${data.page} з ${Math.max(data.pages, 1)}`;
    $('#pager').innerHTML = Array.from({ length: data.pages }, (_, i) =>
        `<button class="${i + 1 === data.page ? 'on' : ''}" data-p="${i + 1}">${i + 1}</button>`).join('');
    $('#active-tags').innerHTML = [...feed.tags].map(t => `<button class="chip on" data-tag="${esc(t)}">#${esc(t)} ✕</button>`).join('');
}

async function initFeed() {
    $('#filters').addEventListener('submit', e => { e.preventDefault(); feed.page = 1; loadFeed(); });
    $('#pager').addEventListener('click', e => { if (e.target.dataset.p) { feed.page = +e.target.dataset.p; loadFeed(); scrollTo(0, 0); } });
    document.querySelectorAll('input[name=mode]').forEach(r => r.addEventListener('change', () => { feed.page = 1; loadFeed(); }));
    const toggleTag = t => { feed.tags.has(t) ? feed.tags.delete(t) : feed.tags.add(t); feed.page = 1; loadFeed(); renderTags(); };
    let allTags = [];
    const renderTags = () => $('#tags').innerHTML = allTags.map(t =>
        `<button class="chip ${feed.tags.has(t.tag) ? 'on' : ''}" data-tag="${esc(t.tag)}">#${esc(t.tag)} <small>${t.posts}</small></button>`).join('');
    document.body.addEventListener('click', e => { const t = e.target.closest('[data-tag]'); if (t) toggleTag(t.dataset.tag); });
    allTags = (await api('/tags')).data; renderTags();
    const pop = await api('/posts/popular');
    $('#popular').innerHTML = pop.data.map(p => `<li><a href="/p/${p.slug}">${esc(p.title)}</a> <small>${p.statistics.views}</small></li>`).join('');
    $('#cache').textContent = 'кеш: ' + pop.cache;
    loadFeed();
}

// ------------------------------------------------------------------ сторінка поста
function commentHtml(c) {
    const pending = c.status !== 'approved' ? `<span class="badge">${c.status === 'pending' ? 'на модерації' : 'відхилено'}</span>` : '';
    return `<div class="comment" style="--d:${Math.min(c.depth, 4)}">
        <div class="chead"><b>${esc(c.author.username)}</b><small>${fmtTime(c.created_at)}</small>${pending}</div>
        <p>${esc(c.text)}</p>
        ${window.ME ? `<button class="link reply" data-id="${c.comment_id}">Відповісти</button>` : ''}
        <div class="reply-box"></div>
        ${c.replies.map(commentHtml).join('')}
    </div>`;
}

async function initPost(slug) {
    const load = async () => {
        const { data: p } = await api('/posts/' + slug);
        const staff = window.ME && (window.ME.role === 'admin' || window.ME.id === p.author.user_id);
        const prof = p.author_profile.profile;
        $('#post').innerHTML = `
            <span class="cat">${esc(p.category.name)}</span>${p.status !== 'published' ? `<span class="badge">${p.status}</span>` : ''}
            <h1>${esc(p.title)}</h1>
            <div class="meta"><span>✍ ${esc(prof.full_name)} — ${esc(prof.bio || '')}</span><span>${fmtDate(p.published_at)}</span>
                <span>версія ${p.version}</span>${p.place_name ? `<span>📍 ${esc(p.place_name)}</span>` : ''}</div>
            <div class="content">${p.content.split('\n\n').map(par => `<p>${esc(par)}</p>`).join('')}</div>
            <div class="tags">${p.tags.map(t => `<a href="/?tag=${encodeURIComponent(t)}">#${esc(t)}</a>`).join('')}</div>
            <div class="reactions">
                <button class="vote ${p.my_vote === 1 ? 'on' : ''}" data-v="1">👍 <b id="likes">${p.statistics.likes}</b></button>
                <button class="vote ${p.my_vote === -1 ? 'on' : ''}" data-v="-1">👎 <b id="dislikes">${p.statistics.dislikes}</b></button>
                <span class="muted">👁 <b id="views">${p.statistics.views}</b> переглядів</span>
                ${staff ? `<a class="btn ghost small" href="/edit/${slug}">Редагувати</a><a class="btn ghost small" href="/history/${slug}">Історія змін</a>` : ''}
            </div>`;
        $('#ccount').textContent = `(${p.statistics.comments_count})`;
        $('#comments').innerHTML = p.comments.map(commentHtml).join('') || '<p class="muted">Ще немає коментарів</p>';
    };
    await load();
    api(`/posts/${slug}/view`, { method: 'POST' }).then(r => $('#views').textContent = r.data.views);

    $('#post').addEventListener('click', async e => {
        const b = e.target.closest('.vote'); if (!b) return;
        if (!window.ME) return location.href = '/login?next=/p/' + slug;
        const { data } = await api(`/posts/${slug}/reactions`, { method: 'POST', body: { value: +b.dataset.v } });
        $('#likes').textContent = data.likes; $('#dislikes').textContent = data.dislikes;
        document.querySelectorAll('.vote').forEach(x => x.classList.toggle('on', +x.dataset.v === data.my_vote));
    });
    const send = async (text, parent_id, box) => {
        try {
            const { data } = await api(`/posts/${slug}/comments`, { method: 'POST', body: { text, parent_id } });
            await load();
            flash(data.status === 'pending' ? 'Коментар надіслано на модерацію' : 'Коментар опубліковано');
        } catch (err) { box.insertAdjacentHTML('beforeend', `<div class="msg error">${esc(err.message)}</div>`); }
    };
    $('#comment-form').addEventListener('submit', e => {
        e.preventDefault(); const t = e.target.text;
        if (!checkField(t)) return;
        send(t.value.trim(), null, e.target); t.value = '';
    });
    $('#comments').addEventListener('click', e => {
        const b = e.target.closest('.reply'); if (!b) return;
        const box = b.nextElementSibling;
        box.innerHTML = `<form class="cform"><textarea rows="2" required minlength="2" placeholder="Ваша відповідь…"></textarea><button>Відповісти</button></form>`;
        box.querySelector('form').addEventListener('submit', ev => {
            ev.preventDefault(); const t = ev.target.querySelector('textarea');
            if (checkField(t)) send(t.value.trim(), b.dataset.id, box);
        });
    });
}

function flash(text, kind = 'ok') {
    const d = document.createElement('div'); d.className = 'toast ' + kind; d.textContent = text;
    document.body.append(d); setTimeout(() => d.remove(), 3500);
}

// ------------------------------------------------------------------ валідація форм на клієнті
function checkField(el) {
    const v = el.value.trim(); let msg = '';
    if (el.required && !v) msg = "Обов'язкове поле";
    else if (v && el.minLength > 0 && v.length < el.minLength) msg = `Щонайменше ${el.minLength} символів`;
    else if (v && el.type === 'number' && ((el.min !== '' && +v < +el.min) || (el.max !== '' && +v > +el.max))) msg = `Від ${el.min} до ${el.max}`;
    let box = el.parentElement.querySelector('.err');
    if (!box) { box = document.createElement('div'); box.className = 'err'; el.after(box); }
    box.textContent = msg; el.classList.toggle('bad', !!msg);
    return !msg;
}

function initEditor() {
    const form = $('#editor');
    form.querySelectorAll('input, textarea, select').forEach(el => el.addEventListener('blur', () => checkField(el)));
    form.addEventListener('submit', async e => {
        e.preventDefault();
        const fields = [...form.querySelectorAll('input:not([type=hidden]), textarea, select')];
        const tags = form.tags.value.split(',').map(t => t.trim()).filter(Boolean);
        let ok = fields.map(checkField).every(Boolean);
        if (tags.length > 10) { ok = false; form.tags.nextElementSibling.textContent = 'Не більше 10 тегів'; }
        if ((form.lng.value === '') !== (form.lat.value === '')) { ok = false; form.lat.nextElementSibling.textContent = 'Вкажіть обидві координати'; }
        if (!ok) return;
        const body = { title: form.title.value.trim(), content: form.content.value.trim(), excerpt: form.excerpt.value.trim(),
                       category: form.category.value, status: form.status.value, tags, place_name: form.place_name.value.trim(),
                       lng: form.lng.value === '' ? null : +form.lng.value, lat: form.lat.value === '' ? null : +form.lat.value };
        const slug = form.dataset.slug;
        try {
            const { data } = await api(slug ? '/posts/' + slug : '/posts', { method: slug ? 'PUT' : 'POST', body });
            location.href = '/p/' + data.slug;
        } catch (err) { const m = $('#form-error'); m.hidden = false; m.textContent = err.message; }
    });
}

// ------------------------------------------------------------------ історія версій
async function initHistory(slug) {
    const { data } = await api(`/posts/${slug}/versions`);
    const cur = data.current;
    const row = (v, current) => `<tr><td><b>v${v.version}</b>${current ? ' <span class="badge ok">поточна</span>' : ''}</td>
        <td>${esc(v.title)}</td><td>${v.content.length} симв.</td><td>${esc((v.tags || []).join(', '))}</td>
        <td>${fmtTime(current ? v.updated_at : v.saved_at)}</td><td>${esc(current ? v.updated_by : v.replaced_by)}</td>
        <td>${current ? '' : `<button class="ghost small" data-v="${v.version}">Відновити</button>`}</td></tr>`;
    $('#history').innerHTML = `<p><a href="/p/${slug}">← до поста</a></p>
        <table class="grid"><tr><th>Версія</th><th>Заголовок</th><th>Обсяг</th><th>Теги</th><th>Час</th><th>Змінив</th><th></th></tr>
        ${row(cur, true)}${data.versions.map(v => row(v, false)).join('')}</table>
        <p class="muted small">Для попередніх версій показано, хто і коли замінив цю версію новою. Відновлення теж створює нову версію.</p>`;
    $('#history').addEventListener('click', async e => {
        const v = e.target.dataset.v; if (!v) return;
        try { await api(`/posts/${slug}/versions/${v}/restore`, { method: 'POST' }); location.reload(); }
        catch (err) { flash(err.message, 'error'); }
    });
}

// ------------------------------------------------------------------ модерація і сповіщення
async function initModeration() {
    const load = async () => {
        const { data } = await api('/moderation');
        $('#queue').innerHTML = data.map(r => `<div class="box mod">
            <div><a href="/p/${r.slug}">${esc(r.title)}</a><div class="muted small">${esc(r.comment.author.username)} · ${fmtTime(r.comment.created_at)}</div>
            <p>${esc(r.comment.text)}</p></div>
            <div class="actions"><button data-p="${r.post_id}" data-c="${r.comment.comment_id}" data-s="approved">Схвалити</button>
            <button class="danger" data-p="${r.post_id}" data-c="${r.comment.comment_id}" data-s="rejected">Відхилити</button></div></div>`).join('')
            || '<p class="muted">Черга порожня 🎉</p>';
    };
    $('#queue').addEventListener('click', async e => {
        const b = e.target.closest('button'); if (!b) return;
        await api(`/moderation/${b.dataset.p}/${b.dataset.c}`, { method: 'POST', body: { status: b.dataset.s } });
        flash(b.dataset.s === 'approved' ? 'Коментар схвалено, автор поста отримав сповіщення' : 'Коментар відхилено');
        load();
    });
    load();
}

async function initNotifications() {
    const icon = { comment: '💬', reply: '↩', moderation: '🛡' };
    const load = async () => {
        const { data } = await api('/notifications');
        $('#notes').innerHTML = data.map(n => `<a class="note ${n.read ? '' : 'new'}" href="/p/${n.post_slug}">
            <span>${icon[n.type] || '•'}</span><div><b>${esc(n.post_title)}</b><p>${esc(n.text)}</p></div><small>${fmtTime(n.created_at)}</small></a>`).join('')
            || '<p class="muted">Сповіщень немає</p>';
    };
    $('#readall').addEventListener('click', async () => { await api('/notifications/read', { method: 'POST' }); load(); });
    load();
}

// ------------------------------------------------------------------ мапа (Leaflet) і геопошук
function initMap(points) {
    const map = L.map('map').setView([50.79, 25.35], 10);
    L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', { maxZoom: 18, attribution: '© OpenStreetMap' }).addTo(map);
    points.forEach(p => L.marker([p.location.coordinates[1], p.location.coordinates[0]]).addTo(map)
        .bindPopup(`<a href="/p/${p.slug}">${esc(p.title)}</a><br><small>${esc(p.place_name || '')}</small>`));
    let circle;
    const search = async (lat, lng) => {
        const km = +$('#radius').value || 5;
        if (circle) circle.remove();
        circle = L.circle([lat, lng], { radius: km * 1000, color: '#e8590c' }).addTo(map);
        const { data } = await api(`/geo?lng=${lng.toFixed(4)}&lat=${lat.toFixed(4)}&km=${km}`);
        $('#near').innerHTML = `<p class="small muted">Точка ${lat.toFixed(4)}, ${lng.toFixed(4)} · знайдено ${data.length}</p>` +
            data.map(p => `<div class="near"><a href="/p/${p.slug}">${esc(p.title)}</a><small>${p.km} км · ${esc(p.place_name || '')}</small></div>`).join('');
    };
    map.on('click', e => search(e.latlng.lat, e.latlng.lng));
    window.geoSearch = search;
}

// ------------------------------------------------------------------ аналітика (Chart.js)
async function initAnalytics() {
    const { data, cache } = await api('/stats/overview');
    $('#cache').textContent = 'дані з кешу: ' + cache;
    const t = data.totals, c = data.comments;
    $('#kpis').innerHTML = [['Постів', t.posts], ['Переглядів', t.views.toLocaleString('uk-UA')], ['Лайків', t.likes],
        ['Коментарів', t.comments], ['Сер. коментарів на пост', c.avg], ['Користувачів', t.users]]
        .map(([k, v]) => `<div class="kpi"><b>${v}</b><span>${k}</span></div>`).join('');
    const pal = ['#e8590c', '#1c7ed6', '#2f9e44', '#f59f00', '#7048e8', '#0c8599', '#d6336c', '#495057', '#74b816', '#ae3ec9'];
    // Chart.js доповнює переданий об'єкт налаштувань, тому кожен графік отримує власну копію
    const opt = () => ({ plugins: { legend: { display: false } }, maintainAspectRatio: false });
    new Chart($('#c_views'), { type: 'line', data: { labels: data.views_by_month.map(r => r.month),
        datasets: [{ data: data.views_by_month.map(r => r.views), borderColor: '#e8590c', backgroundColor: '#e8590c22', fill: true, tension: .3 }] }, options: opt() });
    new Chart($('#c_cats'), { type: 'doughnut', data: { labels: data.categories.map(r => r.category),
        datasets: [{ data: data.categories.map(r => r.posts), backgroundColor: pal }] }, options: { ...opt(), plugins: { legend: { position: 'right' } } } });
    new Chart($('#c_authors'), { type: 'bar', data: { labels: data.top_authors.map(r => r.name),
        datasets: [{ data: data.top_authors.map(r => r.posts), backgroundColor: '#1c7ed6' }] }, options: { ...opt(), indexAxis: 'y' } });
    new Chart($('#c_comments'), { type: 'bar', data: { labels: ['схвалено', 'на модерації', 'відповіді', 'макс. на пост'],
        datasets: [{ data: [c.approved, c.pending, c.replies, c.max], backgroundColor: ['#2f9e44', '#f59f00', '#7048e8', '#495057'] }] }, options: opt() });
    $('#authors').innerHTML = '<tr><th>Автор</th><th>Логін</th><th>Постів</th><th>Переглядів</th><th>Сер. переглядів</th><th>Лайків</th></tr>' +
        data.top_authors.map(a => `<tr><td>${esc(a.name)}</td><td>${esc(a.username)}</td><td>${a.posts}</td><td>${a.views}</td><td>${a.avg_views}</td><td>${a.likes}</td></tr>`).join('');
}

// тег з адресного рядка (?tag=…) — перехід з поста на стрічку
if (location.pathname === '/' && new URLSearchParams(location.search).get('tag')) feed.tags.add(new URLSearchParams(location.search).get('tag'));
