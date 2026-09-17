{- | 許可リストの判定と githubId の焼き付け。

  Transaction Script として実装する。状態を持たず、手続きの集合とする。
  ConnectionPool を受け取り IO を返すので、Yesod の Handler モナドに
  依存せず、Web アプリを起動せずテストできる。
-}
module Service.Allowlist
    ( Authorized (..)
    , authorize
    , authorizeOwner
    , isOwner
    , grant
    , revoke
    , listAllowed
    , upsertUser
    , isStillAllowed
    , isAuthorUser
    , loginOf
    ) where

import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Time (getCurrentTime)
import Database.Persist.Sql

import Model.Schema

-- | 認可が通った結果。Handler はこれを見て投稿権限を判断する
data Authorized = Authorized
    { allowedUserId :: AllowedUserId
    , isAuthor :: Bool
    }
    deriving (Eq, Show)

{- | GitHub からのコールバックで得た (githubId, login) を照合する。

  照合順序が重要:
  1. githubId で引く。ヒットすれば login を最新に更新して受理（改名に追随）
  2. ヒットしなければ login で引く
     - githubId が未設定なら焼き付けて受理（初回ログイン）
     - githubId が設定済みなら **別人**。拒否する

  GitHub の login は改名可能で、空いた旧 login は第三者が取得できる。
  2 の分岐が無いと、その第三者が招待済みの枠で入れてしまう。
-}
authorize :: ConnectionPool -> Int -> Text -> IO (Maybe Authorized)
authorize pool ghId lgn = runSqlPool go pool
    where
        go = do
            byId <- selectFirst [AllowedUserGithubId ==. Just ghId] []
            case byId of
                Just (Entity k v) -> do
                    update k [AllowedUserLogin =. lgn] -- 改名に追随する
                    pure (Just (Authorized k (allowedUserIsAuthor v)))
                Nothing -> do
                    byLogin <- getBy (UniqueAllowedLogin lgn)
                    case byLogin of
                        Nothing -> pure Nothing
                        -- 焼き付け済み = この login は既に別の githubId のもの。拒否
                        Just (Entity _ v)
                            | Just _ <- allowedUserGithubId v ->
                                pure Nothing
                        -- 未焼き付け = 初回ログイン。ここで固定する
                        Just (Entity k v) -> do
                            update k [AllowedUserGithubId =. Just ghId]
                            pure (Just (Authorized k (allowedUserIsAuthor v)))

{- | GitHub から得た数値 ID と login が所有者の行に一致するか照合する。

  githubId が一致する行を最優先し、その行が所有者でなければ拒否する。
  数値 ID が見つからない場合だけ login で初回ログインを照合する。
  閲覧者の行へ githubId を焼き付けない。
-}
authorizeOwner :: ConnectionPool -> Int -> Text -> IO Bool
authorizeOwner pool ghId lgn = runSqlPool go pool
    where
        go = do
            byId <- selectFirst [AllowedUserGithubId ==. Just ghId] []
            case byId of
                Just (Entity k v)
                    | allowedUserIsAuthor v -> do
                        update k [AllowedUserLogin =. lgn]
                        pure True
                    | otherwise -> pure False
                Nothing -> do
                    byLogin <- getBy (UniqueAllowedLogin lgn)
                    case byLogin of
                        Just (Entity k v)
                            | allowedUserIsAuthor v
                            , Nothing <- allowedUserGithubId v -> do
                                update k [AllowedUserGithubId =. Just ghId]
                                pure True
                        _ -> pure False

{- | UserId が所有者かを GitHub の数値 ID で判定する。

  login は同一性の根拠にせず、所有者行の githubId が一致する場合だけ
  True を返す。
-}
isOwner :: ConnectionPool -> UserId -> IO Bool
isOwner pool uid = runSqlPool go pool
    where
        go = do
            mUser <- get uid
            case mUser of
                Nothing -> pure False
                Just u -> do
                    mAllowed <-
                        selectFirst
                            [AllowedUserGithubId ==. Just (userGithubId u)]
                            []
                    pure (maybe False (allowedUserIsAuthor . entityVal) mAllowed)

