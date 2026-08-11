{-# LANGUAGE OverloadedStrings #-}
module Service.AuthzSpec (spec) where

import Test.Hspec
import ServiceTestSupport
import qualified Service.Allowlist as Allowlist

spec :: Spec
spec = describe "UserId からの権限判定" $ do

    it "許可リストにいるユーザーは閲覧できる" $ withTestPool $ \pool -> do
        _   <- seedAllowed pool "alice" (Just 1001) False
        uid <- seedUser pool 1001 "alice"
        Allowlist.isStillAllowed pool uid `shouldReturn` True

    -- セッションは暗号化 Cookie で自己完結しているので、
    -- 毎リクエストで DB を引かないと剥奪が Cookie 期限切れまで効かない。
    it "許可リストから消すと即座に閲覧できなくなる" $ withTestPool $ \pool -> do
        _   <- seedAllowed pool "alice" (Just 1001) False
        uid <- seedUser pool 1001 "alice"
        Allowlist.isStillAllowed pool uid `shouldReturn` True

        Allowlist.revoke pool "alice"

        Allowlist.isStillAllowed pool uid `shouldReturn` False

    it "許可リストにないユーザーは閲覧できない" $ withTestPool $ \pool -> do
        uid <- seedUser pool 1001 "stranger"
        Allowlist.isStillAllowed pool uid `shouldReturn` False

    -- 照合は githubId で行う。login では引かない。
    it "githubId が未焼き付けの招待では通らない" $ withTestPool $ \pool -> do
        _   <- seedAllowed pool "alice" Nothing False
        uid <- seedUser pool 1001 "alice"
        Allowlist.isStillAllowed pool uid `shouldReturn` False

    it "isAuthor が False なら投稿できない" $ withTestPool $ \pool -> do
        _   <- seedAllowed pool "reader" (Just 1001) False
        uid <- seedUser pool 1001 "reader"
        Allowlist.isAuthorUser pool uid `shouldReturn` False

    it "isAuthor が True なら投稿できる" $ withTestPool $ \pool -> do
        _   <- seedAllowed pool "me" (Just 1) True
        uid <- seedUser pool 1 "me"
        Allowlist.isAuthorUser pool uid `shouldReturn` True

    it "剥奪されると投稿権限も失う" $ withTestPool $ \pool -> do
        _   <- seedAllowed pool "me" (Just 1) True
        uid <- seedUser pool 1 "me"
        Allowlist.revoke pool "me"
        Allowlist.isAuthorUser pool uid `shouldReturn` False
