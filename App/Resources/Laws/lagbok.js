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

  // --- Gällande lydelse efter dagens datum ----------------------------------
  // Sidan byggdes med en viss dag som "idag" (body[data-byggdatum]). Har ett
  // datum i /Träder i kraft I:…/ eller /Upphör att gälla U:…/ passerats sedan
  // dess byts vilken lydelse som visas öppen. Speglar är_gällande() i lagbok.py.

  var REGERINGEN = "regeringen bestämmer";

  function lokaltDatum(d) {
    function två(n) { return (n < 10 ? "0" : "") + n; }
    return d.getFullYear() + "-" + två(d.getMonth() + 1) + "-" + två(d.getDate());
  }

  function gäller(från, till, idag) {
    if (från && (från === REGERINGEN || från > idag)) return false;
    if (till && till !== REGERINGEN && till <= idag) return false;
    return true;
  }

  function fmt(v) { return v === REGERINGEN ? "den dag regeringen bestämmer" : v; }

  function el(tag, klass, text) {
    var e = document.createElement(tag);
    if (klass) e.className = klass;
    if (text) e.textContent = text;
    return e;
  }

  // <details class="lydelse"> → <div class="lydelse gallande">
  function tillÖppen(d) {
    var div = el("div", "lydelse gallande");
    for (var k in d.dataset) div.dataset[k] = d.dataset[k];
    var summary = d.querySelector(":scope > summary");
    if (summary) div.dataset.etikett = summary.textContent;
    if (d.dataset.till) div.appendChild(el("p", "status upphor", "Upphör att gälla: " + fmt(d.dataset.till)));
    while (d.firstChild) {
      if (d.firstChild.tagName === "SUMMARY") d.removeChild(d.firstChild);
      else div.appendChild(d.firstChild);
    }
    d.replaceWith(div);
    return div;
  }

  // <div class="lydelse gallande"> → <details class="lydelse …">
  function tillHopfälld(div) {
    var d = el("details", "lydelse " + (div.dataset.fran ? "kommande" : "upphord"));
    for (var k in div.dataset) if (k !== "etikett") d.dataset[k] = div.dataset[k];
    d.appendChild(el("summary", null, div.dataset.etikett || ""));
    while (div.firstChild) {
      var c = div.firstChild;
      if (c.classList && c.classList.contains("status")) div.removeChild(c);
      else d.appendChild(c);
    }
    div.replaceWith(d);
    return d;
  }

  function uppdateraParagraf(p, kapGäller, idag) {
    var lyd = Array.prototype.slice.call(p.querySelectorAll(":scope > .lydelse"));
    if (lyd.length === 0) return;
    var visas = lyd.map(function (l) {
      return kapGäller
        ? gäller(l.dataset.fran, l.dataset.till, idag)
        : !l.dataset.fran && !l.dataset.till;
    });
    if (!kapGäller && visas.indexOf(true) < 0) {
      visas = lyd.map(function (l) { return gäller(null, l.dataset.till, idag); });
    }
    var ändrad = false;
    lyd = lyd.map(function (l, i) {
      var öppen = l.tagName === "DIV";
      if (visas[i] === öppen) return l;
      ändrad = true;
      return visas[i] ? tillÖppen(l) : tillHopfälld(l);
    });
    var notis = p.querySelector(":scope > .ej-ikraft");
    if (notis) notis.hidden = visas.indexOf(true) >= 0;
    if (!ändrad) return;
    // Ordning: gällande lydelser först, sedan notisen, sedan övriga – var för sig i ursprunglig ordning.
    lyd.sort(function (a, b) { return a.dataset.i - b.dataset.i; });
    lyd.filter(function (l) { return l.tagName === "DIV"; }).forEach(function (l) { p.appendChild(l); });
    if (notis) p.appendChild(notis);
    lyd.filter(function (l) { return l.tagName === "DETAILS"; }).forEach(function (l) { p.appendChild(l); });
  }

  function uppdateraKapitel(sec, idag) {
    var g = gäller(sec.dataset.fran, sec.dataset.till, idag);
    var hölje = sec.querySelector(":scope > details.kapitelinnehall");
    if (g && hölje) {
      // Kapitlet har trätt i kraft: plocka fram innehållet
      while (hölje.firstChild) {
        if (hölje.firstChild.tagName === "SUMMARY") hölje.removeChild(hölje.firstChild);
        else sec.insertBefore(hölje.firstChild, hölje);
      }
      hölje.remove();
    } else if (!g && !hölje && (sec.dataset.fran || sec.dataset.till)) {
      // Kapitlet har upphört: lägg innehållet i en hopfälld ruta
      var d = el("details", "kapitelinnehall");
      d.appendChild(el("summary", null, "Visa kapitlet (upphävt)"));
      var flytta = [];
      for (var c = sec.firstElementChild; c; c = c.nextElementSibling) {
        if (!c.classList.contains("kaprubrik") && !c.classList.contains("status")) flytta.push(c);
      }
      flytta.forEach(function (c) { d.appendChild(c); });
      sec.appendChild(d);
    }
    sec.classList.toggle("ej-gallande", !g);
    var status = sec.querySelector(":scope > .kapitelstatus");
    if (status) {
      status.classList.toggle("kommande", !g);
      status.classList.toggle("upphor", g);
      // Ett kapitel som gäller och inte ska upphöra behöver ingen statusrad
      status.hidden = g && !sec.dataset.till;
    }
    return g;
  }

  function tillämpaDatum(idag) {
    var bygg = document.body.dataset.byggdatum;
    document.querySelectorAll("section.kapitel").forEach(function (sec) {
      var kapGäller = uppdateraKapitel(sec, idag);
      sec.querySelectorAll(".paragraf").forEach(function (p) { uppdateraParagraf(p, kapGäller, idag); });
      sec.querySelectorAll("h3[data-fran], h3[data-till]").forEach(function (h) {
        h.classList.toggle("kommande", !gäller(h.dataset.fran, h.dataset.till, idag));
      });
    });
    var meta = document.querySelector(".meta.gallande-datum");
    if (meta && bygg !== idag) meta.textContent = "Gällande lydelse per " + idag + ". Källa: Riksdagens öppna data.";
  }

  // --- Löpande sidhuvud: "3 kap. 1–2 §§" för de paragrafer som syns ---------

  var ref = null;
  var poster = []; // [{top, bottom, kap, p}] i dokumentkoordinater, sorterade på top
  var väntar = false;

  function mät() {
    poster = [];
    var els = document.querySelectorAll(".paragraf, section.rattsfall");
    var y = window.scrollY;
    for (var i = 0; i < els.length; i++) {
      var r = els[i].getBoundingClientRect();
      if (r.height === 0) continue; // ligger i en stängd <details>
      poster.push({ top: r.top + y, bottom: r.bottom + y, kap: els[i].dataset.kap, p: els[i].dataset.p,
                    sida: els[i].dataset.sida });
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
    if (a.sida) { // rättsfall: "s. 83" eller "s. 83–120"
      return a === b ? "s. " + a.sida : "s. " + a.sida + "–" + b.sida;
    }
    if (!a.kap && !b.kap) { // lag utan kapitel
      return a === b ? a.p + " §" : a.p + "–" + b.p + " §§";
    }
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

  // Rättsfall till paragraferna: rattsfall.js (från tools/rattsfall.py) sätter
  // window.LAGBOK_RATTSFALL = {lag-id: {ankare: [[referat, dokument, fall-id, namn], …]}}.
  var MAX_NOTER = 6;

  function rättsfallsnot(lista) {
    var p = el("p", "rf-not");
    p.appendChild(el("span", "rf-etikett", "Rättsfall: "));
    lista.forEach(function (f, i) {
      if (i === MAX_NOTER) {
        var fler = el("span", "rf-fler", " och " + (lista.length - MAX_NOTER) + " till");
        fler.title = lista.slice(MAX_NOTER).map(function (x) { return x[0]; }).join(", ");
        p.appendChild(fler);
        return;
      }
      if (i > MAX_NOTER) return;
      if (i > 0) p.appendChild(document.createTextNode(" · "));
      var a = el("a", "extern", f[0]);
      a.href = "lagbok://" + f[1] + "#" + f[2];
      if (f[3]) a.title = f[3];
      p.appendChild(a);
    });
    return p;
  }

  function läggTillRättsfall() {
    var lag = document.body.dataset.lag;
    var noter = (window.LAGBOK_RATTSFALL || {})[lag];
    if (!noter) return;
    Object.keys(noter).forEach(function (id) {
      var mål = document.getElementById(id);
      if (!mål) return;
      var not = rättsfallsnot(noter[id]);
      if (mål.classList.contains("paragraf")) {
        mål.appendChild(not);
      } else { // kapitel eller artikel: under rubriken
        var rubrik = mål.querySelector("h2, h3");
        if (rubrik) rubrik.insertAdjacentElement("afterend", not); else mål.insertBefore(not, mål.firstChild);
      }
    });
    mätSnart();
  }

  function laddaRättsfall() {
    var lag = document.body.dataset.lag || "";
    if (lag.indexOf("sfs-") !== 0) return;
    var s = document.createElement("script");
    s.src = "rattsfall.js";
    s.onload = läggTillRättsfall;
    document.head.appendChild(s);
  }

  document.addEventListener("DOMContentLoaded", function () {
    laddaRättsfall();
    ref = document.querySelector(".lop-ref");
    tillämpaDatum(window.lagbokIdag || lokaltDatum(new Date()));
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
    // För test: visa lagen som den ser ut ett visst datum, t.ex. "2032-01-01"
    visaPerDatum: function (datum) { tillämpaDatum(datum); mät(); },
    setFontSize: function (px) {
      document.documentElement.style.setProperty("--base-size", px + "px");
    },
  };
})();
