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

    describe "サニタイズ" $ do

        it "script タグを通さない" $
            renderMarkdownText "<script>alert(1)</script>"
                `shouldNotSatisfy` isInfixOf "<script>"

        it "img の onerror を除去する" $
            renderMarkdownText "<img src=x onerror=alert(1)>"
                `shouldNotSatisfy` isInfixOf "onerror"

        it "javascript: スキームのリンクを通さない" $
            renderMarkdownText "[x](javascript:alert(1))"
                `shouldNotSatisfy` isInfixOf "javascript:"

        it "iframe を通さない" $
            renderMarkdownText "<iframe src=\"https://evil.example\"></iframe>"
                `shouldNotSatisfy` isInfixOf "<iframe"

        it "onclick 属性を除去する" $
            renderMarkdownText "<div onclick=\"steal()\">x</div>"
                `shouldNotSatisfy` isInfixOf "onclick"

        it "data: スキームの img を通さない" $
            renderMarkdownText "![x](data:text/html;base64,PHNjcmlwdD4=)"
                `shouldNotSatisfy` isInfixOf "data:text/html"
