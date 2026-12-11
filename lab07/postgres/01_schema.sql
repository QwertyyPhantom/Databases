-- Реляційна схема того самого блогу (для порівняльного аналізу, рівень 3).
-- Дані завантажує compare/benchmark.py з MongoDB, тому обидві бази містять однаковий набір.
CREATE TABLE users (
    user_id       INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    mongo_id      CHAR(24)     NOT NULL UNIQUE,
    username      VARCHAR(30)  NOT NULL UNIQUE,
    email         VARCHAR(100) NOT NULL UNIQUE,
    role          VARCHAR(10)  NOT NULL CHECK (role IN ('admin', 'author', 'reader')),
    full_name     VARCHAR(100) NOT NULL,
    created_at    TIMESTAMPTZ  NOT NULL
);
CREATE TABLE categories (
    category_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name        VARCHAR(50) NOT NULL UNIQUE,
    parent_id   INT REFERENCES categories(category_id)
);
CREATE TABLE posts (
    post_id      INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    slug         VARCHAR(200) NOT NULL UNIQUE,
    title        VARCHAR(200) NOT NULL,
    excerpt      TEXT,
    content      TEXT         NOT NULL,
    author_id    INT          NOT NULL REFERENCES users(user_id),
    category_id  INT          NOT NULL REFERENCES categories(category_id),
    status       VARCHAR(10)  NOT NULL CHECK (status IN ('draft', 'published', 'archived')),
    views        INT          NOT NULL DEFAULT 0,
    likes        INT          NOT NULL DEFAULT 0,
    dislikes     INT          NOT NULL DEFAULT 0,
    published_at TIMESTAMPTZ
);
CREATE TABLE tags (
    tag_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name   VARCHAR(50) NOT NULL UNIQUE
);
CREATE TABLE post_tags (
    post_id INT REFERENCES posts(post_id) ON DELETE CASCADE,
    tag_id  INT REFERENCES tags(tag_id),
    PRIMARY KEY (post_id, tag_id)
);
CREATE TABLE comments (
    comment_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    post_id    INT         NOT NULL REFERENCES posts(post_id) ON DELETE CASCADE,
    parent_id  INT         REFERENCES comments(comment_id),
    user_id    INT         NOT NULL REFERENCES users(user_id),
    text       TEXT        NOT NULL,
    status     VARCHAR(10) NOT NULL CHECK (status IN ('pending', 'approved', 'rejected')),
    created_at TIMESTAMPTZ NOT NULL
);
-- індекси під ті самі запити, що й у MongoDB
CREATE INDEX ix_posts_status_published ON posts (status, published_at DESC);
CREATE INDEX ix_posts_author ON posts (author_id);
CREATE INDEX ix_posts_category ON posts (category_id);
CREATE INDEX ix_post_tags_tag ON post_tags (tag_id);
CREATE INDEX ix_comments_post ON comments (post_id, created_at);
