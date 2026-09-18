{-# LANGUAGE OverloadedStrings #-}

module Model.TimelineSpec (spec) where

import Data.Maybe (fromJust)
import Data.Time (UTCTime (..), fromGregorian)
import Database.Persist.Sql (toSqlKey)
import Model.Reaction
import Model.Schema (User (..))
import Model.Timeline
import Support.Emoji
import Test.Hspec

spec :: Spec
spec = describe "Model.Timeline の純粋計算" $ do
    let thumbsUp = fromJust (parseEmoji "\128077")
        tada = fromJust (parseEmoji "\127881")
        eyes = fromJust (parseEmoji "\128064")

        summaries =
            [ ReactionSummary thumbsUp 3 True -- 自分が押している
            , ReactionSummary tada 1 False
            , ReactionSummary eyes 0 False
            ]

    describe "reactedByMe" $ do
        it "自分が押した絵文字に True を返す" $
            reactedByMe thumbsUp summaries `shouldBe` True

        it "押していない絵文字に False を返す" $
            reactedByMe tada summaries `shouldBe` False

        it "件数0の絵文字にも False を返す" $
            reactedByMe eyes summaries `shouldBe` False

        it "空の集計では False" $
            reactedByMe thumbsUp [] `shouldBe` False

    describe "totalReactions" $ do
        it "全絵文字の件数を合計する" $
            totalReactions summaries `shouldBe` 4

        it "空の集計では 0" $
            totalReactions [] `shouldBe` 0

    describe "countFor" $ do
        it "指定した絵文字の件数を返す" $
            countFor thumbsUp summaries `shouldBe` 3

        it "件数0の絵文字は 0" $
            countFor eyes summaries `shouldBe` 0

        it "集計にない絵文字は 0" $
            countFor thumbsUp [ReactionSummary tada 1 False] `shouldBe` 0

    describe "groupByDay" $ do
        let author = User 1 "me" Nothing Nothing (UTCTime (fromGregorian 2026 8 1) 0)

            -- 指定した UTC 時刻の投稿を1件作る。id は日付の判定に使わないので固定でよい
            at y m d secs =
                TimelineItem
                    { tiPostId = toSqlKey 1
                    , tiBody = "body"
                    , tiAuthor = author
                    , tiCreatedAt = UTCTime (fromGregorian y m d) secs
                    , tiDeleted = False
                    , tiEdited = False
                    , tiReactions = []
                    , tiReplyCount = 0
                    }

        -- DayGroup に Eq は無い（TimelineItem の同値性を定義する意味が無い）ので、
        -- 比較は dgDay / dgItems を経由する
        it "空の入力では空を返す" $
            groupByDay [] `shouldSatisfy` null

        it "同じ日の投稿を1つのグループにまとめる" $ do
            let items = [at 2026 8 17 (10 * 3600), at 2026 8 17 (2 * 3600)]
            map dgDay (groupByDay items) `shouldBe` [fromGregorian 2026 8 17]
            map (length . dgItems) (groupByDay items) `shouldBe` [2]

        it "日が変わればグループを分ける" $ do
            let items = [at 2026 8 17 (10 * 3600), at 2026 8 16 (10 * 3600)]
            map dgDay (groupByDay items)
                `shouldBe` [fromGregorian 2026 8 17, fromGregorian 2026 8 16]

        -- UTC では 8/16 だが JST では 8/17。UTC で切ると別グループに割れる
        it "JST の日で切る" $ do
            let items =
                    [ at 2026 8 17 (1 * 3600) -- JST 8/17 10:00
                    , at 2026 8 16 (16 * 3600) -- JST 8/17 01:00
                    ]
            map dgDay (groupByDay items) `shouldBe` [fromGregorian 2026 8 17]

        it "入力の順序を保つ" $ do
            let items = [at 2026 8 17 (10 * 3600), at 2026 8 17 (2 * 3600)]
            map tiCreatedAt (concatMap dgItems (groupByDay items))
                `shouldBe` map tiCreatedAt items
