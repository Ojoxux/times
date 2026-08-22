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

    -- textarea の改行はそのまま改行として見せたい。
    -- 素の CommonMark は行末2スペースが無いと改行を無視する。
    describe "改行" $ do

        it "段落内の単一改行を br にする" $
            renderMarkdownText "a\nb" `shouldSatisfy` isInfixOf "<br"

        it "コードブロック内は br にしない" $
            renderMarkdownText "```\na\nb\n```" `shouldNotSatisfy` isInfixOf "<br"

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

    -- commonmark には raw HTML を無効化する設定が無く（実測で確認済み）、
    -- 防御は xss-sanitize の1段のみになる。単独防御なので厚めに固定する。
    describe "サニタイズ（追加ベクタ）" $ do

        it "svg の onload を通さない" $
            renderMarkdownText "<svg onload=alert(1)>"
                `shouldNotSatisfy` isInfixOf "onload"

        it "大文字小文字を混ぜた javascript: を通さない" $
            renderMarkdownText "[x](JaVaScRiPt:alert(1))"
                `shouldNotSatisfy` isInfixOf "alert"

        it "a href の data: スキームを通さない" $
            renderMarkdownText "<a href=\"data:text/html,<script>alert(1)</script>\">x</a>"
                `shouldNotSatisfy` isInfixOf "data:text/html"

        it "style タグを通さない" $
            renderMarkdownText "<style>body{background:url('javascript:alert(1)')}</style>"
                `shouldNotSatisfy` isInfixOf "<style"

        it "object タグを通さない" $
            renderMarkdownText "<object data=\"evil.swf\">"
                `shouldNotSatisfy` isInfixOf "<object"

        it "formaction を通さない" $
            renderMarkdownText "<button formaction=\"javascript:alert(1)\">go</button>"
                `shouldNotSatisfy` isInfixOf "formaction"

        it "MathML 内に隠した script を通さない" $
            renderMarkdownText "<math><mtext><script>alert(1)</script></mtext></math>"
                `shouldNotSatisfy` isInfixOf "<script"

        -- 閉じられていないタグは後続のページ構造を飲み込む。
        -- 投稿は <div class="post-body"> の中に入るので実害がある。
        it "閉じられていないタグを閉じる" $
            renderMarkdownText "<div>unclosed swallowing the page"
                `shouldSatisfy` isInfixOf "</div>"
