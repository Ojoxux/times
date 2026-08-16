// エディタのツールバーとキーボード操作。
//
// Markdown の描画はサーバー側 (Support.Markdown) が唯一の責任を持つ。
// ここでは入力の補助だけを行い、プレビューの生成には関与しない。
(function () {
  'use strict';

  const form = document.querySelector('.composer');
  if (!form) return;

  const input = form.querySelector('.composer-input');
  const preview = document.getElementById('preview');
  const toggle = form.querySelector('.preview-toggle');

  // 選択範囲を記法で囲む。選択が無ければ記法だけ挿入してカーソルを中へ。
  form.querySelectorAll('.toolbar button[data-wrap]').forEach(function (btn) {
    btn.addEventListener('click', function () {
      const mark = btn.dataset.wrap;
      const start = input.selectionStart;
      const end = input.selectionEnd;
      const sel = input.value.slice(start, end);

      input.setRangeText(mark + sel + mark, start, end, 'end');
      if (sel === '') {
        // 空選択なら閉じ記号の手前にカーソルを置く
        input.selectionStart = input.selectionEnd = start + mark.length;
      }
      input.focus();
    });
  });

  // 行頭に記号を付ける（引用・リスト）
  form.querySelectorAll('.toolbar button[data-prefix]').forEach(function (btn) {
    btn.addEventListener('click', function () {
      const prefix = btn.dataset.prefix;
      const start = input.selectionStart;
      const lineStart = input.value.lastIndexOf('\n', start - 1) + 1;

      input.setRangeText(prefix, lineStart, lineStart, 'end');
      input.focus();
    });
  });

  const linkBtn = form.querySelector('[data-link]');
  if (linkBtn) {
    linkBtn.addEventListener('click', function () {
      const start = input.selectionStart;
      const end = input.selectionEnd;
      const sel = input.value.slice(start, end) || 'テキスト';

      input.setRangeText('[' + sel + '](url)', start, end, 'end');
      input.focus();
    });
  }

  // プレビューの表示切り替え。
  // 描画自体は htmx が PreviewR を叩いて行う。
  toggle.addEventListener('click', function () {
    if (preview.classList.contains('hidden')) {
      htmx.trigger(input, 'preview-now');
      preview.classList.remove('hidden');
      toggle.classList.add('previewing');
      toggle.title = '編集に戻る';
      toggle.setAttribute('aria-label', '編集に戻る');
    } else {
      preview.classList.add('hidden');
      toggle.classList.remove('previewing');
      toggle.title = 'プレビュー';
      toggle.setAttribute('aria-label', 'プレビュー');
    }
  });

  // Cmd+Enter / Ctrl+Enter で投稿
  input.addEventListener('keydown', function (e) {
    if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') {
      e.preventDefault();
      form.requestSubmit();
    }
  });
})();
