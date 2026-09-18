{-# LANGUAGE OverloadedStrings #-}

module Service.ArchiveSpec (spec) where

import Data.Time (UTCTime (..), fromGregorian)
import Model.Archive
import qualified Service.Archive as Archive
import ServiceTestSupport
import Test.Hspec

spec :: Spec
spec = describe "Service.Archive" $ do
    -- JST 正午。UTC と JST で日付が一致するので、テストの意図が読みやすい
    let jstNoon y m d = UTCTime (fromGregorian y m d) (3 * 3600)

    it "投稿が無ければ空" $ withTestPool $ \pool -> do
        years <- Archive.archive pool
        years `shouldSatisfy` null

    it "年月ごとに数える" $ withTestPool $ \pool -> do
        _ <- seedLogEntryAt pool (Just "6月a") Nothing (jstNoon 2026 6 10) False
        _ <- seedLogEntryAt pool (Just "6月b") Nothing (jstNoon 2026 6 21) False
        _ <- seedLogEntryAt pool (Just "5月") Nothing (jstNoon 2026 5 3) False

        years <- Archive.archive pool
        map (\y -> (ayYear y, ayCount y)) years `shouldBe` [(2026, 3)]
        map (\m -> (amMonth m, amCount m)) (concatMap ayMonths years)
            `shouldBe` [(6, 2), (5, 1)]

    it "参照付きログも独立した一件として数える" $ withTestPool $ \pool -> do
        target <- seedLogEntryAt pool (Just "target") Nothing (jstNoon 2026 6 10) False
        _ <- seedLogEntryAt pool (Just "continued") (Just target) (jstNoon 2026 6 10) False

        years <- Archive.archive pool
        map ayCount years `shouldBe` [2]

    -- 削除済みログは本文を失っても行自体は残る。
    -- 数から外すと、ツリーの件数と実際に見える件数が食い違う。
    it "削除済みログも数に含める" $ withTestPool $ \pool -> do
        _ <- seedLogEntryAt pool Nothing Nothing (jstNoon 2026 6 10) True

        years <- Archive.archive pool
        map ayCount years `shouldBe` [1]

    -- UTC では 5/31 だが JST では 6/1。UTC で数えると 5 月に入ってしまう
    it "JST の日で数える" $ withTestPool $ \pool -> do
        _ <-
            seedLogEntryAt
                pool
                (Just "深夜")
                Nothing
                (UTCTime (fromGregorian 2026 5 31) (15 * 3600 + 60))
                False

        years <- Archive.archive pool
        map (\m -> (amYear m, amMonth m)) (concatMap ayMonths years)
            `shouldBe` [(2026, 6)]

    it "年をまたいで分ける" $ withTestPool $ \pool -> do
        _ <- seedLogEntryAt pool (Just "2026") Nothing (jstNoon 2026 1 5) False
        _ <- seedLogEntryAt pool (Just "2025") Nothing (jstNoon 2025 12 5) False

        years <- Archive.archive pool
        map ayYear years `shouldBe` [2026, 2025]

    -- 1日に書く数は数件とは限らない。同じ日への複数投稿が
    -- 1つの ArchiveDay に正しくまとまることを確認する
    it "同じ日に複数投稿しても1つの日にまとめる" $ withTestPool $ \pool -> do
        _ <- seedLogEntryAt pool (Just "1") Nothing (jstNoon 2026 8 17) False
        _ <- seedLogEntryAt pool (Just "2") Nothing (jstNoon 2026 8 17) False
        _ <- seedLogEntryAt pool (Just "3") Nothing (jstNoon 2026 8 17) False
        _ <- seedLogEntryAt pool (Just "別日") Nothing (jstNoon 2026 8 16) False

        years <- Archive.archive pool
        let days = concatMap amDays (concatMap ayMonths years)
        map (\d -> (adDay d, adCount d)) days
            `shouldBe` [(fromGregorian 2026 8 17, 3), (fromGregorian 2026 8 16, 1)]
