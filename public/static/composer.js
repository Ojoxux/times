// ログ画面のキーボード操作、時計、投稿した行への移動。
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

  document.addEventListener("htmx:configRequest", function (e) {
    if (!e.detail.elt.matches(".composer")) return;
    const days = document.querySelectorAll("#log-entries .day-group");
    const last = days[days.length - 1];
    if (last) e.detail.parameters["last-day"] = last.dataset.day;
  });

  document.addEventListener("htmx:beforeRequest", function (e) {
    if (!e.detail.elt.matches(".composer")) return;
    inputFor(e.detail.elt).readOnly = true;
    document.getElementById("composer-error").replaceChildren();
  });

  function showSendError() {
    const error = document.getElementById("composer-error");
    const message = document.createElement("p");
    message.className = "composer-error";
    message.textContent =
      "送信を確認できませんでした。本文は残しています。再送する前に、別タブで投稿済みか確認してください。";
    error.replaceChildren(message);
  }

  // 認可・CSRF 拒否や予期しない応答のページ全体をログへ差し込まない。
  document.addEventListener("htmx:beforeSwap", function (e) {
    if (!e.detail.requestConfig.elt.matches(".composer")) return;
    const xhr = e.detail.xhr;
    if (
      !xhr.getResponseHeader("X-Log-Id") &&
      xhr.getResponseHeader("HX-Retarget") !== "#composer-error"
    ) {
      e.detail.shouldSwap = false;
      showSendError();
    }
  });

  document.addEventListener("htmx:afterRequest", function (e) {
    if (!e.detail.elt.matches(".composer")) return;
    const input = inputFor(e.detail.elt);
    input.readOnly = false;
    const id = e.detail.xhr.getResponseHeader("X-Log-Id");
    if (!e.detail.successful || !id) return;
    document.querySelector("#log-entries .empty")?.remove();
    // 再読み込みしていた頃と同じく、ログイン直後の通知は投稿したら消す。
    document.querySelector("#log-entries .log-notice")?.remove();
    input.value = "";
    input.focus({ preventScroll: true });
    // htmx の履歴キャッシュには非公開の本文を保存しない。
    history.replaceState(null, "", "#" + id);
    document.getElementById(id).scrollIntoView({ block: "center" });
  });

  for (const event of ["htmx:sendError", "htmx:timeout", "htmx:responseError"]) {
    document.addEventListener(event, function (e) {
      if (e.detail.elt.matches(".composer")) showSendError();
    });
  }

  const composer = document.querySelector(".timeline > .composer");
  if (composer) {
    new ResizeObserver(function () {
      document.documentElement.style.setProperty(
        "--composer-height",
        composer.getBoundingClientRect().height + "px",
      );
    }).observe(composer);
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

  // Cmd+Enter / Ctrl+Enter で送信
  document.addEventListener("keydown", function (e) {
    if (!(e.metaKey || e.ctrlKey) || e.key !== "Enter") return;
    if (e.isComposing || e.keyCode === 229) return;
    const input = e.target.closest(".composer-input");
    if (!input) return;
    const form = input.closest(".composer");
    if (!form) return;
    e.preventDefault();
    form.requestSubmit();
  });

  // Enter で送信、Shift+Enter で改行。
  //
  // スマートフォンには Shift が無いので、粗いポインタの環境では
  // 割り当てない。割り当てると複数行が書けなくなる。送信は「投稿」
  // ボタンで行う。判定を外してもボタンは常に効くので、最悪でも
  // 「少し不便」で止まる。
  //
  // 判定はイベントのたびに行う。読み込み時に一度だけ見ると、
  // 入力手段が変わった後も古い判定を使い続ける。
  document.addEventListener("keydown", function (e) {
    if (window.matchMedia("(pointer: coarse)").matches) return;
    if (e.key !== "Enter") return;
    if (e.shiftKey || e.metaKey || e.ctrlKey || e.altKey) return;
    // IME の変換確定の Enter を送信に使わない。
    // keyCode 229 は isComposing を出さない環境向けの保険。
    if (e.isComposing || e.keyCode === 229) return;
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

    // コマンドを書き始められるよう、空のときは "/" を残す。
    // 先頭が "/" でないとサーバーはコマンドとして解釈しないので、
    // 入れないと "/" を2回押すことになる。
    if (input.value === "") {
      input.value = "/";
      input.setSelectionRange(1, 1);
    }
  });

  // escを押したらtextareaからフォーカスを外す
  document.addEventListener("keydown", function (e) {
    if (e.key !== "Escape") return;
    const input = e.target.closest(".composer-input");
    if (!input) return;
    input.blur();
    e.preventDefault();
  });

  // 投稿の直後は /#log-id の :target で対象を示す。
  const target = document.querySelector(".log-line:target");
  if (target) {
    window.requestAnimationFrame(function () {
      target.scrollIntoView({ block: "center" });
    });
  } else {
    // 対象が無ければ一番下まで送る。
    window.requestAnimationFrame(function () {
      window.scrollTo(0, document.body.scrollHeight);
    });
  }
})();
