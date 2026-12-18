// Lagbok – hjälpfunktioner för lagsidorna.
(function () {
  // Öppnar stängda <details> runt ett ankare så att det syns när man hoppar dit.
  function visa(id, smooth) {
    if (!id) return false;
    var el = document.getElementById(id);
    if (!el) return false;
    for (var p = el.parentElement; p; p = p.parentElement) {
      if (p.tagName === "DETAILS") p.open = true;
    }
    el.scrollIntoView({ block: "start", behavior: smooth ? "smooth" : "auto" });
    return true;
  }

  function frånHash() {
    visa(decodeURIComponent(location.hash.slice(1)), false);
  }

  // --- Löpande sidhuvud: "3 kap. 1–2 §§" för de paragrafer som syns ---------

  var ref = null;
  var poster = []; // [{top, bottom, kap, p}] i dokumentkoordinater, sorterade på top
  var väntar = false;

  function mät() {
    poster = [];
    var els = document.querySelectorAll(".paragraf");
    var y = window.scrollY;
    for (var i = 0; i < els.length; i++) {
      var r = els[i].getBoundingClientRect();
      if (r.height === 0) continue; // ligger i en stängd <details>
      poster.push({ top: r.top + y, bottom: r.bottom + y, kap: els[i].dataset.kap, p: els[i].dataset.p });
    }
    uppdatera();
  }

  // Första posten vars nederkant ligger under y
  function förstaUnder(y) {
    var lo = 0, hi = poster.length;
    while (lo < hi) {
      var mid = (lo + hi) >> 1;
      if (poster[mid].bottom <= y) lo = mid + 1; else hi = mid;
    }
    return lo;
  }

  function text(a, b) {
    if (!a) return "";
    if (a === b) return a.kap + " kap. " + a.p + " §";
    if (a.kap === b.kap) return a.kap + " kap. " + a.p + "–" + b.p + " §§";
    return a.kap + " kap. " + a.p + " § – " + b.kap + " kap. " + b.p + " §";
  }

  function uppdatera() {
    väntar = false;
    if (!ref) return;
    var huvud = ref.parentElement.getBoundingClientRect().height;
    var övre = window.scrollY + huvud;
    var nedre = window.scrollY + window.innerHeight;
    var i = förstaUnder(övre);
    if (i >= poster.length || poster[i].top >= nedre) { ref.textContent = ""; return; }
    var j = i;
    while (j + 1 < poster.length && poster[j + 1].top < nedre) j++;
    ref.textContent = text(poster[i], poster[j]);
  }

  function schemalägg() {
    if (!väntar) { väntar = true; requestAnimationFrame(uppdatera); }
  }

  var mätTimer = null;
  function mätSnart() {
    clearTimeout(mätTimer);
    mätTimer = setTimeout(mät, 60);
  }

  document.addEventListener("DOMContentLoaded", function () {
    ref = document.querySelector(".lop-ref");
    mät();
    frånHash();
    window.addEventListener("scroll", schemalägg, { passive: true });
    window.addEventListener("resize", mätSnart);
    document.addEventListener("toggle", mätSnart, true); // <details> öppnas/stängs
    if (window.ResizeObserver) new ResizeObserver(mätSnart).observe(document.body); // t.ex. ny textstorlek
  });
  window.addEventListener("hashchange", frånHash);

  // Anropas från appen: window.lagbok.scrollTo("k29-p2a")
  window.lagbok = {
    scrollTo: function (id) { return visa(id, false); },
    setFontSize: function (px) {
      document.documentElement.style.setProperty("--base-size", px + "px");
    },
  };
})();
