// Says that this is the Vega package, and fits the 1920 wide page to a web view that counts fewer points.
window.TIGGZTV_PLATFORM = "vega";
addEventListener("load", function () {
  if (window.innerWidth && window.innerWidth < 1900) document.documentElement.style.zoom = window.innerWidth / 1920;
});
