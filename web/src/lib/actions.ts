import { api, words } from './api'
import { removalQuestion } from './books'
import { page } from './page.svelte'
import { route } from './route.svelte'
import type { BookAction, BookSummary } from './types'

/// Does something on the server and says so at the bottom of the window when it can't be done.
export async function attempt<T>(work: () => Promise<T>): Promise<T | undefined> {
  try {
    return await work()
  } catch (error) {
    page.say(words(error))
    return undefined
  }
}

/// A picture chosen from this computer, when one is.
export function choosePicture(): Promise<File | undefined> {
  return new Promise((resolve) => {
    const input = document.createElement('input')
    input.type = 'file'
    input.accept = 'image/jpeg,image/png'
    input.onchange = () => resolve(input.files?.[0])
    input.oncancel = () => resolve(undefined)
    input.click()
  })
}

export const setCover = (id: string, picture: Blob) => attempt(() => api.put(`/api/books/${id}/cover`, picture))

export async function create(books: BookSummary[]) {
  const answer = await attempt(() => api.post<{ books: string[]; notes: string[] }>('/api/create', { books: books.map((book) => book.id) }))
  if (!answer) return
  const made = answer.books.length === 1 ? `“${books.find((book) => book.id === answer.books[0])?.title || 'Untitled'}” is` : `${answer.books.length} books are`
  page.say([`${made} in the queue to be made.`, ...answer.notes].join(' '))
}

export const findChapters = (books: BookSummary[]) => attempt(() => api.post('/api/listen', { books: books.map((book) => book.id) }))

/// Removing asks first: it can be taken back, but a click on the wrong book shouldn't cost
/// it. As the Mac app has it ticked by default, the library's own copy of the audio goes;
/// made audiobooks stay.
export async function remove(books: BookSummary[]) {
  if (!books.length) return
  const ids = books.map((book) => book.id)
  const choices = await attempt(() => api.post<{ audiobooks: number }>('/api/books/remove-choices', { ids }))
  if (!choices) return
  page.asking = {
    ...removalQuestion(books, choices.audiobooks),
    danger: true,
    run: async () => {
      if (!(await attempt(() => api.post('/api/books/remove', { ids })))) return
      for (const id of ids) page.selected.delete(id)
      page.say(`Removed ${books.length === 1 ? `“${books[0]!.title || 'Untitled'}”` : `${books.length} books`}.`, true)
    },
  }
}

export const undo = () => attempt(() => api.post('/api/undo'))

/// What the page can do for a book so far, by the server's names for it. A step the page
/// can't take yet is not offered.
const ways: Partial<Record<BookAction['id'], (book: BookSummary) => unknown>> = {
  cover: async (book) => {
    const picture = await choosePicture()
    if (picture) await setCover(book.id, picture)
  },
  findChapters: (book) => findChapters([book]),
  create: (book) => create([book]),
  updateDetails: (book) => attempt(() => api.post(`/api/books/${book.id}/update-details`)),
  details: (book) => page.lookUp(book),
  editChapters: (book) => route.go(`book/${book.id}`),
  reviewChapters: (book) => route.go(`review/${book.id}`),
  updateOriginals: async (book) => {
    const originals = await attempt(() => api.get<{ files: string[]; canUpdate: boolean; problem?: string }>(`/api/books/${book.id}/originals`))
    if (!originals) return
    if (!originals.canUpdate) return page.say(originals.problem ?? "The files this book was added from can't be updated.")
    const count = originals.files.length
    page.asking = {
      title: 'Update the original files?',
      message: `The ${count === 1 ? 'file' : `${count} files`} this book was added from ${count === 1 ? 'is' : 'are'} rewritten with its details, cover and chapter names. This can't be undone.`,
      button: 'Update Original Files',
      run: () => attempt(() => api.post(`/api/books/${book.id}/update-originals`, {})),
    }
  },
}

export const can = (action: BookAction | undefined): action is BookAction => !!action && action.id in ways
export const perform = (action: BookAction, book: BookSummary) => ways[action.id]?.(book)
