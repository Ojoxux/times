// エディタのツールバーとキーボード操作。
//
// Markdown の描画はサーバー側 (Support.Markdown) が唯一の責任を持つ。
// ここでは入力の補助だけを行い、プレビューの生成には関与しない。
//
// document に一度だけリスナーを置き、イベントの発生元から所属フォームを辿る。
// 読み込み時に要素を掴む方式だと、htmx で後から差し込まれた編集フォームに
// リスナーが付かない。委譲にすると初期化の順序にも要素の存在にも依存しない。
(function () {
  'use strict';

  // イベントの発生元から、所属するコンポーザの入力欄を辿る
  function inputFor(el) {
    const form = el.closest('.composer');
    return form ? form.querySelector('.composer-input') : null;
  }

  document.addEventListener('click', function (e) {
    // 選択範囲を記法で囲む。選択が無ければ記法だけ挿入してカーソルを中へ。
    const wrap = e.target.closest('.toolbar button[data-wrap]');
    if (wrap) {
      const input = inputFor(wrap);
      if (!input) return;
      const mark = wrap.dataset.wrap;
      const start = input.selectionStart;
      const end = input.selectionEnd;
      const sel = input.value.slice(start, end);

      input.setRangeText(mark + sel + mark, start, end, 'end');
      if (sel === '') {
        // 空選択なら閉じ記号の手前にカーソルを置く
        input.selectionStart = input.selectionEnd = start + mark.length;
      }
      input.focus();
      return;
    }

    // 行頭に記号を付ける（引用・リスト）
    const prefixBtn = e.target.closest('.toolbar button[data-prefix]');
    if (prefixBtn) {
      const input = inputFor(prefixBtn);
      if (!input) return;
      const prefix = prefixBtn.dataset.prefix;
      const start = input.selectionStart;
      const lineStart = input.value.lastIndexOf('\n', start - 1) + 1;

      input.setRangeText(prefix, lineStart, lineStart, 'end');
      input.focus();
      return;
    }

    const linkBtn = e.target.closest('[data-link]');
    if (linkBtn) {
      const input = inputFor(linkBtn);
      if (!input) return;
      const start = input.selectionStart;
      const end = input.selectionEnd;
      const sel = input.value.slice(start, end) || 'テキスト';

      input.setRangeText('[' + sel + '](url)', start, end, 'end');
      input.focus();
      return;
    }

    // プレビューの表示切り替え。
    // 描画自体は htmx が PreviewR を叩いて行う。
    const toggle = e.target.closest('.preview-toggle');
    if (toggle) {
      const form = toggle.closest('.composer');
      if (!form) return;
      const input = form.querySelector('.composer-input');
      const preview = form.querySelector('.preview');
      if (!input || !preview) return;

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
    }
  });

  // Cmd+Enter / Ctrl+Enter で送信
  document.addEventListener('keydown', function (e) {
    if (!(e.metaKey || e.ctrlKey) || e.key !== 'Enter') return;
    const input = e.target.closest('.composer-input');
    if (!input) return;
    const form = input.closest('.composer');
    if (!form) return;
    e.preventDefault();
    form.requestSubmit();
  });
})();
