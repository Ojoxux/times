{-# LANGUAGE OverloadedStrings #-}

-- | アーカイブ（年月ツリー）の集計。
--
--   件数を数えるのに投稿本文は要らないので、created_at の1カラムだけを引く。
--   selectList は Post の行を丸ごと返すため、数千件になったときに
--   毎ページ本文を全部読むことになる。
--
--   SQL 側で strftime('%Y-%m', ...) と書かないのは2つの理由による。
--   JST の解釈が Support.Time とここの2箇所に分かれると片方が腐る。
--   また SQLite 固有の関数を持ち込むと、DB を選び直せるようにするために
--   persistent で抽象化した意味が薄れる。下の SQL は移植可能な範囲に収まる。
module Service.Archive
    ( archive
    ) where

import Data.Time (UTCTime)
import Database.Persist.Sql

import Model.Archive (ArchiveYear, buildArchive)
import Support.Time (jstDay)

-- | 年月ごとの投稿数を、年・月ともに新しい順で返す。返信は含まない
archive :: ConnectionPool -> IO [ArchiveYear]
archive = runSqlPool go
  where
    go = do
        rows <- rawSql "SELECT created_at FROM post WHERE parent_id IS NULL" []
        pure (buildArchive (map (jstDay . unSingle) (rows :: [Single UTCTime])))
