# Документна схема «Журналу АвтоДрайв»

Блог СТО «АвтоДрайв»: майстри (автори) публікують поради з догляду за автомобілем, клієнти (читачі) коментують і оцінюють їх, адміністратори модерують коментарі.

## Колекції

| Колекція | Призначення | Документів |
|---|---|---|
| `users` | користувачі з ролями `admin`, `author`, `reader` | 20 |
| `posts` | статті з вбудованими коментарями, тегами, статистикою, геолокацією | 60 |
| `categories` | рубрики (`kind: "category"`, 10, з ієрархією через `parent_id`) і теги (`kind: "tag"`, 30) | 40 |
| `post_versions` | попередні версії відредагованих постів | за потреби |
| `notifications` | сповіщення авторам про коментарі й відповіді | за потреби |
| `post_views_daily` | перегляди поста за день (патерн Bucket) | ≈1200 |

## users

```javascript
{
  _id: ObjectId,
  username: "hnatiuk",                       // унікальний, ^[a-z0-9_]{3,30}$
  email: "hnatiuk@autodrive.ua",             // унікальний
  password_hash: "pbkdf2$100000$…",
  role: "author",                            // admin | author | reader
  profile: { full_name: "Микола Гнатюк", bio: "Майстер гальмівних систем і ходової", city: "Луцьк" },
  statistics: { posts_count: 11, comments_count: 4 },   // денормалізовані лічильники
  created_at: ISODate, last_login: ISODate,
  status: "active"                           // active | suspended | deleted
}
```

## posts

```javascript
{
  _id: ObjectId,
  title: "Скрип гальм: коли це нормально, а коли час на СТО",   // 3–200 символів
  slug: "skryp-halm-koly-tse-normalno-a-koly-chas-na-sto",       // унікальний, транслітерація заголовка
  excerpt: "…", content: "…",
  author:   { user_id: ObjectId, username: "hnatiuk", full_name: "Микола Гнатюк" },   // знімок даних автора
  category: { category_id: ObjectId, name: "Гальма" },
  tags: ["колодки", "безпека"],                 // multikey-індекс, пошук $all / $in
  status: "published",                          // draft | published | archived
  comments: [{                                  // вбудовані коментарі
    comment_id: ObjectId,
    parent_id: ObjectId | null,                 // відповідь на коментар → дерево довільної глибини
    author: { user_id: ObjectId, username: "kravchuk_t" },
    text: "…", created_at: ISODate,
    status: "approved",                         // pending | approved | rejected (модерація)
    likes: 3
  }],
  voters: [{ user_id: ObjectId, value: 1 }],    // хто як голосував: один голос на користувача
  statistics: { views: 842, likes: 9, dislikes: 1, comments_count: 6 },
  location: { type: "Point", coordinates: [25.374, 50.7425] },   // необов'язково, індекс 2dsphere
  place_name: "Луцьк, вул. Рівненська",
  version: 3,                                   // номер поточної версії (оптимістичне блокування)
  created_at: ISODate, updated_at: ISODate, published_at: ISODate
}
```

## categories

```javascript
{ _id: ObjectId, kind: "category", name: "Гальма", slug: "halma", description: "…",
  parent_id: ObjectId,                          // «Гальма» входить до рубрики «Ремонт»
  statistics: { posts_count: 6 }, created_at: ISODate }
{ _id: ObjectId, kind: "tag", name: "колодки", slug: "kolodky", created_at: ISODate }
```

## Допоміжні колекції

```javascript
// post_versions — знімок поста перед кожним редагуванням
{ post_id: ObjectId, version: 2, title, excerpt, content, category, tags, status, saved_at: ISODate, replaced_by: "hnatiuk" }
// notifications
{ user_id: ObjectId, type: "comment" | "reply" | "moderation", post_id, post_slug, post_title, text, read: false, created_at }
// post_views_daily — патерн Bucket: один документ на пост і день замість документа на кожен перегляд
{ post_id: ObjectId, day: "2026-12-09", views: 37 }
```

## Проєктні рішення

| Рішення | Чому |
|---|---|
| Коментарі вбудовані в пост | читаються завжди разом з постом; на пост їх десятки, а не тисячі (до ліміту документа 16 МБ далеко) |
| Відповіді — плаский масив з `parent_id` | одне оновлення `$push` для будь-якої глибини; дерево будується рекурсивно під час читання |
| Знімок автора й рубрики в пості | стрічка й картка поста без `$lookup`; ціна — оновити копії при перейменуванні (виміряно в порівнянні) |
| Категорії й теги в одній колекції | однакова структура (назва, slug), різниця лише в полі `kind`; унікальність `(kind, slug)` |
| Лічильники в `statistics` | швидке сортування за популярністю й рейтингом; змінюються атомарно через `$inc` |
| Перегляди по днях окремо | історія для графіків не роздуває документ поста (патерн Bucket) |
| Версії в окремій колекції | історія може бути довгою, а пост лишається компактним |

## Індекси

| Індекс | Запит |
|---|---|
| `ux_posts_slug` (унікальний) | відкриття поста за адресою `/p/<slug>` |
| `ix_posts_status_published` {status, published_at ↓} | стрічка, пагінація |
| `ix_posts_author_date` {author.user_id, published_at ↓} | пости автора |
| `ix_posts_category_date` {category.category_id, published_at ↓} | пости рубрики |
| `ix_posts_tags` (multikey) | пошук за тегами |
| `ix_posts_views` | популярні пости |
| `txt_posts` (text, ваги: title 10, tags 5, excerpt 3, content 1) | повнотекстовий пошук |
| `geo_posts_location` (2dsphere, sparse) | пости поблизу точки |
| `ix_posts_comment_status` | черга модерації |
| `ux_users_username`, `ux_users_email`, `ux_categories_kind_slug`, `ux_versions`, `ix_notif_user`, `ux_views_bucket` | унікальність і службові запити |
