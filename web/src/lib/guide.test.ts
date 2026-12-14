import { describe, expect, test } from 'vitest'
import { Guide, guide, own, runs, sentences, topics } from './guide'

const sample = new Guide([{ file: 'a.md', text: `# Page A

Opening words.

## Both

On the Mac, a click opens it. On the web page, a double-click does. Both keep it.

On the Mac there are two ways:

- Mac one.
- Mac two.

On the web page:

- **Throw Away** (Mac) or **Discard** (web page) drops it.
- Right-click the cover (Mac): **Paste**.
- See [Mac only](#mac-only-mac), [web only](#web-only-web-page) and [setup](../setup.md).

| Mac | Web page |
|---|---|
| ![a](images/a.png) | ![b](images/b.png) |

| Setting | Mac | Web page |
|---|---|---|
| **Level** | On at first | Off at first |
| **Tools** (web page) | x | y |
| **Folder** (Mac) | Desktop | |

## Web only (web page)

### Keys

Kept.

## Mac only (Mac)

Gone.
` }])

describe('the web page reads the guide', () => {
  test('the Mac’s sections are left out, the web page’s lose their marker', () => {
    expect(sample.sections.map((section) => section.title)).toEqual(['Page A', 'Both', 'Web only'])
  })

  test('a paragraph keeps its sentences about the web page and both', () => {
    expect(sample.section('a.md#both')?.blocks[0]).toEqual({ kind: 'paragraph', text: 'A double-click does. Both keep it.' })
  })

  test('the Mac’s lead-in goes with its list; the web page’s list stays', () => {
    const blocks = sample.section('a.md#both')?.blocks ?? []
    expect(blocks.filter((block) => block.kind === 'list')).toEqual([
      { kind: 'list', numbered: false, items: ['**Discard** drops it.', 'See Mac only, [web only](help:a.md#web-only-web-page) and setup.'] },
    ])
  })

  test('a table keeps the web page’s column and rows, without pictures', () => {
    const blocks = sample.section('a.md#both')?.blocks ?? []
    expect(blocks.filter((block) => block.kind === 'options')).toEqual([
      { kind: 'options', rows: [{ name: '**Level**', about: ['Off at first'] }, { name: '**Tools**', about: ['y'] }] },
    ])
  })

  test('a link into a section opens the section, and search finds only the web page’s', () => {
    expect(sample.section('a.md#keys')?.id).toBe('a.md#web-only-web-page')
    expect(sample.search('kept')[0]?.section.id).toBe('a.md#web-only-web-page')
    expect(sample.search('gone')).toEqual([])
  })
})

test('sentences are cut where a new one starts', () => {
  expect(sentences('One. Two (three). “Four” said. **Five** too… and six.')).toEqual(['One.', 'Two (three).', '“Four” said.', '**Five** too… and six.'])
  expect(own('On the Mac each is saved (on the web page, when you leave it).')).toBe('On the Mac each is saved (on the web page, when you leave it).')
  expect(own('On the Mac, it is saved.')).toBeUndefined()
  expect(own('Every change is one step of Undo (on the Mac, ⌘Z).')).toBe('Every change is one step of Undo.')
  expect(own('**Find** (on the Mac, ⇧⌘L; or the **Find** step) looks.')).toBe('**Find** (the **Find** step) looks.')
  expect(own('**Make a Book** (on the Mac, ⇧⌘B; web page: **New Book**) takes them out.')).toBe('**New Book** takes them out.')
  expect(own('**Keep It on This Mac** (on the web page, **Keep It Here**), the default.')).toBe('**Keep It Here**, the default.')
  expect(own('Tags come from the menu (the **+** button on the Mac): **Author**.')).toBe('Tags come from the menu: **Author**.')
})

test('a line of help is drawn in runs', () => {
  expect(runs('Use **[Review](help:a.md#review)**, `code` and *n* [site](https://example.com).')).toEqual([
    { text: 'Use ', strong: false },
    { text: 'Review', strong: true, to: 'a.md#review' },
    { text: ', ', strong: false },
    { text: 'code', code: true, strong: false },
    { text: ' and ', strong: false },
    { text: 'n', em: true, strong: false },
    { text: ' ', strong: false },
    { text: 'site', strong: false, href: 'https://example.com' },
    { text: '.', strong: false },
  ])
})

describe('the guide the page is built with', () => {
  test('has every section help opens at', () => {
    for (const topic of Object.values(topics)) expect(guide.section(topic), topic).toBeDefined()
    for (const title of ['General', 'Output', 'Notifications', 'Metadata', 'CDs', 'Services', 'Tools', 'Access']) {
      expect(guide.titled('settings.md', title), title).toBeDefined()
    }
  })

  test('has only the web page’s parts, and every link leads somewhere', () => {
    for (const section of guide.sections) {
      expect(section.text, section.id).not.toMatch(/\(Mac\)|\(web page\)|!\[/)
      for (const block of section.blocks) {
        const text = JSON.stringify(block)
        for (const [, to] of text.matchAll(/\(help:([^)\s"]+)\)/g)) expect(guide.section(to ?? ''), `${section.id} → ${to}`).toBeDefined()
      }
    }
  })
})
