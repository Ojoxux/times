{-# LANGUAGE InstanceSigs #-}
{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE TypeOperators #-}
{-# LANGUAGE ViewPatterns #-}
{-# LANGUAGE NoImplicitPrelude #-}

module Foundation where

import Data.FileEmbed (embedStringFile)
import Data.Kind (Type)
import Import.NoFoundation
import qualified Service.Allowlist as Allowlist
import Support.GitHubProfile (GitHubProfile (..), parseGitHubProfile)
import Support.Theme (Theme, defaultTheme, parseTheme, themeName, themeSessionKey)
import System.Environment (lookupEnv)

-- NoImplicitPrelude のため ~ がスコープ外になる。
-- GHC 9.4 以降 ~ は Data.Type.Equality から export される通常の型演算子。

import Control.Monad.Logger (LogSource)
import Data.Type.Equality (type (~))
import Database.Persist.Sql (ConnectionPool, runSqlPool)
import Text.Hamlet (hamletFile)
import Text.Jasmine (minifym)
import Web.Cookie (SetCookie (..), defaultSetCookie, sameSiteLax)

import qualified Data.CaseInsensitive as CI
import qualified Data.Text.Encoding as TE
import Yesod.Auth.Message (AuthMessage (InvalidLogin, NowLoggedIn), japaneseMessage)
import Yesod.Auth.OAuth2.GitHub (oauth2GitHubWidget)
import Yesod.Core.Types (Logger)
import qualified Yesod.Core.Unsafe as Unsafe
import Yesod.Default.Util (addStaticContentExternal)

{- | The foundation datatype for your application. This can be a good place to
keep settings and values requiring initialization before your application
starts running, such as database connections. Every handler will have
access to the data present here.
-}
data App = App
    { appSettings :: AppSettings
    , appStatic :: Static
    -- ^ Settings for static file serving.
    , appConnPool :: ConnectionPool
    -- ^ Database connection pool.
    , appHttpManager :: Manager
    , appLogger :: Logger
    }

-- scaffold の MenuItem / MenuTypes は削除した。
-- Bootstrap の navbar を組み立てるための型で、自前のマークアップに
-- 置き換えた際に使わなくなった。

-- This is where we define all of the routes in our application. For a full
-- explanation of the syntax, please see:
-- http://www.yesodweb.com/book/routing-and-handlers
--
-- Note that this is really half the story; in Application.hs, mkYesodDispatch
-- generates the rest of the code. Please see the following documentation
-- for an explanation for this split:
-- http://www.yesodweb.com/book/scaffolding-and-the-site-template#scaffolding-and-the-site-template_foundation_and_application_modules
--
-- This function also generates the following type synonyms:
-- type Handler = HandlerFor App
-- type Widget = WidgetFor App ()
mkYesodData "App" $(parseRoutesFile "config/routes.yesodroutes")

-- | A convenient synonym for creating forms.
type Form x = Html -> MForm (HandlerFor App) (FormResult x, Widget)

-- | A convenient synonym for database access functions.
type DB a =
    forall (m :: Type -> Type).
    (MonadUnliftIO m) => ReaderT SqlBackend m a

-- Please see the documentation for the Yesod typeclass. There are a number
-- of settings which can be configured by overriding methods here.
instance Yesod App where
    -- Controls the base of generated URLs. For more information on modifying,
    -- see: https://github.com/yesodweb/yesod/wiki/Overriding-approot
    approot :: Approot App
    approot = ApprootRequest $ \app req ->
        case appRoot $ appSettings app of
            Nothing -> getApprootText guessApproot app req
            Just root -> root

    -- Store session data on the client in encrypted cookies,
    -- default session idle timeout is 120 minutes
    -- セッション鍵は環境変数から読む。
    --
    -- scaffold の既定は config/client_session_key.aes への自動生成だが、
    -- それだとコンテナ環境で再起動のたびに鍵が変わり、全員がログアウトされる。
    -- ローカルでは動いてしまいデプロイ時に初めて顕在化する種類の不具合なので、
    -- 最初から環境変数に寄せる。
    --
    -- 鍵が未設定なら envClientSessionBackend が起動時に失敗する。
    -- 黙って自動生成する経路を残さないことが目的。
    --
    -- Cookie には Secure と SameSite=Lax を付ける。Secure が無いと
    -- http:// へのリクエストにセッションが平文で載り、盗聴されると
    -- そのまま所有者として使われる。ローカルの http://localhost は
    -- ブラウザが安全な文脈として扱うので、Secure でも Cookie が届く。
    makeSessionBackend :: App -> IO (Maybe SessionBackend)
    makeSessionBackend _ = sslOnlySessions . laxSameSiteSessions $ do
        mKey <- lookupEnv "SESSION_KEY"
        case mKey of
            Just k
                | not (null k) ->
                    Just
                        <$> envClientSessionBackend
                            120 -- timeout in minutes
                            "SESSION_KEY"
            _ ->
                error
                    $ unlines
                        [ "SESSION_KEY が未設定です。"
                        , "  openssl rand -base64 96 | tr -d '\\n'"
                        , "で生成して .env に設定してください。"
                        ]

    -- Yesod Middleware allows you to run code before and after each handler function.
    -- The defaultYesodMiddleware adds the response header "Vary: Accept, Accept-Language" and performs authorization checks.
    -- Some users may also want to add the defaultCsrfMiddleware, which:
    --   a) Sets a cookie with a CSRF token in it.
    --   b) Validates that incoming write requests include that token in either a header or POST parameter.
    -- To add it, chain it together with the defaultMiddleware: yesodMiddleware = defaultYesodMiddleware . defaultCsrfMiddleware
    -- For details, see the CSRF documentation in the Yesod.Core.Handler module of the yesod-core package.
    -- CSRF 検証を有効にする。
    --
    -- scaffold の既定は defaultYesodMiddleware のみで、CSRF は無効。
    -- 認証が Cookie ベースなので、無効のままだと攻撃者のサイトから
    -- 被害者のブラウザ経由で POST を発行され、投稿や削除が実行できてしまう。
    --
    -- csrfSetCookieMiddleware がトークンを Cookie に置き、
    -- csrfCheckMiddleware が write リクエストで検証する。
    --
    -- HSTS でブラウザに http を使わせない。Secure の Cookie と組にしないと、
    -- 初回の http アクセスで平文の通信が残る。
    --
    -- X-Frame-Options で他サイトの iframe に埋め込ませない。削除の確認画面は
    -- 1クリックで確定するので、透明な iframe 越しに押させる手口が成立する。
    yesodMiddleware :: (ToTypedContent res) => Handler res -> Handler res
    yesodMiddleware =
        defaultYesodMiddleware
            . (`csrfSetCookieMiddleware` csrfCookie)
            . defaultCsrfCheckMiddleware
            . sslOnlyMiddleware hstsMinutes
            . denyFraming

    defaultLayout :: Widget -> Handler Html
    defaultLayout widget = do
        mmsg <- getMessage

        -- htmx に渡す CSRF トークン。body に一度だけ置いて配下に継承させる。
        mtoken <- reqToken <$> getRequest

        -- 表示テーマはセッションに置く。クライアント側で localStorage を
        -- 読む必要が無くなり、描画前のちらつき防止スクリプトを消せる。
        theme <- currentTheme

        -- ログイン画面の出し分けは無くなった。メッセージの見た目が全画面で
        -- 同じ通知行になり、画面ごとに置き場所を変える理由が消えたため。

        -- scaffold のメニュー構築（MenuItem / breadcrumbs / navbar）は削除した。
        -- Bootstrap 前提のマークアップを自前の構造に置き換えた際に、
        -- どれも使わなくなったため。

        -- default-layout が body の中身、default-layout-wrapper がページ全体。
        -- 分けているのは、最終的に hamletToRepHtml へ渡す値が Widget に
        -- なれないため。この構造にすると body 側で Widget の機能が使える。

        pc <- widgetToPageContent $ do
            $(widgetFile "default-layout")
        withUrlRenderer $(hamletFile "templates/default-layout-wrapper.hamlet")

    -- The page to be redirected to when authentication is required.
    authRoute ::
        App ->
        Maybe (Route App)
    authRoute _ = Just $ AuthR LoginR

    -- 認可は policyFor に一元化する。ここは解釈するだけ。
    isAuthorized ::
        Route App ->
        -- \^ The route the user is visiting.
        Bool ->
        -- \^ Whether or not this is a "write" request.
        Handler AuthResult
    isAuthorized route isWrite = do
        let policy = policyFor route isWrite
        forM_ (cacheControlFor policy) (addHeader "Cache-Control")
        case policy of
            Open -> pure Authorized
            Owner -> requireOwner

    -- This function creates static content files in the static folder
    -- and names them based on a hash of their content. This allows
    -- expiration dates to be set far in the future without worry of
    -- users receiving stale content.
    addStaticContent ::
        Text ->
        -- \^ The file extension
        Text ->
        -- \^ The MIME content type
        LByteString ->
        -- \^ The contents of the file
        Handler (Maybe (Either Text (Route App, [(Text, Text)])))
    addStaticContent ext mime content = do
        master <- getYesod
        let staticDir = appStaticDir $ appSettings master
        addStaticContentExternal
            minifym
            genFileName
            staticDir
            (StaticR . flip StaticRoute [])
            ext
            mime
            content
        where
            -- Generate a unique filename based on the content itself
            genFileName lbs = "autogen-" ++ base64md5 lbs

    -- What messages should be logged. The following includes all messages when
    -- in development, and warnings and errors in production.
    shouldLogIO :: App -> LogSource -> LogLevel -> IO Bool
    shouldLogIO app _source level =
        return
            $ appShouldLogAll (appSettings app)
            || level
            == LevelWarn
            || level
            == LevelError

    makeLogger :: App -> IO Logger
    makeLogger = return . appLogger

-- Define breadcrumbs.
instance YesodBreadcrumbs App where
    -- Takes the route that the user is currently on, and returns a tuple
    -- of the 'Text' that you want the label to display, and a previous
    -- breadcrumb route.
    breadcrumb ::
        Route App ->
        -- \^ The route the user is visiting currently.
        Handler (Text, Maybe (Route App))
    breadcrumb HomeR = return ("Home", Nothing)
    breadcrumb (AuthR _) = return ("Login", Just HomeR)
    breadcrumb _ = return ("home", Nothing)

-- How to run database actions.
instance YesodPersist App where
    type YesodPersistBackend App = SqlBackend
    runDB :: SqlPersistT Handler a -> Handler a
    runDB action = do
        master <- getYesod
        runSqlPool action $ appConnPool master

instance YesodPersistRunner App where
    getDBRunner :: Handler (DBRunner App, Handler ())
    getDBRunner = defaultGetDBRunner appConnPool

instance YesodAuth App where
    type AuthId App = UserId

    -- Where to send a user after successful login
    loginDest :: App -> Route App
    loginDest _ = HomeR

    -- Where to send a user after logout
    logoutDest :: App -> Route App
    logoutDest _ = HomeR

    -- redirectToReferer は既定の False のままにする。True にすると
    -- /auth/login を開いたときの Referer がログイン後の戻り先になり、
    -- 同一オリジンかを検査しないため攻撃者のサイトへ戻されてしまう。

    authenticate ::
        (MonadHandler m, HandlerSite m ~ App) =>
        Creds App -> m (AuthenticationResult App)
    -- GitHub のコールバックを所有者行と照合する。
    --
    -- yesod-auth-oauth2 は credsExtra に accessToken と userResponse の
    -- 2つだけを入れてくる（実測で確認）。プロフィール情報は userResponse の
    -- JSON にまとまっているので、Support.GitHubProfile でパースする。
    --
    -- 順序が重要: authorizeOwner を先に呼び、通過した場合のみ
    -- upsertUser する。逆にすると、所有者以外の User レコードが溜まる。
    authenticate creds = do
        pool <- liftHandler $ getsYesod appConnPool
        case lookup "userResponse" (credsExtra creds) of
            Nothing -> pure (UserError InvalidLogin)
            Just raw -> case parseGitHubProfile raw of
                Left _ -> pure (UserError InvalidLogin)
                Right p -> do
                    accepted <-
                        liftIO (Allowlist.authorizeOwner pool (ghpId p) (ghpLogin p))
                    if accepted
                        then do
                            uid <-
                                liftIO
                                    $ Allowlist.upsertUser
                                        pool
                                        (ghpId p)
                                        (ghpLogin p)
                                        (ghpName p)
                                        (ghpAvatarUrl p)
                            pure (Authenticated uid)
                        else pure (UserError InvalidLogin)

    -- You can add other plugins like Google Email, email or OAuth here
    -- GitHub OAuth のみ。
    --
    -- scaffold の authDummy は削除した。appAuthDummyLogin は開発時に
    -- True になるため、残すと開発中は誰でも任意の ident でログインできる。
    -- クローズドなサイトでその迂回路を用意しない。
    --
    -- oauth2GitHub は "Login via github" というリンク文言をライブラリ側に
    -- ハードコードしている（AuthMessage を経由しないただの whamlet リテラル）。
    -- renderAuthMessage では変えられないので、widget を受け取る版を使う。
    authPlugins :: App -> [AuthPlugin App]
    authPlugins app =
        [ oauth2GitHubWidget
            githubLoginLabel
            (appGithubOauthClientId (appSettings app))
            (appGithubOauthClientSecret (appSettings app))
        ]

    -- サイトの表示は日本語で統一する。既定は英語 (defaultMessage) なので、
    -- ライブラリ同梱の japaneseMessage に差し替える。
    --
    -- InvalidLogin だけは上書きする。所有者以外を拒否することは伝えるが、
    -- 許可リストの内部状態は表示しない。
    renderAuthMessage :: App -> [Lang] -> AuthMessage -> Text
    renderAuthMessage _ _ InvalidLogin =
        "このアカウントではログインできません。"
    renderAuthMessage _ _ NowLoggedIn = "You're now logged in"
    renderAuthMessage _ _ msg = japaneseMessage msg

    -- getMessage は一度読むとセッションから消えるので、ここで先に読んでおくと
    -- default-layout 側の getMessage は必ず Nothing になり、.log-notice の
    -- 二重表示を防げる。
    authLayout :: (MonadHandler m, HandlerSite m ~ App) => Widget -> m Html
    authLayout widget =
        liftHandler $ do
            mmsg <- getMessage
            defaultLayout $ do
                addScriptAttrs (StaticR login_art_js) [("defer", "")]
                [whamlet|
            <main .login>
              <div .login-art aria-hidden=true>
                <pre style="background-image: url(@{StaticR img_login_art_jpg})">#{loginArt}
              <div .login-panel>
                <h1 .login-title>times_ojoxux
                $maybe msg <- mmsg
                  <p .login-message role=status>#{msg}
                ^{widget}
        |]

{- | ログイン画面の左側に出すアイコンのアスキーアート。

  static/img/login-art.jpg から一度だけ 140桁×93行に変換したテキスト。
  桁数と行数は lucius の文字サイズ計算が前提にしている。
-}
loginArt :: Text
loginArt = $(embedStringFile "config/login-art.txt")

{- | GitHub のログインリンクの中身。プラグインが <a> で包む。

  マークはインライン SVG にする。外部 CDN を参照しないのは
  default-layout.hamlet のテーマ切替アイコンと同じ理由。
-}
githubLoginLabel :: Widget
githubLoginLabel =
    [whamlet|
        <svg .icon aria-hidden="true" viewBox="0 0 24 24" fill="currentColor">
          <path d="M12 .5C5.37.5 0 5.87 0 12.5c0 5.3 3.44 9.8 8.21 11.39.6.11.82-.26.82-.58 0-.29-.01-1.05-.02-2.06-3.34.73-4.04-1.61-4.04-1.61-.55-1.39-1.33-1.76-1.33-1.76-1.09-.75.08-.73.08-.73 1.2.09 1.84 1.24 1.84 1.24 1.07 1.83 2.81 1.3 3.5.99.11-.78.42-1.31.76-1.61-2.67-.3-5.47-1.33-5.47-5.93 0-1.31.47-2.38 1.24-3.22-.13-.3-.54-1.52.11-3.18 0 0 1.01-.32 3.3 1.23a11.5 11.5 0 0 1 6.01 0c2.29-1.55 3.3-1.23 3.3-1.23.65 1.66.24 2.88.12 3.18.77.84 1.23 1.91 1.23 3.22 0 4.61-2.81 5.63-5.49 5.93.43.37.82 1.1.82 2.22 0 1.6-.02 2.89-.02 3.29 0 .32.22.7.83.58A12 12 0 0 0 24 12.5C24 5.87 18.63.5 12 .5Z">
        Sign in with GitHub
    |]

-- | Access function to determine if a user is logged in.
isAuthenticated :: Handler AuthResult
isAuthenticated = do
    muid <- maybeAuthId
    return $ case muid of
        Nothing -> Unauthorized "You must login to access this page"
        Just _ -> Authorized

instance YesodAuthPersist App

-- This instance is required to use forms. You can modify renderMessage to
-- achieve customized and internationalized form validation messages.
instance RenderMessage App FormMessage where
    renderMessage :: App -> [Lang] -> FormMessage -> Text
    renderMessage _ _ = defaultFormMessage

-- Useful when writing code that is re-usable outside of the Handler context.
-- An example is background jobs that send email.
-- This can also be useful for writing code that works across multiple Yesod applications.
instance HasHttpManager App where
    getHttpManager :: App -> Manager
    getHttpManager = appHttpManager

unsafeHandler :: App -> Handler a -> IO a
unsafeHandler = Unsafe.fakeHandlerGetLogger appLogger

-- | セッションに入っているテーマ。未設定・壊れた値は既定へ倒す。
currentTheme :: Handler Theme
currentTheme = do
    stored <- lookupSession themeSessionKey
    pure (fromMaybe defaultTheme (stored >>= parseTheme))

-- Note: Some functionality previously present in the scaffolding has been
-- moved to documentation in the Wiki. Following are some hopefully helpful
-- links:
--
-- https://github.com/yesodweb/yesod/wiki/Sending-email
-- https://github.com/yesodweb/yesod/wiki/Serve-static-files-from-a-separate-domain
-- https://github.com/yesodweb/yesod/wiki/i18n-messages-in-the-scaffolding

{- | ルートに必要な権限。

  純粋関数にしてあるので、対応表そのものをテストできる。
  isAuthorized の中に判定を直書きすると、「どのルートにどの権限を
  割り当てたか」を検証する手段が無くなる。
-}
data Policy
    = -- | 認証不要
      Open
    | -- | 所有者のみ
      Owner
    deriving (Eq, Show)

{- | 既定拒否のホワイトリスト。

  ワイルドカードを置かず、ルートごとに明示する。網羅パターンマッチなので
  ルートを1本足すとコンパイラが未記述を指摘する。
  ブラックリスト方式だと、新しいルートを足した瞬間に穴が開く。
-}
policyFor :: Route App -> Bool -> Policy
policyFor (StaticR _) _ = Open
policyFor (AuthR _) _ = Open
policyFor FaviconR _ = Open
policyFor RobotsR _ = Open
policyFor HomeR _ = Owner
policyFor (LogR _) _ = Owner
policyFor (DeleteR _) _ = Owner
policyFor (LogBeforeR _) _ = Owner

{- | 認可ポリシーに応じた Cache-Control。

  Owner のレスポンスには投稿本文などの非公開情報が含まれるため、
  ブラウザや中間キャッシュへ保存させない。認可と同じポリシーから
  導出することで、新しい非公開ルートを追加した際の付け忘れを防ぐ。
-}
cacheControlFor :: Policy -> Maybe Text
cacheControlFor Open = Nothing
cacheControlFor Owner = Just "no-store"

{- | 所有者権限。毎リクエストで DB を引く。

  セッションは暗号化 Cookie で自己完結しているため、DB を見ないと
  所有者行を削除しても Cookie の期限切れまでアクセスされ続ける。
-}
requireOwner :: Handler AuthResult
requireOwner = do
    mUser <- maybeAuthId
    case mUser of
        Nothing -> pure AuthenticationRequired
        Just uid -> do
            pool <- getsYesod appConnPool
            ok <- liftIO (Allowlist.isOwner pool uid)
            pure (if ok then Authorized else Unauthorized "このアカウントにはアクセスできません")

-- | HSTS の有効期間。1年。
hstsMinutes :: Int
hstsMinutes = 60 * 24 * 365

{- | CSRF トークンを置く Cookie。

  defaultCsrfMiddleware が使う既定の Cookie は属性が Path だけで、
  http:// へのリクエストにも載る。名前とパスは既定と揃え、
  セッション Cookie と同じく Secure と SameSite=Lax を付ける。
-}
csrfCookie :: SetCookie
csrfCookie =
    defaultSetCookie
        { setCookieName = defaultCsrfCookieName
        , setCookiePath = Just "/"
        , setCookieSecure = True
        , setCookieSameSite = Just sameSiteLax
        }

-- | 全レスポンスで iframe への埋め込みを禁止する。
denyFraming :: Handler res -> Handler res
denyFraming handler = addHeader "X-Frame-Options" "DENY" >> handler

{- | htmx の hx-headers に渡す JSON を作る。

  body に一度だけ置けば、配下の全 htmx リクエストがこのヘッダを送る。
  ヘッダ名は yesod-core の defaultCsrfHeaderName（実測で "X-XSRF-TOKEN"）を
  使う。ハードコードすると yesod 側の変更に追随できない。
-}
csrfHeaders :: Text -> Text
csrfHeaders token =
    concat
        [ "{\""
        , TE.decodeUtf8 (CI.original defaultCsrfHeaderName)
        , "\": \""
        , token
        , "\"}"
        ]

{- | 通常のフォーム用の CSRF 隠しフィールド。

  htmx のリクエストは body の hx-headers でトークンを送るが、
  素の <form> による POST はヘッダを付けられないので、
  defaultCsrfMiddleware が見るパラメータ名で hidden に入れる。
  フォームを書くたびにこれを置く。
-}
csrfField :: Widget
csrfField = do
    mtoken <- reqToken <$> getRequest
    [whamlet|
        $maybe token <- mtoken
            <input type=hidden name=#{defaultCsrfParamName} value=#{token}>
    |]
