{-# LANGUAGE OverloadedStrings #-}

module Support.MarkdownToPlainTextSpec (spec) where

import Support.MarkdownToPlainText (markdownToPlainText)
import Test.Hspec

spec :: Spec
spec = describe "Support.MarkdownToPlainText" $ do
    it "見出し、強調、インラインコードから記法だけを除く" $
        markdownToPlainText "# **強調** と `code`"
            `shouldBe` Right "強調 と code"

    it "fenced code の内容と改行を残す" $
        markdownToPlainText "```haskell\nmain = do\n  pure ()\n```"
            `shouldBe` Right "main = do\n  pure ()"

    it "引用とリストを行単位で残す" $
        markdownToPlainText "> quote\n\n- first\n- second"
            `shouldBe` Right "quote\nfirst\nsecond"

    it "リンクを label (URL) へ変換する" $
        markdownToPlainText "[example](https://example.com/path)"
            `shouldBe` Right "example (https://example.com/path)"

    it "画像を alt (URL) へ変換する" $
        markdownToPlainText "![diagram](https://example.com/image.png)"
            `shouldBe` Right "diagram (https://example.com/image.png)"

    it "raw HTML のタグを除いて可視テキストを残す" $
        markdownToPlainText "<div>visible <strong>text</strong></div>"
            `shouldBe` Right "visible text"

    it "script と style の内容を除く" $
        markdownToPlainText "before<script>alert(1)</script><style>.x{}</style>after"
            `shouldBe` Right "beforeafter"

    it "通常の改行と明示的な改行を保持する" $
        markdownToPlainText "first\nsecond  \nthird"
            `shouldBe` Right "first\nsecond\nthird"

    it "CRLF を LF へそろえる" $
        markdownToPlainText "first\r\nsecond\rthird"
            `shouldBe` Right "first\nsecond\nthird"

    it "行末の空白と前後の空行を除く" $
        markdownToPlainText "\n\nfirst  \nsecond\t\n\n"
            `shouldBe` Right "first\nsecond"

    it "空でない入力が可視文字を持たない場合に Left を返す" $
        markdownToPlainText "<script>alert(1)</script>"
            `shouldBe` Left "Markdownの変換結果が空です"

    it "空入力は空文字へ変換する" $
        markdownToPlainText "" `shouldBe` Right ""
