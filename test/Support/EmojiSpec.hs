{-# LANGUAGE OverloadedStrings #-}
module Support.EmojiSpec (spec) where

import Data.List (nub)
import Test.Hspec
import Support.Emoji

spec :: Spec
spec = describe "Support.Emoji" $ do

    it "固定6種を受理する" $ do
        emojiText <$> parseEmoji "\128077" `shouldBe` Just "\128077"  -- 👍
        emojiText <$> parseEmoji "\127881" `shouldBe` Just "\127881"  -- 🎉

    it "リストにない絵文字を拒否する" $
        parseEmoji "\128169" `shouldBe` Nothing                       -- 💩

    it "空文字を拒否する" $
        parseEmoji "" `shouldBe` Nothing

    it "任意のテキストを拒否する" $
        parseEmoji "not an emoji" `shouldBe` Nothing

    it "allEmoji はちょうど6種を返す" $
        length allEmoji `shouldBe` 6

    it "allEmoji の全要素が parseEmoji を通る" $
        map (parseEmoji . emojiText) allEmoji `shouldBe` map Just allEmoji

    it "allEmoji に重複がない" $ do
        let texts = map emojiText allEmoji
        length texts `shouldBe` length (nub texts)
