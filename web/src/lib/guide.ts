// The user guide (docs/guide), read for help on the page: each page cut into its `##`
// sections, with only the web page's parts. The guide marks the Mac's parts itself: a heading
// ending "(Mac)", a paragraph or list item opening "On the Mac" without a word on the web page,
// a table row whose first cell says "(Mac)", and a "Mac" column. Pictures are left out; the panel
// is too narrow for them. The Mac app reads the same files the same way
// (Sources/SonusLibri/Help/HelpGuide.swift).

export type Option = { name: string; about: string[] }

export type Block =
  | { kind: 'heading'; text: string; anchor: string }
  | { kind: 'paragraph'; text: string }
  | { kind: 'list'; items: string[]; numbered: boolean }
  /** A table's rows as a name and what is said about it; with more than two columns the other
   *  columns are said with their headers. */
  | { kind: 'options'; rows: Option[] }
  | { kind: 'code'; text: string }

export type Section = {
  /** "library.md#cards-and-the-list", as the guide's own links name it. */
  id: string
  page: string
  title: string
  blocks: Block[]
  /** Every heading's anchor in the section, to find the section a link points into. */
  anchors: string[]
  /** The words, without markup, for search. */
  text: string
}

export type Page = { id: string; title: string; sections: Section[] }

/** The guide's sections that help opens at, by what the page shows. */
export const topics = {
  library: 'library.md#cards-and-the-list',
  book: 'library.md#a-books-page',
  review: 'adding-and-reviewing.md#review',
  check: 'adding-and-reviewing.md#check-library',
  queue: 'making-audiobooks.md#queue',
  cd: 'cds.md#import-cd',
  addFiles: 'adding-and-reviewing.md#add-files',
  fetchMetadata: 'metadata.md#fetch-metadata',
  fetchChapters: 'chapters.md#fetch-chapters',
}
export type Hit = { section: Section; snippet: string }

/** The pages in the guide's own order. software.md (what SonusLibri is built with) is not
 *  about using it. */
export const pageFiles = ['README.md', 'library.md', 'adding-and-reviewing.md', 'cds.md', 'chapters.md', 'metadata.md',
  'making-audiobooks.md', 'settings.md', 'shortcuts.md', 'addons.md', 'troubleshooting.md']
/** Sections that are not for this program's users: the guide's table of contents, how the two
 *  forms differ, and writing plugins. */
const leftOut = new Set(['README.md#mac-app-or-docker', 'README.md#pages', 'addons.md#writing-your-own'])

export function split(id: string): { file: string; anchor?: string } {
  const at = id.indexOf('#')
  return at < 0 ? { file: id } : { file: id.slice(0, at), anchor: id.slice(at + 1) }
}

/** GitHub's anchor for a heading: lower case, without punctuation, spaces as hyphens. */
export function anchor(heading: string): string {
  return heading.replace(/\[([^\]]*)\]\([^)]*\)/g, '$1').toLowerCase().replace(/[^\p{L}\p{N}\-_ ]/gu, '').replaceAll(' ', '-')
}

/** A paragraph cut after each full stop, question or exclamation mark that a new sentence follows. */
export function sentences(text: string): string[] {
  return text.split(/(?<=[.!?][)”"*]*)\s+(?=[A-Z*“"[])/).map((part) => part.trim()).filter(Boolean)
}

const macLeads = ['On the Mac', '**On the Mac**', 'On the **Mac**']
const webLeads = ['On the web page, ', '**On the web page**, ', 'On the web page: ', 'On the web page ']

/** The web page's part of a paragraph, list item or table cell. One that opens on the Mac and
 *  says nothing of the web page is left out whole, a sentence inside one that does so alone.
 *  "On the web page," is not needed on the web page. "**A** (Mac) or **B** (web page)" keeps B;
 *  a sentence still naming something "(Mac)" is left out. */
