{-# LANGUAGE OverloadedStrings #-}
module Model.TimelineSpec (spec) where

import Test.Hspec
import Data.Maybe (fromJust)
import Model.Timeline
import Model.Reaction
import Support.Emoji

spec :: Spec
spec = describe "Model.Timeline の純粋計算" $ do

    let thumbsUp = fromJust (parseEmoji "\128077")
        tada     = fromJust (parseEmoji "\127881")
        eyes     = fromJust (parseEmoji "\128064")

        summaries =
            [ ReactionSummary thumbsUp 3 True     -- 自分が押している
            , ReactionSummary tada     1 False
            , ReactionSummary eyes     0 False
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
