#!/usr/bin/env bash
# ネイティブ版の SQLite から、D1 に流し込む INSERT 文を出す。
#
#     deploy/export-for-d1.sh times-ojoxux.sqlite3 > export.sql
#     wrangler d1 execute DB --remote --file export.sql
#
# 旧 Post / Reaction と log_entry.legacy_post_id は持っていかない。
# .mode insert は改行を含む文字列を unistr() で書くが、D1 はこの関数を
# 許可していないので、quote() で組み立てる。
set -euo pipefail

DB="${1:?SQLite のファイルを指定する}"

sqlite3 -bail "$DB" <<'SQL'
SELECT 'INSERT INTO "user" (id, github_id, login, name, avatar_url, created_at) VALUES ('
    || quote(id) || ',' || quote(github_id) || ',' || quote(login) || ','
    || quote(name) || ',' || quote(avatar_url) || ',' || quote(created_at) || ');'
FROM "user" ORDER BY id;
SELECT 'INSERT INTO allowed_user (id, login, github_id, is_author, note, created_at) VALUES ('
    || quote(id) || ',' || quote(login) || ',' || quote(github_id) || ','
    || quote(is_author) || ',' || quote(note) || ',' || quote(created_at) || ');'
FROM allowed_user ORDER BY id;
SELECT 'INSERT INTO log_entry (id, body, reference_id, created_at, deleted) VALUES ('
    || quote(id) || ',' || quote(body) || ',' || quote(reference_id) || ','
    || quote(created_at) || ',' || quote(deleted) || ');'
FROM log_entry ORDER BY id;
SQL
