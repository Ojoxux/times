{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE NoImplicitPrelude #-}

module Settings.StaticFiles where

import Settings (appStaticDir, compileTimeAppSettings)
import Yesod.Static (staticFiles)

-- This generates easy references to files in the static directory at compile time,
-- giving you compile-time verification that referenced files exist.
-- Lucide の原本 SVG とライセンスも static/icons/lucide に同梱する。
-- 表示時は currentColor を継承させるため、必要なパスを Hamlet に埋め込む。
-- staticFiles はファイル内容由来の etag もここへ埋め込む。静的ファイルを
-- 差し替えたら、このモジュールの内容も変えて Cabal に再コンパイルさせる。
-- touch だけでは内容ハッシュが変わらず、ブラウザが旧URLを使い続ける。
-- 2026-09: Web フォントを Saitamaar へ統一した。
-- 2026-09: ログイン画面のアートを色付けする img/login-art.jpg（縦長）を足した。
-- 2026-09: アートをちらつかせる login-art.js を足した。
-- 2026-09: 過去ログの無限スクロールを行う timeline-scroll.js を足した。
-- Warning: any files added to your static directory during run-time can't be
-- accessed this way. You'll have to use their FilePath or URL to access them.
--
-- For example, to refer to @static/js/script.js@ via an identifier, you'd use:
--
--     js_script_js
--
-- If the identifier is not available, you may use:
--
--     StaticFile ["js", "script.js"] []
staticFiles (appStaticDir compileTimeAppSettings)

-- If you prefer to updating the references by force
--  -- especially when you are devloping like `stack exec -- yesod devel` --
-- you can update references by chaning file stamp.
--
-- On linux or Unix-like system, you can use
--     shell> touch /Path/To/Settings/StaticFiles.hs
--
-- or save without changes on your favorite editor.
-- so yesod devel will re-compile automatically and generate the refereces
-- including new one.
--
-- In this way you can use on your shakespearean template(s)
-- Let's say you have image on "yourStaticDir/img/background-1.jpg"
-- you can use the reference of the file on shakespearean templates like bellow
--
--     /* note: `-' becomes '_' as well */
--     @{StaticR img_background_1_jpg}
