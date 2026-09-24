// ログイン画面のアスキーアートをちらつかせる。
//
// 各文字を、濃さが1段だけ違う記号へランダムに差し替え続ける。
// 毎回、埋め込んだ元のアートから作り直すので、差し替えが積み重なって
// 絵が崩れていくことはない。空白は差し替えない。シルエットの黒い部分に
// 点が浮くと形が読めなくなるため。
(function () {
  "use strict";

  // config/login-art.txt を作ったときの濃さの段階。薄い順。
  const RAMP = " .:-=+*#%@";
  // 1回に差し替える文字の割合と、差し替える間隔（ミリ秒）
  const RATE = 0.04;
  const INTERVAL = 100;

  const pre = document.querySelector(".login-art pre");
  if (!pre) return;

  const base = pre.textContent;
  // 差し替えてよい位置と、その文字の濃さの段階を先に拾っておく
  const cells = [];
  for (let i = 0; i < base.length; i++) {
    const level = RAMP.indexOf(base[i]);
    if (level > 0) cells.push([i, level]);
  }
  const count = Math.round(cells.length * RATE);
  const reduce = window.matchMedia("(prefers-reduced-motion: reduce)");

  function tick() {
    // 視差効果を減らす設定、タブが裏にある、スマートフォンで
    // .login-art ごと display: none になっているときは何もしない。
    // offsetParent は非表示の祖先があると null になる、判定用の副産物。
    if (reduce.matches || document.hidden || pre.offsetParent === null) return;

    const chars = base.split("");
    for (let n = 0; n < count; n++) {
      const [i, level] = cells[Math.floor(Math.random() * cells.length)];
      // 空白（段階 0）には落とさない
      const next = Math.min(RAMP.length - 1, Math.max(1, level + (Math.random() < 0.5 ? -1 : 1)));
      chars[i] = RAMP[next];
    }
    pre.textContent = chars.join("");
  }

  reduce.addEventListener("change", function () {
    if (reduce.matches) pre.textContent = base;
  });
  setInterval(tick, INTERVAL);
})();
