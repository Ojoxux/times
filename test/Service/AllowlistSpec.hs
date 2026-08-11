{-# LANGUAGE OverloadedStrings #-}
module Service.AllowlistSpec (spec) where

import Test.Hspec
import Data.Maybe (isJust, isNothing)
import ServiceTestSupport
import qualified Service.Allowlist as Allowlist

spec :: Spec
spec = describe "Service.Allowlist" $ do

    describe "authorize の基本" $ do

        it "未登録の login を拒否する" $ withTestPool $ \pool -> do
            result <- Allowlist.authorize pool 1001 "stranger"
            result `shouldSatisfy` isNothing

        it "登録済みの login を受理する" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "alice" Nothing False
            result <- Allowlist.authorize pool 1001 "alice"
            result `shouldSatisfy` isJust

        it "isAuthor を正しく返す" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "me"     Nothing True
            _ <- seedAllowed pool "reader" Nothing False

            author <- Allowlist.authorize pool 1 "me"
            reader <- Allowlist.authorize pool 2 "reader"

            (Allowlist.isAuthor <$> author) `shouldBe` Just True
            (Allowlist.isAuthor <$> reader) `shouldBe` Just False
