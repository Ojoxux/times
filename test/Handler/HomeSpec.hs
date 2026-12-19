{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TupleSections #-}
{-# LANGUAGE NoImplicitPrelude #-}

module Handler.HomeSpec (spec) where

import Data.Aeson (Value, object, (.=))
import qualified Data.ByteString.Char8 as B8
import Data.CaseInsensitive (CI)
import qualified Data.Map.Strict as Map
import qualified Data.Text.Encoding as TE
import Database.Persist.Sql (toSqlKey)
import Network.Wai.Test (simpleHeaders)
import Service.Ask (RunModel)
import Support.Time (jstDay)
import TestImport
import Yesod.Core (toPathPiece)
import Yesod.Core.Types (SessionBackend (..))

spec :: Spec
spec = withApp $ do
    describe "GET /" $ do
        it "未ログインなら通さない" $ do
            get HomeR
            statusIs 303

        -- before クエリは廃止した。過去分は /log/:id/before が返す。
        it "before を付けても未ログインなら通さない" $ do
            get ((HomeR, [("before", "2026-08-17")]) :: (Route App, [(Text, Text)]))
            statusIs 303

    describe "GET /log/:id" $ do
        it "パーマリンクを公開しない" $ do
            get ("/log/1" :: Text)
            statusIs 404

    describe "削除の確認画面" $ do
        it "/log/:id/delete を公開しない" $ do
            get ("/log/1/delete" :: Text)
            statusIs 404

        it "旧URLは公開しない" $ do
            get ("/delete/1" :: Text)
            statusIs 404

    describe "GET /log/:id/before" $ do
        it "未ログインなら通さない" $ do
            get ("/log/1/before" :: Text)
            statusIs 303

    describe "旧Post系ルート" $ do
        it "/post/:id を公開しない" $ do
            get ("/post/1" :: Text)
            statusIs 404

        it "/preview を公開しない" $ do
            post ("/preview" :: Text)
            statusIs 404

    describe "POST / の部分更新" $ do
        it "フォームのリクエスト設定を有効な JSON 属性として描画する" $ do
            loginAs True
            bodyContains "hx-request=\"{&quot;timeout&quot;:90000}\""

        it "未ログインなら断片の代わりにログイン画面への遷移を返す" $ do
            get (AuthR LoginR)
            submitLog True "非公開" Nothing
            statusIs 200
            headerEndsWith "HX-Redirect" "/auth/login"
            assertLogCount 0

        it "所有者でないセッションでは保存しない" $ do
            loginAs False
            get (AuthR LoginR)
            submitLog True "非公開" Nothing
            statusIs 403
            assertLogCount 0

        it "表示後に所有者権限が取り消されても保存しない" $ do
            loginAs True
            runDB $ deleteWhere ([] :: [Filter AllowedUser])
            submitLog True "非公開" Nothing
            statusIs 403
            assertLogCount 0

        it "所有者でも CSRF トークンが無ければ保存しない" $ do
            loginAs True
            request $ do
                setMethod "POST"
                setUrl HomeR
                addRequestHeader ("HX-Request", "true")
                addPostParam "body" "保存しない"
            statusIs 403
            assertLogCount 0

        it "新しい1行だけをエスケープして返し、キャッシュを禁止する" $ do
            loginAs True
            submitLog True "<script>alert(1)</script> https://example.com" Nothing
            statusIs 200
            assertHeader "Cache-Control" "no-store"
            assertHeader "X-Log-Id" "log-1"
            assertNoHeader "Location"
            bodyNotContains "<!DOCTYPE"
            bodyNotContains "<script>"
            htmlCount ".log-line" 1
            htmlCount ".day-change" 0
            bodyContains "&lt;script&gt;"
            bodyContains "href=\"https://example.com\""
            assertLogCount 1

        it "同じ JST 日付なら区切りを足さない" $ do
            loginAs True
            now <- liftIO getCurrentTime
            submitLog True "同じ日" (Just (tshow (jstDay now)))
            statusIs 200
            htmlCount ".day-change" 0

        it "表示中の末尾と JST 日付が違えば区切りを足す" $ do
            loginAs True
            submitLog True "新しい日" (Just "2000-01-01")
            statusIs 200
            htmlCount ".day-change" 1

        it "参照付き投稿も1行の断片で返す" $ do
            loginAs True
            submitLog True "参照元" Nothing
            submitLog True "/1\n返信" Nothing
            statusIs 200
            assertHeader "X-Log-Id" "log-2"
            htmlAnyContain ".log-reference" "-> #1"
            saved <- runDB $ getJust (toSqlKey 2 :: LogEntryId)
            liftIO $ logEntryReferenceId saved `shouldBe` Just (toSqlKey 1)

        forM_ [" ", "/0", "/999\n返信", "/delete 999", "/theme blue"] $ \draft ->
            it ("入力エラーでは本文を消さずエラーだけを返す: " <> unpack draft) $ do
                loginAs True
                submitLog True draft Nothing
                statusIs 200
                assertHeader "HX-Retarget" "#composer-error"
                assertHeader "HX-Reswap" "innerHTML"
                assertNoHeader "X-Log-Id"
                bodyContains "<p class=\"composer-error\">"
                htmlCount ".log-line" 0
                assertLogCount 0

        it "本文のパラメータが無くてもエラー断片を返す" $ do
            loginAs True
            request $ do
                setMethod "POST"
                setUrl HomeR
                addRequestHeader ("HX-Request", "true")
                addTokenFromCookie
            statusIs 200
            assertHeader "HX-Retarget" "#composer-error"
            bodyContains "本文がありません"
            assertLogCount 0

        it "通常のフォーム送信では作成した行へリダイレクトする" $ do
            loginAs True
            submitLog False "通常送信" Nothing
            statusIs 303
            headerEndsWith "Location" "/#log-1"
            assertLogCount 1

        it "通常送信のエラーでは入力した本文を描画し直す" $ do
            loginAs True
            submitLog False "/theme blue" Nothing
            statusIs 200
            htmlAnyContain ".composer-input" "/theme blue"
            htmlCount ".composer-error" 1

        it "テーマ変更は断片を差し込まず画面遷移する" $ do
            loginAs True
            submitLog True "/theme light" Nothing
            statusIs 200
            headerEndsWith "HX-Redirect" "/"
            get HomeR
            bodyContains "data-theme=\"light\""
            assertLogCount 0

        it "削除は本文を消して画面遷移する" $ do
            loginAs True
            submitLog True "削除対象" Nothing
            submitLog True "/delete 1" Nothing
            statusIs 200
            headerEndsWith "HX-Redirect" "/"
            saved <- runDB $ getJust (toSqlKey 1 :: LogEntryId)
            liftIO $ do
                logEntryBody saved `shouldBe` Nothing
                logEntryDeleted saved `shouldBe` True

        it "/ask は質問と回答の2行を返す" $ do
            loginAs True
            withModel (\_ _ -> pure (Right answerOutput))
            submitLog True "/ask 質問" (Just "2000-01-01")
            statusIs 200
            assertHeader "X-Log-Id" "log-2"
            htmlCount ".log-line" 2
            htmlCount ".day-change" 1
            htmlCount ".by-ai" 1
            bodyContains "&lt;b&gt;回答&lt;/b&gt;"
            assertLogCount 2

        it "/ask が失敗したら何も残さず理由を返す" $ do
            loginAs True
            withModel (\_ _ -> pure (Left "枠を使い切った"))
            submitLog True "/ask 質問" Nothing
            assertHeader "HX-Retarget" "#composer-error"
            bodyContains "枠を使い切った"
            assertLogCount 0

        it "AI の無い環境では /ask をエラーにする" $ do
            loginAs True
            submitLog True "/ask 質問" Nothing
            assertHeader "HX-Retarget" "#composer-error"
            assertLogCount 0

        it "所有者でなければ AI を呼ばない" $ do
            loginAs False
            called <- newIORef False
            withModel (\_ _ -> writeIORef called True >> pure (Right answerOutput))
            get (AuthR LoginR)
            submitLog True "/ask 質問" Nothing
            statusIs 403
            wasCalled <- readIORef called
            liftIO $ wasCalled `shouldBe` False

        it "ログアウトは通常のリダイレクトを XHR に返さない" $ do
            loginAs True
            submitLog True "/logout" Nothing
            statusIs 200
            headerEndsWith "HX-Redirect" "/"
            assertNoHeader "Location"
            get HomeR
            statusIs 303

-- OAuth の迂回路を本番に足さず、テストの SessionBackend だけに認証済み ID を入れる。
-- 認可と CSRF のミドルウェアはそのまま通す。
loginAs :: Bool -> YesodExample App ()
loginAs owner = do
    now <- liftIO getCurrentTime
    uid <- runDB $ insert (User 123 "owner" Nothing Nothing now)
    when owner $ runDB $ insert_ (AllowedUser "owner" (Just 123) True Nothing now)
    testModifySite $ \app -> do
        firstRequest <- newIORef True
        let backend = SessionBackend $ \req -> do
                (session, save) <- sbLoadSession (appSessionBackend app) req
                seed <- atomicModifyIORef' firstRequest (False,)
                -- 初回だけ認証を注入し、以降は実際の Cookie とログアウトに従う。
                let initial = if seed then Map.insert "_ID" (TE.encodeUtf8 (toPathPiece uid)) session else session
                pure (initial, save)
        pure (app {appSessionBackend = backend}, id)
    get HomeR

withModel :: RunModel -> YesodExample App ()
withModel run = testModifySite $ \app -> pure (app {appRunModel = Just run}, id)

answerOutput :: Value
answerOutput = object ["choices" .= [object ["message" .= object ["content" .= ("<b>回答</b>" :: Text)]]]]

submitLog :: Bool -> Text -> Maybe Text -> YesodExample App ()
submitLog htmx body previousDay = request $ do
    setMethod "POST"
    setUrl HomeR
    when htmx $ addRequestHeader ("HX-Request", "true")
    if htmx then addTokenFromCookie else addToken_ ".composer"
    addPostParam "body" body
    forM_ previousDay (addPostParam "last-day")

assertLogCount :: Int -> YesodExample App ()
assertLogCount expected = do
    actual <- runDB $ count ([] :: [Filter LogEntry])
    liftIO $ actual `shouldBe` expected

headerEndsWith :: CI ByteString -> ByteString -> YesodExample App ()
headerEndsWith name suffix = withResponse $ \response ->
    liftIO $ lookup name (simpleHeaders response) `shouldSatisfy` maybe False (suffix `B8.isSuffixOf`)
