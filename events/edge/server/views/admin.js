document.addEventListener("htmx:configRequest", function (event) {
  event.detail.headers.Authorization = "Bearer " + document.getElementById("token").value;
});
document.addEventListener("htmx:responseError", function () {
  document.getElementById("groups").textContent = "Anfrage abgelehnt. Schlüssel und Gruppenstatus prüfen.";
});
