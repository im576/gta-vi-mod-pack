# Spec template

Every design spec in this pack shares this look: black pages, the GTA VI sunset, and titles in Pricedown, the font of the Grand Theft Auto logo.

## Make a spec

`modkit new <id>` starts a mod and its spec. Write the spec in `docs/<id>/spec.md`, put its pictures in `docs/<id>/images/`, then run:

```sh
modkit spec <id>     # the PDF, and card.png for the README
modkit spec --all    # every spec, after changing the look
modkit spec --art    # the README banner and headings, from docs/art/titles.md
```

If something doesn't fit on a page, the command says which section it is in.

## What a spec can contain

| Write this | To get this |
| --- | --- |
| `## Heading` | A new page with a Pricedown title. Its first paragraph is the introduction |
| `### Heading` | A smaller heading |
| `- text` and Markdown tables | Lists and tables |
| `**bold**`, `` `code` ``, `[name](link)` | The usual |
| `![UI-01 Caption](images/file.jpg)` | A picture. Two in a row share the width. `(images/file.jpg 60%)` puts the caption beside it |
| `{tap:circle}` `{hold:X}` | A controller button, with a ring when it is held. Names: circle, square, triangle, cross, up, down, left, right, or letters such as X, R2 and LB |
| `::: contents` | The list of sections with page numbers |
| `::: note Title` or `::: hold Title` | A highlighted box |
| `::: stats` | Big numbers: `number \| label` |
| `::: timeline` | A build log: `version \| title \| text` |
| `::: status` | What is done: `done`, `check` or `hold`, then `\| part \| text` |

Close each `:::` block with a line that has only `:::`.

The settings at the top fill the cover. `fact` can repeat. `cover` takes one picture or five, each as `file | position / size`. Without pictures the cover is a drawn sunset.

## Colors

| Color | Hex | Used for |
| --- | --- | --- |
| Dusk | `#4C5FCA` | On hold, sunset |
| Orchid | `#813DBB` | Sunset |
| Flamingo | `#CC46A0` | Lines, bullets, sunset |
| Coral | `#F76685` | Headings, sunset |
| Tangerine | `#FF885F` | Sunset |
| Amber | `#FFA948` | Links, page numbers, sunset |

## Fonts

- **Pricedown** by Typodermic is free, but its license doesn't allow copies in a repository. Download it from [dafont.com](https://www.dafont.com/pricedown.font) and save it as `fonts/Pricedown-Black.otf`. Titles are drawn as pictures, so the font itself is never inside a PDF.
- **Barlow** and **Barlow Condensed** are included under the [SIL Open Font License](fonts/Barlow-OFL.txt).
