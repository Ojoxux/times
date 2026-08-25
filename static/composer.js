// エディタのツールバーとキーボード操作。
//
// Markdown の描画はサーバー側 (Support.Markdown) が唯一の責任を持つ。
// ここでは入力の補助だけを行い、プレビューの生成には関与しない。
//
// document に一度だけリスナーを置き、イベントの発生元から所属フォームを辿る。
// 読み込み時に要素を掴む方式だと、htmx で後から差し込まれた編集フォームに
// リスナーが付かない。委譲にすると初期化の順序にも要素の存在にも依存しない。
(function () {
  "use strict";

  // イベントの発生元から、所属するコンポーザの入力欄を辿る
  function inputFor(el) {
    const form = el.closest(".composer");
    return form ? form.querySelector(".composer-input") : null;
  }

  document.addEventListener("click", function (e) {
    // 選択範囲を記法で囲む。選択が無ければ記法だけ挿入してカーソルを中へ。
    const wrap = e.target.closest(".toolbar button[data-wrap]");
    if (wrap) {
      const input = inputFor(wrap);
      if (!input) return;
      const mark = wrap.dataset.wrap;
      const start = input.selectionStart;
      const end = input.selectionEnd;
      const sel = input.value.slice(start, end);

      input.setRangeText(mark + sel + mark, start, end, "end");
      if (sel === "") {
        // 空選択なら閉じ記号の手前にカーソルを置く
        input.selectionStart = input.selectionEnd = start + mark.length;
      }
      input.focus();
      return;
    }

    // 行頭に記号を付ける（引用・リスト）
    const prefixBtn = e.target.closest(".toolbar button[data-prefix]");
    if (prefixBtn) {
      const input = inputFor(prefixBtn);
      if (!input) return;
      const prefix = prefixBtn.dataset.prefix;
      const start = input.selectionStart;
      const lineStart = input.value.lastIndexOf("\n", start - 1) + 1;

      input.setRangeText(prefix, lineStart, lineStart, "end");
      input.focus();
      return;
    }

    const linkBtn = e.target.closest("[data-link]");
    if (linkBtn) {
      const input = inputFor(linkBtn);
      if (!input) return;
      const start = input.selectionStart;
      const end = input.selectionEnd;
      const sel = input.value.slice(start, end) || "テキスト";

      input.setRangeText("[" + sel + "](url)", start, end, "end");
      input.focus();
      return;
    }

    // プレビューの表示切り替え。
    // 描画自体は htmx が PreviewR を叩いて行う。
    const toggle = e.target.closest(".preview-toggle");
    if (toggle) {
      const form = toggle.closest(".composer");
      if (!form) return;
      const input = form.querySelector(".composer-input");
      const preview = form.querySelector(".preview");
      if (!input || !preview) return;

      if (preview.classList.contains("hidden")) {
        htmx.trigger(input, "preview-now");
        preview.classList.remove("hidden");
        toggle.classList.add("previewing");
        toggle.title = "編集に戻る";
        toggle.setAttribute("aria-label", "編集に戻る");
      } else {
        preview.classList.add("hidden");
        toggle.classList.remove("previewing");
        toggle.title = "プレビュー";
        toggle.setAttribute("aria-label", "プレビュー");
      }
    }
  });

  // 編集モードに入ったら入力欄へカーソルを移す。
  //
  // autofocus 属性は初期表示のときしか効かず、htmx で差し込まれた要素では
  // 働かないので、差し替え後のイベントで拾う。
  //
  // 既に開いている編集フォームからフォーカスを奪わないよう、一度当てたものに
  // 印を付けて除外する。複数の投稿を同時に編集モードにできるため。
  document.addEventListener("htmx:afterSwap", function (e) {
    const scope = e.target && e.target.querySelectorAll ? e.target : document;
    const inputs = scope.querySelectorAll(".post.editing .composer-input");

    for (const input of inputs) {
      if (input.dataset.focused) continue;
      input.dataset.focused = "1";
      input.focus();
      // 末尾に置く。直しに来ているので、先頭よりも続きを書きやすい
      const end = input.value.length;
      input.setSelectionRange(end, end);
      break;
    }
  });

  // Cmd+Enter / Ctrl+Enter で送信
  document.addEventListener("keydown", function (e) {
    if (!(e.metaKey || e.ctrlKey) || e.key !== "Enter") return;
    const input = e.target.closest(".composer-input");
    if (!input) return;
    const form = input.closest(".composer");
    if (!form) return;
    e.preventDefault();
    form.requestSubmit();
  });

  // / でtextareaにフォーカスがいく
  document.addEventListener("keydown", function (e) {
    if (e.key !== "/" || e.metaKey || e.ctrlKey || e.altKey) return;
    // セレクタで判定したい時はclosestを使う(上のcmd+enterでつかわれている)
    // 押した場所と投稿欄が無関係なのでdocumentから探す
    // 早退セレクタで指すのは，1ページに複数のコンポーザが並んでidが衝突するので
    // 閲覧者やスレッド画面では見つからず，そのまま何もしない
    if (e.target.closest("input, textarea, [contenteditable]")) return;

    const input = document.querySelector(".timeline > .composer .composer-input");
    if (!input) return;
    input.focus();
    e.preventDefault();
  });

  // escを押したらtextareaからフォーカスを外す
  document.addEventListener("keydown", function (e) {
    if (e.key !== "Escape") return;
    const input = e.target.closest(".composer-input");
    if (!input) return;
    input.blur();
    e.preventDefault();
  });
})();
