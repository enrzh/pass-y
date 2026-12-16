// The home page's small extras: the password generator and the highlighted entry in the list of contents.
// The password is made here with the browser's own random numbers. Nothing is sent, stored or loaded.
(function () {
  var $ = function (s) { return document.querySelector(s); }, gen = $('.gen'), out = $('.gen output');
  function pick(n) { // Evenly distributed: values past the last full multiple of n are thrown away.
    var a = new Uint32Array(1), max = Math.floor(4294967296 / n) * n;
    do { crypto.getRandomValues(a); } while (a[0] >= max);
    return a[0] % n;
  }
  function make() {
    var sets = ['ABCDEFGHIJKLMNOPQRSTUVWXYZ', 'abcdefghijklmnopqrstuvwxyz'], length = +gen.elements.len.value, chars = [];
    if (gen.elements.digits.checked) sets.push('0123456789');
    if (gen.elements.symbols.checked) sets.push('!@#$%^&*');
    var all = sets.join('');
    sets.forEach(function (s) { chars.push(s[pick(s.length)]); }); // at least one of each kind
    while (chars.length < length) chars.push(all[pick(all.length)]);
    for (var i = chars.length - 1; i > 0; i--) { var j = pick(i + 1), c = chars[i]; chars[i] = chars[j]; chars[j] = c; }
    out.textContent = '';
    chars.forEach(function (c) {
      var kind = /[0-9]/.test(c) ? 'b' : /[a-z]/i.test(c) ? 'span' : 'i', e = document.createElement(kind);
      e.textContent = c; out.appendChild(e);
    });
    $('.len b').textContent = length;
  }
  gen.addEventListener('input', make);
  gen.addEventListener('submit', function (e) { e.preventDefault(); make(); });
  make();

  if (!('IntersectionObserver' in window)) return;
  var calm = matchMedia('(prefers-reduced-motion: reduce)').matches, bar = $('.toc .wrap'), current;
  var spy = new IntersectionObserver(function (entries) {
    entries.forEach(function (e) {
      var a = bar.querySelector('a[href="#' + e.target.id + '"]');
      if (!a || !e.isIntersecting) return;
      if (current) current.removeAttribute('aria-current');
      current = a; a.setAttribute('aria-current', 'true');
      bar.scrollTo({ left: a.offsetLeft - (bar.clientWidth - a.offsetWidth) / 2, behavior: calm ? 'auto' : 'smooth' });
    });
  }, { rootMargin: '-30% 0px -65% 0px' });
  document.querySelectorAll('.part').forEach(function (s) { spy.observe(s); });
})();
