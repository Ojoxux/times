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
import ClassyPrelude.Yesod as Import hiding
    ( count
    , delete
    , deleteBy
    , deleteWhere
    , exists
    , get
    , getBy
    , getEntity
    , getJust
    , getJustEntity
    , insert
    , insertEntity
    , insertKey
    , insertMany
    , insertMany_
    , insert_
    , replace
    , repsert
    , selectFirst
    , selectKeysList
    , selectList
    , selectSource
    , update
    , updateGet
    , updateWhere
    , upsert
    , upsertBy
    )
import Model.Schema as Import
import Settings as Import
import Settings.StaticFiles as Import
import Yesod.Auth as Import
import Yesod.Core.Types as Import (loggerSet)
import Yesod.Default.Config2 as Import
