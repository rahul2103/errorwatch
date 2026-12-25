(function () {
  var interval = 15000;
  var activeRequest = null;

  function poll() {
    if (document.hidden || activeRequest) return;
    var target = document.getElementById("errorwatch-issues");
    var pollUrl = target && target.getAttribute("data-poll-url");
    if (!pollUrl) return;

    activeRequest = fetch(pollUrl + window.location.search, {
      credentials: "same-origin",
      headers: { "X-Requested-With": "XMLHttpRequest" },
      cache: "no-store"
    }).then(function (response) {
      if (!response.ok) throw new Error("poll failed");
      return response.text();
    }).then(function (html) {
      var target = document.getElementById("errorwatch-issues");
      if (target) target.innerHTML = html;
    }).catch(function () {
      var target = document.getElementById("errorwatch-issues");
      if (target) target.setAttribute("data-stale", "Updates unavailable");
    }).finally(function () {
      activeRequest = null;
    });
  }

  window.addEventListener("pageshow", function () {
    window.clearInterval(window.errorwatchPoll);
    window.errorwatchPoll = window.setInterval(poll, interval);
  });
})();
