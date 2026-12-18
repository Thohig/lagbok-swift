// Lagbok – hjälpfunktioner för lagsidorna.
// Öppnar stängda <details> runt ett ankare så att det syns när man hoppar dit.
(function () {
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

  window.addEventListener("hashchange", frånHash);
  document.addEventListener("DOMContentLoaded", frånHash);

  // Anropas från appen: window.lagbok.scrollTo("k29-p2a")
  window.lagbok = {
    scrollTo: function (id) { return visa(id, false); },
    setFontSize: function (px) {
      document.documentElement.style.setProperty("--base-size", px + "px");
    },
  };
})();