export function own(text: string): string | undefined {
  if (macLeads.some((lead) => text.startsWith(lead)) && !text.includes('web page')) return undefined
  const kept = sentences(text).flatMap((sentence) => {
    if (macLeads.some((lead) => sentence.startsWith(lead)) && !sentence.includes('web page')) return []
    // "On the web page:" over a list: the list is what is said.
    if (/^(\*\*)?On the web page(\*\*)?:$/.test(sentence)) return []
    let said = sentence.replace(/\*\*[^*]+\*\*\s*\(Mac\)\s*,?\s*(?:or|and|\/)\s+(?=\*\*)/g, '')
    if (said.includes('(Mac)')) return []
    said = said.replaceAll(' (web page)', '').replaceAll('(web page)', '')
    // The Mac's asides go, as the Mac's reader drops the web page's: "(on the Mac, ⌘Z)" whole,
    // the Mac's part of a longer one, and a Mac name where the web page gives its own.
    said = said
      .replace(/\*\*[^*]+\*\*\s*\(on the Mac[^();]*;\s*web page:\s*(\*\*[^*]+\*\*)\)/g, '$1')
      .replace(/\*\*[^*]+\*\*\s*\(on the web page,\s*(\*\*[^*]+\*\*)\)/g, '$1')
      .replace(/\(on the Mac,[^();]*;\s*(?:or\s+)?/g, '(')
      .replace(/\s*\(on the Mac\b[^()]*\)/g, '')
      .replace(/\s*\([^()]*\son the Mac\)/g, '')
    for (const lead of webLeads) {
      if (said.startsWith(lead) && !said.slice(lead.length).startsWith('and ')) {
        const rest = said.slice(lead.length)
        said = rest.charAt(0).toUpperCase() + rest.slice(1)
      }
    }
    return said.trim() ? [said] : []
  })
  return kept.length ? kept.join(' ') : undefined
}

const stripPictures = (text: string) => text.replace(/!\[[^\]]*\]\([^)]*\)/g, '').trim()

/** Markdown for one line of help: links to the guide become `help:` links the panel follows,
 *  links on the web stay, and links elsewhere (the setup and plugin documents) keep only their
 *  words. */
function inline(text: string, file: string, files: Set<string>): string {
  return stripPictures(text).replace(/\[([^\]]*)\]\(([^)\s]*)\)/g, (_, words: string, target: string) => {
    if (target.startsWith('http://') || target.startsWith('https://')) return `[${words}](${target})`
    const { file: page, anchor: into } = split(target)
    const on = page || file
    if (!files.has(on)) return words
    return `[${words}](help:${on}${into ? `#${into}` : ''})`
  })
}

/** The blocks' words without markup. */
function plainText(blocks: Block[]): string {
  const plain = (text: string) => text.replace(/\[([^\]]*)\]\([^)]*\)/g, '$1').replaceAll('**', '').replaceAll('`', '')
  return blocks.map((block) => {
    switch (block.kind) {
      case 'heading': case 'paragraph': return plain(block.text)
      case 'list': return block.items.map(plain).join(' ')
      case 'options': return block.rows.map((row) => `${plain(row.name)} ${row.about.map(plain).join(' ')}`).join(' ')
      case 'code': return block.text
    }
  }).join(' ')
}

function cells(line: string): string[] {
  let row = line.trim()
  if (row.startsWith('|')) row = row.slice(1)
  if (row.endsWith('|')) row = row.slice(0, -1)
  return row.split('|').map((cell) => cell.trim())
}

