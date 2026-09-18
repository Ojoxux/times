{- | 許可リストの判定と githubId の焼き付け。

  Transaction Script として実装する。状態を持たず、手続きの集合とする。
  ConnectionPool を受け取り IO を返すので、Yesod の Handler モナドに
  依存せず、Web アプリを起動せずテストできる。
-}
module Service.Allowlist
    ( authorizeOwner
    , upsertUser
    , isOwner
    ) where

import Data.Text (Text)
import Data.Time (getCurrentTime)
import Database.Persist.Sql

import Model.Schema

{- | GitHub から得た数値 ID と login が所有者の行に一致するか照合する。

  githubId が一致する行を最優先し、その行が所有者でなければ拒否する。
  数値 ID が見つからない場合だけ login で初回ログインを照合する。
  所有者ではない行へ githubId を焼き付けない。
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
