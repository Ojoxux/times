#!/usr/bin/env bash
# times-ojoxux の SQLite を Cloudflare R2 へ退避する。
#
# 資格情報は /etc/times-backup.env から読む（root のみ読める 600）。
# rclone は RCLONE_CONFIG_<REMOTE>_* 形式の環境変数を設定として解釈するので、
# 設定ファイルを別途置かずに済む。
set -euo pipefail

DB=/srv/times/data/times-ojoxux.sqlite3
BUCKET="${R2_BUCKET:?R2_BUCKET が未設定}"
KEEP_DAYS="${KEEP_DAYS:-30}"

STAMP=$(date -u +%Y-%m-%dT%H%M%SZ)
KEY="times/$STAMP.sqlite3.gz"
TMP=$(mktemp -d)
trap "rm -rf $TMP" EXIT

# cp ではなく .backup を使う。WAL モードで動いているため、単純なファイル
# コピーでは -wal の内容が反映されず壊れた DB が取れることがある。
# .backup はオンラインバックアップ API を使い、整合した1ファイルを作る。
sqlite3 "$DB" ".backup '$TMP/src.sqlite3'"

if ! sqlite3 "$TMP/src.sqlite3" "PRAGMA integrity_check;" | grep -qx ok; then
    echo "ローカルのバックアップが integrity_check に失敗した。中止する" >&2
    exit 1
fi
ENTRIES=$(sqlite3 "$TMP/src.sqlite3" "SELECT count(*) FROM log_entry;")
gzip -9 "$TMP/src.sqlite3"

rclone copyto "$TMP/src.sqlite3.gz" "r2:$BUCKET/$KEY"

# アップロードしたものを取り戻して検証する。
#
# rclone 自身のアップロード後検証は使えない。R2 が versionId 付きの HEAD に
# 非対応（501）で、rclone がそれを失敗と誤認するため NO_HEAD で止めている。
# 代わりにここで実際にダウンロードして復元可能性まで確認する。
# サイズ比較だけでは中身が壊れていても気づけない。
rclone copyto "r2:$BUCKET/$KEY" "$TMP/verify.sqlite3.gz"
gunzip "$TMP/verify.sqlite3.gz"
if ! sqlite3 "$TMP/verify.sqlite3" "PRAGMA integrity_check;" | grep -qx ok; then
    echo "R2 から取り戻した DB が壊れている。古い世代は削除しない" >&2
    exit 1
fi
VERIFIED_ENTRIES=$(sqlite3 "$TMP/verify.sqlite3" "SELECT count(*) FROM log_entry;")
if [ "$VERIFIED_ENTRIES" != "$ENTRIES" ]; then
    echo "log_entry 件数が不一致 (ローカル $ENTRIES / R2 $VERIFIED_ENTRIES)。古い世代は削除しない" >&2
    exit 1
fi

echo "検証済み: $KEY (log_entry 件数 $ENTRIES)"

# 古い世代の削除は検証が通った後にのみ行う。
rclone delete "r2:$BUCKET/times/" --min-age "${KEEP_DAYS}d"
echo "保持期間 ${KEEP_DAYS} 日より古い世代を削除した"

# 検証が通ったことを示すハートビートを別バケットへ書く。
#
# 監視側（GitHub Actions）にはこのバケットの読み取り権限しか渡さない。
# バックアップ本体と同じバケットに置くと、監視用トークンが漏れたときに
# DB 全体が読まれる。R2 のトークンはバケット単位でしかスコープを切れない
# ため、バケットを分けることが権限分離の条件になる。
#
# 中身をタイムスタンプと件数だけに留めるのも同じ理由。漏れても失うものが
# ないようにしておく。
# 1行目はエポック秒。監視側に日付文字列を解析させると、書式の揺れや
# date コマンドの実装差を持ち込むことになるため。
printf '%s\n%s\n%s\n' "$(date -u +%s)" "$STAMP" "$ENTRIES" > "$TMP/last-success.txt"
rclone copyto "$TMP/last-success.txt" "r2:$R2_HEARTBEAT_BUCKET/last-success.txt"
echo "ハートビートを更新した"