function read(source: string, file: string, files: Set<string>): Page {
  let title = file
  const sections: Section[] = []
  let current: { title: string; anchor?: string; anchors: string[]; blocks: Block[] } | undefined
  let paragraph: string[] = []
  let list: { items: string[]; numbered: boolean } | undefined
  let table: string[] = []
  let code: string[] | undefined
  // Inside a heading of the Mac's, down to the next heading as high as it.
  let skippingBelow: number | undefined
  // After "On the Mac there are four ways in:" left out, the list or table it leads into goes too.
  let otherLeadIn = false
  const line$ = (text: string) => inline(text, file, files)

  function options(lines: string[]): Option[] | undefined {
    if (lines.length <= 2) return undefined
    const header = cells(lines[0] ?? '')
    // The Mac's columns go; a table of pictures goes whole.
    const keep = header.map((_, i) => i).filter((i) => !/^mac\b|on the mac|mac app/i.test(header[i] ?? ''))
    const others = keep.slice(1)
    const rows: Option[] = []
    for (const line of lines.slice(2)) {
      const row = cells(line)
      const kept = keep.map((i) => stripPictures(row[i] ?? ''))
      const name = kept[0] ? own(kept[0]) : undefined
      if (!name || kept.every((cell) => !cell)) continue
      const about = others.flatMap((column, n) => {
        const said = own(kept[n + 1] ?? '')
        if (!said) return []
        const label = (header[column] ?? '').replace(' on the web page', '')
        return [line$(others.length > 1 ? `**${label}:** ${said}` : said)]
      })
      rows.push({ name: line$(name), about })
    }
    return rows.length ? rows : undefined
  }

  function flush() {
    if (paragraph.length) {
      const said = paragraph.join(' ')
      const kept = own(said)
      if (kept) { current?.blocks.push({ kind: 'paragraph', text: line$(kept) }); otherLeadIn = false }
      else otherLeadIn = said.endsWith(':') && !webLeads.some((lead) => said.startsWith(lead.trim()))
      paragraph = []
    }
    if (list) {
      const kept = list.items.flatMap((item) => own(item) ?? []).map(line$)
      if (kept.length && !otherLeadIn) current?.blocks.push({ kind: 'list', items: kept, numbered: list.numbered })
      list = undefined
      otherLeadIn = false
    }
    if (table.length) {
      const rows = otherLeadIn ? undefined : options(table)
      if (rows) current?.blocks.push({ kind: 'options', rows })
      table = []
      otherLeadIn = false
    }
  }

  function close() {
    flush()
    if (!current) return
    const id = `${file}#${current.anchor ?? ''}`
    if (!leftOut.has(id) && current.blocks.length) {
      sections.push({ id: current.anchor === undefined ? file : id, page: file, title: current.title, blocks: current.blocks,
        anchors: current.anchors, text: plainText(current.blocks) })
    }
    current = undefined
  }

  for (const raw of source.split('\n')) {
    const line = raw.replace(/\r$/, '')
    if (code) {
      if (line.startsWith('```')) { flush(); if (skippingBelow === undefined) current?.blocks.push({ kind: 'code', text: code.join('\n') }); code = undefined }
      else code.push(line)
      continue
    }
    const heading = /^(#{1,6})\s+(.*?)\s*$/.exec(line)
    if (heading) {
      const level = (heading[1] ?? '').length
      const words = heading[2] ?? ''
      // The guide's front page is where help starts.
      if (level === 1) { title = file === 'README.md' ? 'Getting Started' : words; continue }
      flush()
      otherLeadIn = false
      if (skippingBelow !== undefined && level > skippingBelow) continue
      skippingBelow = undefined
      if (words.endsWith('(Mac)')) { skippingBelow = level; continue }
      const shown = words.endsWith('(web page)') ? words.slice(0, -10).trim() : words
      if (level === 2) {
        close()
        current = { title: shown, anchor: anchor(words), anchors: [anchor(words)], blocks: [] }
      } else {
        current ??= { title, anchors: [], blocks: [] }
        current.anchors.push(anchor(words))
        current.blocks.push({ kind: 'heading', text: shown, anchor: anchor(words) })
      }
      continue
    }
    if (skippingBelow !== undefined) continue
    const trimmed = line.trim()
    if (!current && trimmed) current = { title, anchors: [], blocks: [] }
    if (line.startsWith('```')) { flush(); code = []; continue }
    if (!trimmed) { flush(); continue }
    if (trimmed.startsWith('<!--') || trimmed.startsWith('![')) { flush(); continue }
    if (trimmed.startsWith('|')) {
      if (paragraph.length || list) { const rows = table; flush(); table = rows }
      table.push(trimmed)
      continue
    }
    if (table.length) flush()
    const item = /^(?:[-*]|\d+\.)\s+(.*)$/.exec(trimmed)
    if (item) {
      if (paragraph.length) flush()
      list ??= { items: [], numbered: /^\d/.test(trimmed) }
      list.items.push(item[1] ?? '')
      continue
    }
    if (list && line.startsWith('  ')) {
      list.items[list.items.length - 1] += ` ${trimmed}`
      continue
    }
    if (list) flush()
    paragraph.push(trimmed.startsWith('>') ? trimmed.slice(1).trim() : trimmed)
  }
  close()
  return { id: file, title, sections }
}

export class Guide {
  readonly pages: Page[]

  constructor(texts: { file: string; text: string }[]) {
    const files = new Set(texts.map((one) => one.file))
    this.pages = texts.map((one) => read(one.text, one.file, files)).filter((page) => page.sections.length)
    // A link to a part of the guide that is only the Mac's keeps its words only.
    const unlink = (text: string) => text.replace(/\[([^\]]*)\]\(help:([^)\s]*)\)/g, (link, words: string, to: string) => (this.section(to) ? link : words))
    for (const section of this.sections) {
      section.blocks = section.blocks.map((block) => {
        switch (block.kind) {
          case 'paragraph': return { ...block, text: unlink(block.text) }
          case 'list': return { ...block, items: block.items.map(unlink) }
          case 'options': return { ...block, rows: block.rows.map((row) => ({ name: unlink(row.name), about: row.about.map(unlink) })) }
          default: return block
        }
      })
    }
  }

  get sections(): Section[] {
    return this.pages.flatMap((page) => page.sections)
  }

  section(id: string): Section | undefined {
    const { file, anchor: into } = split(id)
    const page = this.pages.find((one) => one.id === file)
    if (!page) return undefined
    return into === undefined ? page.sections[0] : page.sections.find((section) => section.anchors.includes(into))
  }

  /** The section of a page with this title, the way Settings names its sections. */
  titled(file: string, title: string): Section | undefined {
    return this.pages.find((page) => page.id === file)?.sections.find((section) => section.title.toLowerCase() === title.toLowerCase())
  }

  pageOf(section: Section): Page | undefined {
    return this.pages.find((page) => page.id === section.page)
  }

  /** Sections with every word of the query, those with it in their title first. */
  search(query: string): Hit[] {
    const words = query.toLowerCase().split(/\s+/).filter(Boolean)
    if (!words.length) return []
    const found = this.sections.filter((section) => {
      const text = `${section.title} ${section.text}`.toLowerCase()
      return words.every((word) => text.includes(word))
    })
    const titled = (section: Section) => words.every((word) => section.title.toLowerCase().includes(word))
    return [...found.filter(titled), ...found.filter((section) => !titled(section))]
      .map((section) => ({ section, snippet: snippet(section.text, words[0] ?? '') }))
  }
}

