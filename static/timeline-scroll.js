// ホームと /log/:id 画面で、一番上までスクロールすると自動で過去の投稿を
// 読み込む。見張り役の要素が画面に入るたびに1件古い塊を取りに行き、
// 見張り役の直後（＝それまで最古だった投稿の直前）へ挿入する。
//
// 挿入した内容による見た目のズレは、ブラウザ標準の
// CSS Scroll Anchoring（既定で有効）に任せる。手動のスクロール位置
// 計算はしない。
(function () {
  "use strict";

  var LIMIT = 50;
  var sentinel = document.querySelector(".log-sentinel");
  if (!sentinel) return;

  var loading = false;

  function loadOlder() {
    if (loading) return;
    loading = true;

    var cursor = sentinel.dataset.oldestId;
    fetch("/log/" + cursor + "/before?limit=" + LIMIT)
      .then(function (res) {
        if (!res.ok) throw new Error("failed to fetch older entries");
        return res.text();
      })
      .then(function (html) {
        if (html.trim() === "") {
          observer.disconnect();
          sentinel.remove();
          return;
        }
        sentinel.insertAdjacentHTML("afterend", html);
        var oldest = sentinel.nextElementSibling
          ? sentinel.nextElementSibling.querySelector(".log-line")
          : null;
        if (oldest) {
          sentinel.dataset.oldestId = oldest.id.replace("log-", "");
        }
      })
      .catch(function () {
        // 失敗しても静かに諦める。次にまた見張り役が視界に入れば再試行される。
      })
      .finally(function () {
        loading = false;
      });
  }

  var observer = new IntersectionObserver(function (entries) {
    if (entries[0].isIntersecting) loadOlder();
  });
  observer.observe(sentinel);
})();
