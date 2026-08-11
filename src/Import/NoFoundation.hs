{-# LANGUAGE CPP #-}
module Import.NoFoundation
    ( module Import
    ) where

-- ClassyPrelude.Yesod は persistent のクエリ関数を再エクスポートする。
-- そのままだと Handler で SQL を直接書けてしまい、
-- 「Controller は SQL を書かず必ず Service を経由する」という層の規約を
-- 規約のままにしてしまう。実行系を隠してビルドエラーにする。
--
-- Service 層は Database.Persist.Sql を明示的に import しているので影響を受けない。
-- Foundation.hs も同様（YesodPersist インスタンスの定義に必要）。
import ClassyPrelude.Yesod   as Import hiding
    ( selectList, selectFirst, selectKeysList, selectSource
    , insert, insert_, insertMany, insertMany_, insertKey, insertEntity
    , get, getBy, getEntity, getJust, getJustEntity
    , update, updateWhere, updateGet, upsert, upsertBy
    , replace, repsert
    , delete, deleteBy, deleteWhere
    , count, exists
    )
import Model.Schema          as Import
import Settings              as Import
-- Settings.StaticFiles は static/ に実ファイルが無い間、識別子を生成せず
-- redundant import 警告になる。ブランチ14で htmx.min.js を置く際に復活させる。
-- import Settings.StaticFiles  as Import
import Yesod.Auth            as Import
import Yesod.Core.Types      as Import (loggerSet)
import Yesod.Default.Config2 as Import
