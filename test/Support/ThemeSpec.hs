{-# LANGUAGE OverloadedStrings #-}

module Support.ThemeSpec (spec) where

import Support.Theme
import Test.Hspec

spec :: Spec
spec = describe "Support.Theme" $ do
    describe "parseTheme" $ do
        it "dark を受け付ける" $
            parseTheme "dark" `shouldBe` Just Dark

        it "light を受け付ける" $
            parseTheme "light" `shouldBe` Just Light

        it "それ以外は拒否する" $
            parseTheme "sepia" `shouldBe` Nothing

    describe "themeName" $ do
        it "Dark を dark にする" $
            themeName Dark `shouldBe` "dark"

        it "Light を light にする" $
            themeName Light `shouldBe` "light"

    describe "toggleTheme" $ do
        it "Dark から Light へ切り替える" $
            toggleTheme Dark `shouldBe` Light

        it "Light から Dark へ切り替える" $
            toggleTheme Light `shouldBe` Dark
