// Draws the Pricedown titles, splits the sections into pages and fills in the contents list.
// Titles become pictures because the font's license doesn't allow the font inside a shared PDF.
const SUNSET = [[0, "#4C5FCA"], [0.22, "#813DBB"], [0.44, "#CC46A0"], [0.62, "#F76685"], [0.8, "#FF885F"], [1, "#FFA948"]];

function drawTitle(text, { size, width, fill, outline = 0 }) {
  const scale = 3;
  const canvas = document.createElement("canvas");
  const pen = canvas.getContext("2d");
  const font = `900 ${size}px Pricedown`;
  pen.font = font;
  const lines = [""];
  for (const word of text.split(" ")) {
    const longer = `${lines.at(-1)} ${word}`.trim();
    if (lines.at(-1) && pen.measureText(longer).width > width - outline * 2) lines.push(word);
    else lines[lines.length - 1] = longer;
  }
  const measured = lines.map((line) => pen.measureText(line));
  const pad = outline + 2;
  const step = size * 0.86;
  const top = Math.max(...measured.map((m) => m.actualBoundingBoxAscent));
  const bottom = Math.max(...measured.map((m) => m.actualBoundingBoxDescent));
  const w = Math.max(...measured.map((m) => m.width)) + pad * 2;
  const h = top + bottom + step * (lines.length - 1) + pad * 2;
  canvas.width = Math.ceil(w * scale);
  canvas.height = Math.ceil(h * scale);
  pen.scale(scale, scale);
  pen.font = font;
  pen.lineJoin = "round";
  let color = "#fff";
  if (fill === "sunset") {
    color = pen.createLinearGradient(0, pad, 0, h - pad);
    for (const [at, stop] of SUNSET) color.addColorStop(at, stop);
  }
  const each = (paint) => lines.forEach((line, i) => paint(line, pad, pad + top + step * i));
  if (outline) {
    pen.strokeStyle = "#1E0031";
    pen.lineWidth = outline * 2;
    each((line, x, y) => pen.strokeText(line, x, y));
    pen.strokeStyle = "#fff";
    pen.lineWidth = outline * 0.8;
    each((line, x, y) => pen.strokeText(line, x, y));
  }
  pen.fillStyle = color;
  each((line, x, y) => pen.fillText(line, x, y));
  const image = new Image();
  image.src = canvas.toDataURL();
  image.alt = text;
  image.style.width = `${w}px`;
  image.style.height = `${h}px`; // known before the picture loads, so page breaks are right
  image.style.marginLeft = `${-pad}px`;
  return image;
}

function setTitle(heading, options) {
  const text = document.createElement("span");
  text.className = "searchable";
  text.textContent = heading.dataset.title;
  heading.append(drawTitle(heading.dataset.title.toLowerCase(), options), text);
}

function layOut() {
  const pages = [];
  const starts = [];

  function newPage(title) {
    const page = document.createElement("div");
    page.className = "page";
    page.innerHTML = '<div class="content"></div><footer><span></span><span></span><b></b></footer>';
    const [left, middle, number] = page.querySelector("footer").children;
    left.textContent = document.body.dataset.footer;
    middle.textContent = title;
    document.body.append(page);
    pages.push(page);
    number.textContent = pages.length + 1;
    return page.firstChild;
  }
  const overflows = (content) => content.scrollHeight > content.clientHeight + 1;

  const all = [...document.querySelectorAll("#source section")];
  all.forEach((section, index) => {
    const { title } = section.dataset;
    let content = newPage(title);
    starts.push({ title, page: pages.length + 1, id: `s${index}` });
    content.id = `s${index}`;
    const contents = section.querySelector(".contents");
    if (contents) contents.innerHTML = all.map(() => "<a><i>0</i><b>x</b><span>0</span></a>").join("");
    for (const block of [...section.children]) {
      content.append(block);
      if (block.tagName === "H1") setTitle(block, { size: 58, width: 670, fill: "white" });
      if (!overflows(content)) continue;
      if (block.tagName === "TABLE" && block.rows.length > 4) {
        // Move whole rows to a second table with the same header.
        const rest = block.cloneNode(true);
        rest.tBodies[0].replaceChildren();
        while (overflows(content) && block.tBodies[0].rows.length) rest.tBodies[0].prepend(block.tBodies[0].lastElementChild);
        if (block.tBodies[0].rows.length < 2) {
          rest.tBodies[0].prepend(...block.tBodies[0].rows);
          block.remove();
        }
        content = newPage(title);
        content.append(rest);
      } else {
        // A heading moves along with what it introduces.
        const before = block.previousElementSibling;
        content = newPage(title);
        if (before && before.tagName === "H2") content.append(before);
        content.append(block);
      }
      if (overflows(content)) throw new Error(`Something in "${title}" is taller than a page.`);
    }
  });
  document.querySelectorAll(".contents").forEach((contents) => {
    contents.replaceChildren(...starts.map(({ title, page, id }, i) => {
      const link = document.createElement("a");
      link.href = `#${id}`;
      link.innerHTML = "<i></i><b></b><span></span>";
      link.children[0].textContent = String(i + 1).padStart(2, "0");
      link.children[1].textContent = title;
      link.children[2].textContent = page;
      return link;
    }));
  });
  document.getElementById("source").remove();
  return pages.length + 1;
}

// decode() never settles in a headless browser that isn't drawing, so this waits for the load event.
const loaded = () => Promise.all([...document.images].filter((image) => !image.complete)
  .map((image) => new Promise((done) => image.addEventListener("load", done))));

(async () => {
  try {
    await Promise.all([...document.fonts].map((face) => face.load()));
    await loaded();
    const cover = document.querySelector(".cover-title");
    let count = 1;
    if (cover) {
      setTitle(cover, { size: 142, width: 720, fill: "sunset", outline: 7 });
      count = layOut();
    } else {
      const looks = {
        banner: { size: 150, width: 1200, fill: "sunset", outline: 7 },
        card: { size: 96, width: 740, fill: "sunset", outline: 5 },
        strip: { size: 56, width: 1200, fill: "white" },
      };
      setTitle(document.querySelector(".art-title"), looks[document.body.className]);
    }
    await loaded();
    document.body.dataset.result = `ok ${count}`;
  } catch (error) {
    document.body.dataset.result = error.message || String(error);
  }
})();
