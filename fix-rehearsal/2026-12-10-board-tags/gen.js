const fs = require("fs"), path = require("path");
function page(theme) {
  return `<!DOCTYPE html><html><head><meta charset="utf-8"><link rel="stylesheet" href="../../styles.css"></head>
<body class="${theme}" style="background:${theme === "light" ? "#f3ead3" : "#211910"}">
<article class="campaign-card" style="flex:none;width:340px;margin:16px">
 <div class="campaign-card-body">
  <h3>Frozen Sick</h3>
  <p class="meta">Levels 1-3 | Free on D&amp;D Beyond</p>
  <p>A deadly illness plagues a small mountain community. A mystery to solve.</p>
  <p>&#9733;&#9733;&#9733;&#9733;&#9734; 4.0 (1 rating)</p>
  <p class="board-tags"><span class="board-tag">Short campaign</span><span class="board-tag">Mystery / Investigation</span><span class="board-tag">Survival &amp; Treasure Hunt</span><span class="board-tag">Roleplay</span><span class="board-tag">Casual</span><span class="board-tag">Family friendly</span></p>
  <p class="board-meta">No ratings yet &middot; 3 players</p>
 </div></article></body></html>`;
}
fs.writeFileSync(path.join(__dirname, "fixture-light.html"), page("light"));
fs.writeFileSync(path.join(__dirname, "fixture-dark.html"), page(""));
console.log("ok");
