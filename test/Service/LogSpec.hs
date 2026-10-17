{-# LANGUAGE OverloadedStrings #-}

module Service.LogSpec (spec) where

import Data.Maybe (isNothing)
import Data.Time (UTCTime (..), addUTCTime, fromGregorian)
import Database.Persist.Sql
import Model.Log
import Model.Schema
import qualified Service.Log as Log
import ServiceTestSupport
import Test.Hspec

spec :: Spec
spec = describe "Service.Log" $ do
    let jstNoon year month day = UTCTime (fromGregorian year month day) (3 * 3600)
        flat = concatMap ldItems

    describe "create" $ do
        it "LogEntry を作る" $ withTestPool $ \pool -> do
            entryId <- Log.create pool "hello" Nothing

            stored <- runSqlPool (get entryId) pool
            (logEntryBody <$> stored) `shouldBe` Just (Just "hello")
            (logEntryReferenceId =<< stored) `shouldSatisfy` isNothing
            (logEntryDeleted <$> stored) `shouldBe` Just False

        it "空のDBでは最初の番号が1になる" $ withTestPool $ \pool -> do
            entryId <- Log.create pool "first" Nothing
            entryId `shouldBe` toSqlKey 1

        it "参照先を保存する" $ withTestPool $ \pool -> do
            target <- Log.create pool "元の投稿" Nothing
            entryId <- Log.create pool "続き" (Just target)

            stored <- runSqlPool (get entryId) pool
            (logEntryReferenceId =<< stored) `shouldBe` Just target

    describe "recent" $ do
        it "古い順に返す" $ withTestPool $ \pool -> do
            first <- Log.create pool "1件目" Nothing
            second <- Log.create pool "2件目" Nothing
            third <- Log.create pool "3件目" Nothing

            days <- Log.recent pool 10
            map liId (flat days) `shouldBe` [first, second, third]

        it "件数を超える場合は新しい方を残して古い順に返す" $ withTestPool $ \pool -> do
            _ <- Log.create pool "1件目" Nothing
            second <- Log.create pool "2件目" Nothing
            third <- Log.create pool "3件目" Nothing

            days <- Log.recent pool 2
            map liId (flat days) `shouldBe` [second, third]

        it "投稿が無ければ空を返す" $ withTestPool $ \pool -> do
            days <- Log.recent pool 10
            days `shouldBe` []

        -- created_at は ISO8601 の文字列として保存され、末尾の 0 が削られて
        -- 桁数が変わる。SQLite は文字列として比較するので ".8Z" は ".80001Z"
        -- より後ろに来る。created_at で並べると、先に作った方が後ろに回る。
        -- 投稿番号で並べていることを、その状況を作って確かめる。
        it "秒未満で並んだ2件を投稿番号の順で返す" $ withTestPool $ \pool -> do
            let base = UTCTime (fromGregorian 2026 9 18) (3 * 3600)
            earlier <- seedLogEntryAt pool (Just "先") Nothing (addUTCTime 0.8 base) False
            later <- seedLogEntryAt pool (Just "後") Nothing (addUTCTime 0.80001 base) False

            days <- Log.recent pool 10
            map liId (flat days) `shouldBe` [earlier, later]

        it "JST の日ごとにまとめる" $ withTestPool $ \pool -> do
            older <- seedLogEntryAt pool (Just "前日") Nothing (jstNoon 2026 9 17) False
            newer <- seedLogEntryAt pool (Just "当日") Nothing (jstNoon 2026 9 18) False

            days <- Log.recent pool 10
            map ldDay days `shouldBe` [fromGregorian 2026 9 17, fromGregorian 2026 9 18]
            map liId (flat days) `shouldBe` [older, newer]

    describe "onDay" $ do
        it "その日だけを古い順に返す" $ withTestPool $ \pool -> do
            _ <- seedLogEntryAt pool (Just "前日") Nothing (jstNoon 2026 9 17) False
            morning <- seedLogEntryAt pool (Just "朝") Nothing (jstNoon 2026 9 18) False
            night <- seedLogEntryAt pool (Just "夜") Nothing (jstNoon 2026 9 18) False
            _ <- seedLogEntryAt pool (Just "翌日") Nothing (jstNoon 2026 9 19) False

            days <- Log.onDay pool (fromGregorian 2026 9 18)
            map liId (flat days) `shouldBe` [morning, night]

        it "投稿の無い日は空を返す" $ withTestPool $ \pool -> do
            _ <- seedLogEntryAt pool (Just "別の日") Nothing (jstNoon 2026 9 17) False

            days <- Log.onDay pool (fromGregorian 2026 9 18)
            days `shouldBe` []

        -- recent と同じ理由。日の絞り込みは created_at のままなので、
        -- 絞り込みと並び順で別の列を使っていることを合わせて確かめる。
        it "秒未満で並んだ2件を投稿番号の順で返す" $ withTestPool $ \pool -> do
            let base = UTCTime (fromGregorian 2026 9 18) (3 * 3600)
            earlier <- seedLogEntryAt pool (Just "先") Nothing (addUTCTime 0.8 base) False
            later <- seedLogEntryAt pool (Just "後") Nothing (addUTCTime 0.80001 base) False

            days <- Log.onDay pool (fromGregorian 2026 9 18)
            map liId (flat days) `shouldBe` [earlier, later]

    describe "olderThan" $ do
        it "カーソルより古い投稿だけを古い順に返す" $ withTestPool $ \pool -> do
            first <- Log.create pool "1件目" Nothing
            second <- Log.create pool "2件目" Nothing
            third <- Log.create pool "3件目" Nothing

            days <- Log.olderThan pool third 10
            map liId (flat days) `shouldBe` [first, second]

        it "件数で切る" $ withTestPool $ \pool -> do
            _ <- Log.create pool "1件目" Nothing
            _ <- Log.create pool "2件目" Nothing
            third <- Log.create pool "3件目" Nothing
            fourth <- Log.create pool "4件目" Nothing

            days <- Log.olderThan pool fourth 1
            map liId (flat days) `shouldBe` [third]

        it "これ以上古い投稿が無ければ空を返す" $ withTestPool $ \pool -> do
            first <- Log.create pool "1件目" Nothing

            days <- Log.olderThan pool first 10
            days `shouldBe` []

        it "JST の日ごとにまとめる" $ withTestPool $ \pool -> do
            older <- seedLogEntryAt pool (Just "前日") Nothing (jstNoon 2026 9 17) False
            newer <- seedLogEntryAt pool (Just "当日") Nothing (jstNoon 2026 9 18) False
            cursor <- seedLogEntryAt pool (Just "境界") Nothing (jstNoon 2026 9 19) False

            days <- Log.olderThan pool cursor 10
            map ldDay days `shouldBe` [fromGregorian 2026 9 17, fromGregorian 2026 9 18]
            map liId (flat days) `shouldBe` [older, newer]

    describe "find" $ do
        it "1件を返す" $ withTestPool $ \pool -> do
            entryId <- Log.create pool "hello" Nothing

            found <- Log.find pool entryId
            (liBody <$> found) `shouldBe` Just (Just "hello")

        it "存在しない番号では Nothing を返す" $ withTestPool $ \pool -> do
            found <- Log.find pool (toSqlKey 999)
            found `shouldSatisfy` isNothing

    describe "erase" $ do
        it "本文を消して削除状態を立てる" $ withTestPool $ \pool -> do
            entryId <- Log.create pool "消される本文" Nothing

            erased <- Log.erase pool entryId

            stored <- runSqlPool (get entryId) pool
            erased `shouldBe` True
            (logEntryBody =<< stored) `shouldSatisfy` isNothing
            (logEntryDeleted <$> stored) `shouldBe` Just True

        it "番号と時刻と参照先を残す" $ withTestPool $ \pool -> do
            target <- Log.create pool "元の投稿" Nothing
            entryId <- Log.create pool "消される本文" (Just target)
            beforeErase <- runSqlPool (get entryId) pool

            _ <- Log.erase pool entryId

            stored <- runSqlPool (get entryId) pool
            (logEntryReferenceId =<< stored) `shouldBe` Just target
            (logEntryCreatedAt <$> stored) `shouldBe` (logEntryCreatedAt <$> beforeErase)

        it "既に削除済みでも True を返す" $ withTestPool $ \pool -> do
            entryId <- Log.create pool "本文" Nothing
            _ <- Log.erase pool entryId

            again <- Log.erase pool entryId
            again `shouldBe` True

        it "存在しない番号では False を返す" $ withTestPool $ \pool -> do
            erased <- Log.erase pool (toSqlKey 999)
            erased `shouldBe` False

    describe "dayOf" $ do
        -- /delete の戻り先。最新画面（recent 100件）から外れた行を消しても
        -- 戻り先にその行が描かれることを確かめる。
        it "最新の100件から外れた削除済みの行も含める" $ withTestPool $ \pool -> do
            target <- seedLogEntryAt pool (Just "古い本文") Nothing (jstNoon 2026 10 1) False
            mapM_
                (\i -> seedLogEntryAt pool (Just "新しい本文") Nothing (addUTCTime (fromIntegral i) (jstNoon 2026 10 2)) False)
                [1 .. 100 :: Int]
            _ <- Log.erase pool target

            latest <- Log.recent pool 100
            map liId (flat latest) `shouldNotContain` [target]

            found <- Log.dayOf pool target
            fst <$> found `shouldBe` Just (fromGregorian 2026 10 1)
            let items = maybe [] (flat . snd) found
            map liDeleted (filter ((== target) . liId) items) `shouldBe` [True]

        it "存在しない番号では Nothing を返す" $ withTestPool $ \pool -> do
            found <- Log.dayOf pool (toSqlKey 999)
            found `shouldSatisfy` isNothing
