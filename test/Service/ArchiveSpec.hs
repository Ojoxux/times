{-# LANGUAGE OverloadedStrings #-}

module Service.ArchiveSpec (spec) where

import Data.Time (UTCTime (..), fromGregorian)
import Model.Archive
import qualified Service.Archive as Archive
import qualified Service.Posting as Posting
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
        uid <- seedUser pool 1 "me"
        _ <- seedPostAt pool uid "6月a" (jstNoon 2026 6 10)
        _ <- seedPostAt pool uid "6月b" (jstNoon 2026 6 21)
        _ <- seedPostAt pool uid "5月" (jstNoon 2026 5 3)

        years <- Archive.archive pool
        map (\y -> (ayYear y, ayCount y)) years `shouldBe` [(2026, 3)]
        map (\m -> (amMonth m, amCount m)) (concatMap ayMonths years)
            `shouldBe` [(6, 2), (5, 1)]

    -- 返信はタイムラインに独立して出ないので、ツリーの件数にも入れない
    it "返信を数えない" $ withTestPool $ \pool -> do
        uid <- seedUser pool 1 "me"
        root <- Posting.create pool uid "root"
        _ <- Posting.reply pool uid root "reply"

        years <- Archive.archive pool
        map ayCount years `shouldBe` [1]

    -- 論理削除した投稿はタイムラインに「削除された投稿です」として残る。
    -- 数から外すと、ツリーの件数と実際に見える件数が食い違う。
    it "論理削除した投稿も数に含める" $ withTestPool $ \pool -> do
        uid <- seedUser pool 1 "me"
        pid <- Posting.create pool uid "bye"
        Posting.softDelete pool pid

        years <- Archive.archive pool
        map ayCount years `shouldBe` [1]

    -- UTC では 5/31 だが JST では 6/1。UTC で数えると 5 月に入ってしまう
    it "JST の日で数える" $ withTestPool $ \pool -> do
        uid <- seedUser pool 1 "me"
        _ <-
            seedPostAt
                pool
                uid
                "深夜"
                (UTCTime (fromGregorian 2026 5 31) (15 * 3600 + 60))

        years <- Archive.archive pool
        map (\m -> (amYear m, amMonth m)) (concatMap ayMonths years)
            `shouldBe` [(2026, 6)]

    it "年をまたいで分ける" $ withTestPool $ \pool -> do
        uid <- seedUser pool 1 "me"
        _ <- seedPostAt pool uid "2026" (jstNoon 2026 1 5)
        _ <- seedPostAt pool uid "2025" (jstNoon 2025 12 5)

        years <- Archive.archive pool
        map ayYear years `shouldBe` [2026, 2025]

    -- 1日に書く数は数件とは限らない。同じ日への複数投稿が
    -- 1つの ArchiveDay に正しくまとまることを確認する
    it "同じ日に複数投稿しても1つの日にまとめる" $ withTestPool $ \pool -> do
        uid <- seedUser pool 1 "me"
        _ <- seedPostAt pool uid "1" (jstNoon 2026 8 17)
        _ <- seedPostAt pool uid "2" (jstNoon 2026 8 17)
        _ <- seedPostAt pool uid "3" (jstNoon 2026 8 17)
        _ <- seedPostAt pool uid "別日" (jstNoon 2026 8 16)

        years <- Archive.archive pool
        let days = concatMap amDays (concatMap ayMonths years)
        map (\d -> (adDay d, adCount d)) days
            `shouldBe` [(fromGregorian 2026 8 17, 3), (fromGregorian 2026 8 16, 1)]
