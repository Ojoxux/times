{-# LANGUAGE OverloadedStrings #-}

module Support.PlainTextSpec (spec) where

import Data.Text (isInfixOf)
import Support.PlainText (renderPlainTextText)
import Test.Hspec

spec :: Spec
spec = describe "Support.PlainText" $ do
    it "HTML を文字列としてエスケープする" $
        renderPlainTextText "<script>alert('x')</script>"
            `shouldBe` "&lt;script&gt;alert(&#39;x&#39;)&lt;/script&gt;"

    it "Markdown の記法を解釈しない" $
        renderPlainTextText "# **強調** と `code`"
            `shouldBe` "# **強調** と `code`"

    it "http と https の URL をリンクにする" $
        renderPlainTextText "http://example.com と https://example.org/path"
            `shouldBe` "<a href=\"http://example.com\">http://example.com</a> と <a href=\"https://example.org/path\">https://example.org/path</a>"

    it "URL の表示文字列を入力どおりに保つ" $
        renderPlainTextText "https://example.com/?a=1&b=2"
            `shouldBe` "<a href=\"https://example.com/?a=1&amp;b=2\">https://example.com/?a=1&amp;b=2</a>"

    it "javascript、data、相対 URL はリンクにしない" $ do
        let rendered = renderPlainTextText "javascript:alert(1) data:text/html,x /relative"
        rendered `shouldNotSatisfy` isInfixOf "<a "

    it "改行をそのまま保つ" $
        renderPlainTextText "first\nsecond"
            `shouldBe` "first\nsecond"

    it "URL 前後の句読点をリンクに含めない" $
        renderPlainTextText "（https://example.com/path）、https://example.org/end。"
            `shouldBe` "（<a href=\"https://example.com/path\">https://example.com/path</a>）、<a href=\"https://example.org/end\">https://example.org/end</a>。"

    it "ASCII の句読点も URL 末尾から外す" $
        renderPlainTextText "See https://example.com/path, then https://example.org/end!"
            `shouldBe` "See <a href=\"https://example.com/path\">https://example.com/path</a>, then <a href=\"https://example.org/end\">https://example.org/end</a>!"

    it "URL 内で対応する丸括弧はリンクに残す" $
        renderPlainTextText "(https://example.com/a_(b))."
            `shouldBe` "(<a href=\"https://example.com/a_(b)\">https://example.com/a_(b)</a>)."

    it "閉じられていないタグでも後続の文字列を HTML 要素へ入れない" $
        renderPlainTextText "<div>first\nsecond"
            `shouldBe` "&lt;div&gt;first\nsecond"