export function snippet(text: string, word: string): string {
  const at = text.toLowerCase().indexOf(word.toLowerCase())
  if (at < 0) return text.slice(0, 110)
  // From the first whole word before it, up to the last whole word after it.
  let start = Math.max(0, at - 45)
  if (start > 0) start = text.indexOf(' ', start) + 1 || start
  let end = Math.min(text.length, at + word.length + 75)
  if (end < text.length) end = text.lastIndexOf(' ', end) > at ? text.lastIndexOf(' ', end) : end
  return `${start > 0 ? '…' : ''}${text.slice(start, end).trim()}${end < text.length ? '…' : ''}`
}

/** A piece of a line of help as it is drawn: plain, strong, emphasised, code, or a link into
 *  the guide (`to`) or out to the web (`href`). */
export type Run = { text: string; strong?: boolean; em?: boolean; code?: boolean; to?: string; href?: string }

export function runs(text: string, strong = false): Run[] {
  const found: Run[] = []
  const pattern = /\*\*(.+?)\*\*|`([^`]+)`|\[([^\]]+)\]\(([^)\s]+)\)|\*([^*\s][^*]*?)\*/g
  let from = 0
  for (const match of text.matchAll(pattern)) {
    if (match.index > from) found.push({ text: text.slice(from, match.index), strong })
    if (match[1] !== undefined) found.push(...runs(match[1], true))
    else if (match[2] !== undefined) found.push({ text: match[2], code: true, strong })
    else if (match[3] !== undefined) {
      const target = match[4] ?? ''
      for (const run of runs(match[3], strong)) found.push(target.startsWith('help:') ? { ...run, to: target.slice(5) } : { ...run, href: target })
    } else found.push({ text: match[5] ?? '', em: true, strong })
    from = match.index + match[0].length
  }
  if (from < text.length) found.push({ text: text.slice(from), strong })
  return found.filter((run) => run.text)
}

const sources = import.meta.glob('../../../docs/guide/*.md', { query: '?raw', import: 'default', eager: true }) as Record<string, string>

/** The guide as the page was built with it. */
export const guide = new Guide(pageFiles.flatMap((file) => {
  const text = sources[`../../../docs/guide/${file}`]
  return text === undefined ? [] : [{ file, text }]
}))