{- | 招待する。githubId は初回ログイン時に焼き付けられる。

  isAuthor を引数に取るが、管理画面からは常に False を渡す運用。
  投稿者は自分ひとりで、増やす必要が出たら DB を直接触る。
-}
grant :: ConnectionPool -> Text -> Bool -> Maybe Text -> IO ()
grant pool lgn author note = do
    now <- getCurrentTime
    runSqlPool (insert_ (AllowedUser lgn Nothing author note now)) pool

{- | 剥奪する。

  セッションは暗号化 Cookie で自己完結しているため、これだけでは
  既存セッションを止められない。認可チェック側が毎リクエストで
  DB を引くことで即時に効かせる。
-}
revoke :: ConnectionPool -> Text -> IO ()
revoke pool lgn = runSqlPool (deleteBy (UniqueAllowedLogin lgn)) pool

-- | 管理画面用の一覧
listAllowed :: ConnectionPool -> IO [Entity AllowedUser]
listAllowed = runSqlPool (selectList [] [Asc AllowedUserCreatedAt])

{- | ログイン時に User レコードを作るか更新する。

  login / name / avatar は GitHub 側で変わりうるので毎回上書きする
  （改名やプロフィール変更に追随するため）。
  照合は githubId で行う。login は同一性の根拠にしない。
-}
upsertUser :: ConnectionPool -> Int -> Text -> Maybe Text -> Maybe Text -> IO UserId
upsertUser pool ghId lgn name avatar = do
    now <- getCurrentTime
    runSqlPool (go now) pool
    where
        go now = do
            existing <- getBy (UniqueGithubId ghId)
            case existing of
                Just (Entity k _) -> do
                    update
                        k
                        [ UserLogin =. lgn
                        , UserName =. name
                        , UserAvatarUrl =. avatar
                        ]
                    pure k
                Nothing ->
                    insert (User ghId lgn name avatar now)

{- | UserId が現在も許可されているかを判定する。

  User → githubId → AllowedUser の順に引く。login では引かない。
  毎リクエストで呼ばれる想定。セッションは暗号化 Cookie で自己完結して
  いるため、ここで DB を見ないと剥奪が Cookie の期限切れまで効かない。
-}
isStillAllowed :: ConnectionPool -> UserId -> IO Bool
isStillAllowed pool uid = runSqlPool go pool
    where
        go = do
            mUser <- get uid
            case mUser of
                Nothing -> pure False
                Just u -> do
                    mAllowed <-
                        selectFirst
                            [AllowedUserGithubId ==. Just (userGithubId u)]
                            []
                    pure (isJust mAllowed)

-- | UserId が投稿権限を持つか
isAuthorUser :: ConnectionPool -> UserId -> IO Bool
isAuthorUser pool uid = runSqlPool go pool
    where
        go = do
            mUser <- get uid
            case mUser of
                Nothing -> pure False
                Just u -> do
                    mAllowed <-
                        selectFirst
                            [AllowedUserGithubId ==. Just (userGithubId u)]
                            []
                    pure (maybe False (allowedUserIsAuthor . entityVal) mAllowed)

{- | UserId に対応する許可リスト上の login を返す。

  自分自身かどうかの判定に使う。User.login ではなく AllowedUser.login を
  返すのは、剥奪の対象が AllowedUser の行だから。
  両者は authorize が同期させているが、判定の基準を揃えておく。
-}
loginOf :: ConnectionPool -> UserId -> IO (Maybe Text)
loginOf pool uid = runSqlPool go pool
    where
        go = do
            mUser <- get uid
            case mUser of
                Nothing -> pure Nothing
                Just u -> do
                    mAllowed <-
                        selectFirst
                            [AllowedUserGithubId ==. Just (userGithubId u)]
                            []
                    pure (allowedUserLogin . entityVal <$> mAllowed)
