// 表示テーマの手動切り替え。
//
// 未設定なら OS 設定に追随する（CSS 側の prefers-color-scheme が効く）。
// 一度でも切り替えたら localStorage に記録し、以後はそちらを優先する。
//
// ちらつき防止のために、data-theme の適用はこのファイルではなく
// <head> 内のインラインスクリプトで行っている。defer で読むこのファイルが
// 走る頃には既に描画が始まっており、そこで属性を付けても手遅れになる。
(function () {
    'use strict';

    var btn = document.getElementById('theme-toggle');
    if (!btn) return;

    btn.addEventListener('click', function () {
        var root = document.documentElement;
        var current = root.getAttribute('data-theme');

        // 未設定のときは OS 設定の逆へ倒す。ボタンを押した以上、
        // 見た目が変わらないと壊れているように見えるため。
        if (!current) {
            var prefersDark = window.matchMedia('(prefers-color-scheme: dark)').matches;
            current = prefersDark ? 'dark' : 'light';
        }

        var next = current === 'dark' ? 'light' : 'dark';
        root.setAttribute('data-theme', next);

        try {
            localStorage.setItem('theme', next);
        } catch (e) {
            // プライベートブラウジング等で保存できなくても、
            // そのページ内での切り替えは効かせる。
        }
    });
})();
