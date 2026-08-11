{-# LANGUAGE OverloadedStrings #-}
module Support.MarkdownSpec (spec) where

import Test.Hspec
import Data.Text (isInfixOf)
import Support.Markdown (renderMarkdownText)

spec :: Spec
spec = describe "Support.Markdown の描画" $ do

    it "段落を p タグにする" $
        renderMarkdownText "hello" `shouldSatisfy` isInfixOf "<p>hello"

    it "インラインコードを code タグにする" $
        renderMarkdownText "`Yesod`" `shouldSatisfy` isInfixOf "<code>Yesod</code>"

    it "リンクを a タグにする" $
        renderMarkdownText "[x](https://example.com)"
            `shouldSatisfy` isInfixOf "href=\"https://example.com\""

    it "箇条書きを ul にする" $
        renderMarkdownText "- a\n- b" `shouldSatisfy` isInfixOf "<ul>"

    it "コードブロックを pre にする" $
        renderMarkdownText "```\nfoo\n```" `shouldSatisfy` isInfixOf "<pre>"
