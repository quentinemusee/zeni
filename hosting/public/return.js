// Fallback when Android does not open the App Link directly: an explicit
// intent to the app of this flavor, carrying the same path and query.
(function () {
  var pkg = document.querySelector('meta[name="zeni-package"]').content;
  var target = location.host + location.pathname + location.search;
  var intent = 'intent://' + target + '#Intent;scheme=https;package=' + pkg + ';end';
  var link = document.getElementById('open');
  link.href = intent;
  if (/Android/i.test(navigator.userAgent)) {
    location.replace(intent);
  }
})();
