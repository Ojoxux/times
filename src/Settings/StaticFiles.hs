{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE NoImplicitPrelude #-}

module Settings.StaticFiles where

import Settings (appStaticDir, compileTimeAppSettings)
import Settings.StaticFiles.Tracked (staticFilesTracked)

-- public/static の各ファイルへの型付きのルートを作る。存在しないファイルを
-- 参照するとコンパイルが通らない。例えば public/static/img/login-art.jpg は
-- Hamlet から @{StaticR img_login_art_jpg} で参照する（- と . は _ になる）。
-- 実行中に足したファイルにはルートができない。
--
-- URL にはファイルの中身のハッシュ（?etag=…）が入る。ファイルを差し替えると
-- staticFilesTracked がこのモジュールを再コンパイルさせ、URL も変わる。
-- 仕組みと、cabal 側に要る設定は Settings.StaticFiles.Tracked を参照。
--
-- Lucide の原本 SVG とライセンスも public/static/icons/lucide に同梱する。
-- 表示時は currentColor を継承させるため、必要なパスを Hamlet に埋め込む。
staticFilesTracked (appStaticDir compileTimeAppSettings)
